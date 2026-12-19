import AVFoundation
import CoreMedia
import Foundation
import UnwatchedStereoCore

/// The non-UI half of `LeanStereoPlayer`: two blocking worker loops (video, audio) on their
/// own queues feed the renderers. Network fetches run ahead as tasks; the loops wait on them.
/// `run` invalidates the loops of a previous start, seek or shutdown.
final class LeanStereoEngine: @unchecked Sendable {
    struct Statistics {
        var frames = 0
        var late = 0
        var ended = false
        var lastEnd: Double { max(videoEnd, audioEnd) }
        var videoEnd: Double = 0
        var audioEnd: Double = 0
        var failure: String?
    }

    var videoRenderer: AVSampleBufferVideoRenderer { lock.withLock { currentVideoRenderer } }
    let audioRenderer = AVSampleBufferAudioRenderer()
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    private let frameDuration: CMTime
    private let videoQueue = DispatchQueue(label: "unwatched.stereo.lean.video", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "unwatched.stereo.lean.audio", qos: .userInitiated)
    private let readyQueue = DispatchQueue(label: "unwatched.stereo.lean.ready", qos: .userInitiated)
    private let workers = DispatchGroup()
    /// Video keeps two segments ahead in flight: a 4K one is 10–20 MB.
    private let videoSegments = SegmentFeed(lookahead: 2)
    private let audioSegments = SegmentFeed(lookahead: 1)
    private let lock = NSLock()

    /// Tests only: a video renderer without a display (macOS, no RealityKit) never becomes ready.
    var videoSampleSinkForTesting: (@Sendable (CMSampleBuffer) -> Void)?

    // Set once in prepare, read by the workers afterwards.
    private var videoTrack: (any SegmentedTrack)?
    private var audioTrack: DASHTrack?
    private var decoder: (any VideoFrameDecoder)?
    private(set) var decoderName = ""
    private var videoFactory: StereoVideoSampleFactory
    private var audioFactory: AACSampleFactory?

    // Guarded by lock.
    private var currentVideoRenderer = AVSampleBufferVideoRenderer()
    private var run = 0
    private var isShutDown = false
    private var stats = Statistics()
    private var videoEnded = false
    private var audioEnded = false
    private var firstVideo = false
    private var firstAudio = false
    /// Workers waiting for a renderer to take more; a new run wakes them.
    private var readyWaits: [DispatchSemaphore] = []

    init(packing: StereoPacking?, fps: Int) {
        frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, min(fps, 120))))
        videoFactory = StereoVideoSampleFactory(packing: packing)
        synchronizer.addRenderer(videoRenderer)
        synchronizer.addRenderer(audioRenderer)
        synchronizer.setRate(0, time: .zero)
        // Speech at other speeds without a pitch shift, as Unwatched's other engines play it.
        audioRenderer.audioTimePitchAlgorithm = .timeDomain
    }

    var statistics: Statistics {
        lock.withLock {
            var copy = stats
            copy.ended = videoEnded && audioEnded
            return copy
        }
    }

    var currentTime: Double { max(0, synchronizer.currentTime().seconds) }

    func setRate(_ rate: Float, at seconds: Double? = nil) {
        if let seconds {
            synchronizer.setRate(rate, time: CMTime(seconds: seconds, preferredTimescale: 90_000))
        } else {
            synchronizer.rate = rate
        }
    }

    /// AV1 and H.264 come as fMP4, VP9 as WebM; audio is always AAC in fMP4.
    func prepare(codec: StereoCodec,
                 video: any ByteRangeLoading, videoRanges: (ClosedRange<Int64>, ClosedRange<Int64>),
                 audio: any ByteRangeLoading, audioRanges: (ClosedRange<Int64>, ClosedRange<Int64>),
                 expectedSize: (width: Int, height: Int)) async throws {
        async let audioTrack = DASHTrack.open(loader: audio, initRange: audioRanges.0, indexRange: audioRanges.1)
        let videoOpened: any SegmentedTrack
        let decoder: any VideoFrameDecoder
        let size: (width: Int, height: Int)
        switch codec {
        case .av1, .h264:
            let track = try await DASHTrack.open(loader: video, initRange: videoRanges.0, indexRange: videoRanges.1)
            switch (codec, track.info.media) {
            case let (.av1, .av1(width, height, configOBUs)):
                if VideoToolboxDecoder.hasHardwareAV1, let av1C = track.info.av1C {
                    decoder = try VideoToolboxDecoder(.av1(av1C: av1C, width: width, height: height))
                } else {
                    decoder = try AV1Decoder(configOBUs: configOBUs)
                }
                size = (width, height)
            case let (.h264, .h264(width, height, avcC)):
                decoder = try VideoToolboxDecoder(.h264(avcC: avcC, width: width, height: height))
                size = (width, height)
            default:
                throw LeanStereoError.unexpectedTrack("video track is not \(codec.rawValue)")
            }
            videoOpened = track
        case .vp9:
            let track = try await WebMTrack.open(loader: video, initRange: videoRanges.0, indexRange: videoRanges.1)
            guard track.info.codecID == "V_VP9" else { throw LeanStereoError.unexpectedTrack("video track is \(track.info.codecID)") }
            size = (track.info.width, track.info.height)
            decoder = try VideoToolboxDecoder(.vp9(width: size.width, height: size.height))
            videoOpened = track
        }
        guard size == expectedSize else {
            throw LeanStereoError.dimensionsMismatch(expected: "\(expectedSize.width)x\(expectedSize.height)",
                                                     actual: "\(size.width)x\(size.height)")
        }
        let audioOpened = try await audioTrack
        guard case let .aac(sampleRate, channels, objectType, cookie) = audioOpened.info.media else {
            throw LeanStereoError.unexpectedTrack("audio track is not AAC")
        }
        let audioFactory = try AACSampleFactory(sampleRate: sampleRate, channels: channels,
                                                objectType: objectType, esDescriptor: cookie)
        lock.withLock {
            self.videoTrack = videoOpened
            self.audioTrack = audioOpened
            self.decoder = decoder
            self.decoderName = decoder.name
            self.audioFactory = audioFactory
        }
    }

    /// Starts both loops and returns once each renderer holds its first sample, with the time they start at.
    @discardableResult
    func start(at seconds: Double) async throws -> Double {
        let seconds = playableTime(seconds)
        launchWorkers(at: seconds)
        try await waitForFirstSamples()
        return seconds
    }

    /// Calls must not overlap: the decoder isn't thread-safe.
    @discardableResult
    func seek(to seconds: Double) async throws -> Double {
        let seconds = playableTime(seconds)
        await stopWorkers()
        try Task.checkCancellation()
        // Keep the last picture up while the new position decodes; a removed image flashes empty.
        videoRenderer.flush(removingDisplayedImage: false, completionHandler: nil)
        audioRenderer.flush()
        try decoder?.flush()
        synchronizer.setRate(0, time: CMTime(seconds: seconds, preferredTimescale: 90_000))
        launchWorkers(at: seconds)
        try await waitForFirstSamples()
        return seconds
    }

    var duration: Double? { [videoTrack?.index.endTime, audioTrack?.index.endTime].compactMap { $0 }.max() }

    /// Stops the clock once a track has run dry, at the last moment both were there.
    func pauseIfStarved() -> Bool {
        let ends = lock.withLock { [videoEnded ? nil : stats.videoEnd, audioEnded ? nil : stats.audioEnd] }
        guard let end = ends.compactMap({ $0 }).min(), currentTime > end + 0.1 else { return false }
        setRate(0, at: end)
        return true
    }

    /// Enough of both tracks to go on after `pauseIfStarved`. A full renderer takes no more, however little it holds.
    var isRefilled: Bool {
        let target = currentTime + 1
        let (video, audio) = lock.withLock { (videoEnded || stats.videoEnd >= target, audioEnded || stats.audioEnd >= target) }
        return (video || (videoSampleSinkForTesting == nil && !videoRenderer.isReadyForMoreMediaData))
            && (audio || !audioRenderer.isReadyForMoreMediaData)
    }

    /// The reported length is rounded, so it can lie past the end of the shorter track.
    private func playableTime(_ seconds: Double) -> Double {
        guard let end = [videoTrack?.index.endTime, audioTrack?.index.endTime].compactMap({ $0 }).min() else { return seconds }
        return min(seconds, max(0, end - 0.25))
    }

    /// Stops feeding and puts a new video renderer in the old one's place, under the same clock:
    /// AVFoundation takes no new video target on a renderer that has been fed. `seek` feeds the
    /// new one.
    func replaceVideoRenderer() async -> AVSampleBufferVideoRenderer {
        await stopWorkers()
        let old = videoRenderer
        old.stopRequestingMediaData()
        synchronizer.removeRenderer(old, at: synchronizer.currentTime(), completionHandler: nil)
        let fresh = AVSampleBufferVideoRenderer()
        synchronizer.addRenderer(fresh)
        lock.withLock { currentVideoRenderer = fresh }
        return fresh
    }

    func shutdown() {
        lock.withLock {
            isShutDown = true
            run += 1
        }
        wakeWaitingWorkers()
        synchronizer.setRate(0, time: .invalid)
        videoRenderer.stopRequestingMediaData()
        audioRenderer.stopRequestingMediaData()
    }

    // MARK: - Workers

    private func launchWorkers(at seconds: Double) {
        let current: Int = lock.withLock {
            run += 1
            stats = Statistics()
            videoEnded = false
            audioEnded = false
            firstVideo = false
            firstAudio = false
            return run
        }
        wakeWaitingWorkers()
        workers.enter()
        videoQueue.async { [self] in
            defer { workers.leave() }
            runVideo(run: current, from: seconds)
        }
        workers.enter()
        audioQueue.async { [self] in
            defer { workers.leave() }
            runAudio(run: current, from: seconds)
        }
    }

    private func stopWorkers() async {
        lock.withLock { run += 1 }
        wakeWaitingWorkers()
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [workers] in
                workers.wait()
                continuation.resume()
            }
        }
    }

    private func isCurrent(_ run: Int) -> Bool {
        lock.withLock { self.run == run && !isShutDown }
    }

    private func waitForFirstSamples() async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while true {
            try Task.checkCancellation()
            let (ready, failure): (Bool, String?) = lock.withLock {
                ((firstVideo || videoEnded) && (firstAudio || audioEnded), stats.failure)
            }
            if let failure { throw LeanStereoError.renderer(failure) }
            if ready { return }
            guard ContinuousClock.now < deadline else { throw LeanStereoError.startTimeout }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func fail(_ error: any Error, run: Int) {
        guard isCurrent(run) else { return }
        lock.withLock { if stats.failure == nil { stats.failure = LeanStereoPlayer.describe(error) } }
    }

    private func runVideo(run: Int, from target: Double) {
        guard let track = videoTrack, let decoder else { return }
        let timescale = track.ticksPerSecond
        var reorder = PresentationReorder()
        func deliver(_ buffer: CVPixelBuffer, _ ticks: Int64) throws {
            let time = CMTime(value: ticks, timescale: timescale)
            guard (time + frameDuration).seconds > target else { return } // decoded only to reach the target
            let sample = try videoFactory.sample(buffer, presentationTime: time, duration: frameDuration)
            if let videoSampleSinkForTesting {
                videoSampleSinkForTesting(sample)
            } else {
                guard waitUntilReady(videoRenderer, run: run) else { throw CancellationError() }
                videoRenderer.enqueue(sample)
            }
            if videoRenderer.status == .failed {
                throw LeanStereoError.renderer(videoRenderer.error.map { "\(($0 as NSError).code)" } ?? "video renderer failed")
            }
            let now = synchronizer.currentTime().seconds, rate = synchronizer.rate
            lock.withLock {
                stats.frames += 1
                if rate > 0, time.seconds < now - 0.1 { stats.late += 1 }
                stats.videoEnd = max(stats.videoEnd, (time + frameDuration).seconds)
                firstVideo = true
            }
        }
        func receive(_ buffer: CVPixelBuffer, _ ticks: Int64) throws {
            for (ready, readyTicks) in reorder.add(buffer, ticks) { try deliver(ready, readyTicks) }
        }
        do {
            try forEachSegment(of: track, feed: videoSegments, from: track.index.segmentIndex(containing: target),
                               run: run) { samples in
                reorder.expect(samples.map(\.presentationTime))
                for sample in samples {
                    guard isCurrent(run) else { throw CancellationError() }
                    try decoder.decode(sample, ticksPerSecond: timescale, output: receive)
                }
            }
            try decoder.finish(output: receive)
            for (ready, readyTicks) in reorder.drain() { try deliver(ready, readyTicks) }
            let hadFrames = lock.withLock { videoEnded = true; return firstVideo }
            if !hadFrames { throw LeanStereoError.noVideoFrames }
        } catch is CancellationError {
        } catch {
            fail(error, run: run)
        }
    }

    private func runAudio(run: Int, from target: Double) {
        guard let track = audioTrack, let factory = audioFactory else { return }
        let timescale = track.ticksPerSecond
        do {
            try forEachSegment(of: track, feed: audioSegments, from: track.index.segmentIndex(containing: target),
                               run: run) { samples in
                for packet in samples {
                    let time = CMTime(value: packet.presentationTime, timescale: timescale)
                    let end = CMTime(value: packet.presentationTime + Int64(packet.duration), timescale: timescale)
                    guard end.seconds > target else { continue }
                    let sample = try factory.sample(packet.data, presentationTime: time)
                    guard waitUntilReady(audioRenderer, run: run) else { throw CancellationError() }
                    audioRenderer.enqueue(sample)
                    if audioRenderer.status == .failed {
                        throw LeanStereoError.renderer(audioRenderer.error.map { "audio \(($0 as NSError).code)" } ?? "audio renderer failed")
                    }
                    lock.withLock {
                        stats.audioEnd = max(stats.audioEnd, end.seconds)
                        firstAudio = true
                    }
                }
            }
            lock.withLock { audioEnded = true }
        } catch is CancellationError {
        } catch {
            fail(error, run: run)
        }
    }

    /// Hands each segment's samples to `body` in order, keeping the feed's lookahead in flight.
    /// The later ones start only once the current one is in: at a start or seek it gets the whole
    /// connection, which is what the first frame waits for.
    private func forEachSegment(of track: any SegmentedTrack, feed: SegmentFeed, from first: Int, run: Int,
                                body: ([MP4Sample]) throws -> Void) throws {
        let count = track.index.segments.count
        var inFlight: [Int: Task<[MP4Sample], any Error>] = [:]
        defer { inFlight.values.forEach { $0.cancel() } }
        func fetch(_ number: Int) {
            guard inFlight[number] == nil else { return }
            if let kept = feed.kept(number) {
                inFlight[number] = Task { kept }
            } else {
                inFlight[number] = Task { try await track.samples(inSegment: number) }
            }
        }
        for number in first..<count {
            fetch(number)
            guard let task = inFlight.removeValue(forKey: number) else { continue }
            let samples = try blockingValue(of: task, run: run)
            feed.keep(samples, number: number)
            for ahead in stride(from: number + 1, through: min(count - 1, number + feed.lookahead), by: 1) { fetch(ahead) }
            try body(samples)
        }
    }

    private func blockingValue<T: Sendable>(of task: Task<T, any Error>, run: Int) throws -> T {
        let box = ResultBox<T>()
        let done = DispatchSemaphore(value: 0)
        Task {
            box.set(await task.result)
            done.signal()
        }
        while done.wait(timeout: .now() + .milliseconds(50)) == .timedOut {
            guard isCurrent(run) else {
                task.cancel()
                throw CancellationError()
            }
        }
        return try box.get()
    }

    /// Sleeps until `renderer` takes more (while paused, until playback resumes) or the run ends.
    private func waitUntilReady(_ renderer: any AVQueuedSampleBufferRendering, run: Int) -> Bool {
        while !renderer.isReadyForMoreMediaData {
            let ready = DispatchSemaphore(value: 0)
            let isCurrent = lock.withLock {
                guard self.run == run, !isShutDown else { return false }
                readyWaits.append(ready)
                return true
            }
            guard isCurrent else { return false }
            renderer.requestMediaDataWhenReady(on: readyQueue) { ready.signal() }
            _ = ready.wait(timeout: .now() + .seconds(1))
            renderer.stopRequestingMediaData()
            lock.withLock { readyWaits.removeAll { $0 === ready } }
        }
        return isCurrent(run)
    }

    private func wakeWaitingWorkers() {
        lock.withLock { readyWaits }.forEach { $0.signal() }
    }
}

/// Restores presentation order for decoders that emit in decode order (H.264 with B-frames).
/// A frame leaves once no sample with an earlier presentation time is still undecoded; the
/// sample times are known per segment before decoding. dav1d and VP9 pass straight through.
struct PresentationReorder {
    private var pending: [Int64] = [] // presentation times sent to the decoder, not yet out, sorted
    private var ready: [(CVPixelBuffer, Int64)] = [] // decoded, sorted by time
    /// Bounds the wait if a decoder drops a frame whose time would otherwise be awaited forever.
    static let limit = 16

    mutating func expect(_ times: [Int64]) {
        pending.append(contentsOf: times)
        pending.sort()
    }

    mutating func add(_ buffer: CVPixelBuffer, _ time: Int64) -> [(CVPixelBuffer, Int64)] {
        if let index = pending.firstIndex(of: time) { pending.remove(at: index) }
        let position = ready.firstIndex { $0.1 > time } ?? ready.endIndex
        ready.insert((buffer, time), at: position)
        var out: [(CVPixelBuffer, Int64)] = []
        while let first = ready.first, pending.first.map({ first.1 <= $0 }) ?? true || ready.count > Self.limit {
            out.append(ready.removeFirst())
            pending.removeAll { $0 < first.1 } // skipped over: dropped by the decoder
        }
        return out
    }

    mutating func drain() -> [(CVPixelBuffer, Int64)] {
        defer { ready = []; pending = [] }
        return ready
    }
}

private final class ResultBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<T, any Error>?
    func set(_ value: Result<T, any Error>) { lock.withLock { result = value } }
    func get() throws -> T {
        guard let result = lock.withLock({ result }) else { throw CancellationError() }
        return try result.get()
    }
}
