import AVFoundation
import CoreMedia
import Foundation
import UnwatchedStereoCore

public enum LeanStereoError: Error, Sendable, Equatable {
    case missingByteRanges
    case unexpectedTrack(String)
    case dimensionsMismatch(expected: String, actual: String)
    case noVideoFrames
    case renderer(String)
    case startTimeout
}

/// Frame-packed stereo from two YouTube DASH URLs, without FFmpeg:
/// own fMP4 / WebM parsing; H.264, VP9 and (M3 and later) AV1 in hardware (VideoToolbox), AV1 in
/// software (dav1d) elsewhere;
/// AAC passed through to AVSampleBufferAudioRenderer; one AVSampleBufferRenderSynchronizer as the clock.
@MainActor
public final class LeanStereoPlayer: ObservableObject {
    @Published public private(set) var videoRenderer: AVSampleBufferVideoRenderer?
    @Published public private(set) var isOpening = false
    /// Polled, not published: it changes 4 times a second.
    public private(set) var position: Double = 0
    public private(set) var deliveredFrames = 0
    public private(set) var lateFrames = 0
    @Published public private(set) var failure: String?
    @Published public private(set) var isInterrupted = false
    @Published public private(set) var hasEnded = false
    @Published public private(set) var isBuffering = false
    /// Known once `open` has read the stream's projection; nil before and after a session.
    @Published public private(set) var layout: ImmersiveLayout?
    public var duration: Double? { engine?.duration }
    public var playbackRequested: Bool { wantsPlayback }
    public private(set) var decoderName = ""
    /// Speed while playing, pitch kept. Above 1 the decoder has to keep ahead by the same factor;
    /// where it can't (software AV1 near its budget) frames arrive late, the clock doesn't wait.
    public var rate: Float = 1 {
        didSet {
            guard rate != oldValue, let engine, wantsPlayback, isSettled, !isInterrupted, bindings > 0 else { return }
            engine.setRate(rate)
        }
    }

    private var engine: LeanStereoEngine?
    private var boundRenderer: AVSampleBufferVideoRenderer?
    private var bindings = 0
    /// Samples have gone to the current renderer since it was made: it takes no new target.
    private var rendererFed = false
    /// Where the feed resumes once a fresh renderer has its first target.
    private var resumeAt: Double?
    private var renewal: Task<Void, Never>?
    private var wantsPlayback = false
    private var generation = 0
    private var monitorTask: Task<Void, Never>?
    private var seekTask: Task<Void, Never>?
    private var interruptionObserver: (any NSObjectProtocol)?
    private var wasInterrupted = false
    private var isRenewing: Bool { renewal != nil || resumeAt != nil }
    private var isSettled: Bool { !isOpening && !hasEnded && !isBuffering && seekTask == nil && !isRenewing }

    public init() {}

    /// Loads both tracks, waits for the bound RealityKit target and the first audio and video samples.
    public func open(plan: StereoPlaybackPlan, headers: [String: String],
                     startAt: Double = 0, shouldPlay: Bool = false) async throws -> Bool {
        stop()
        generation += 1
        let token = generation
        guard let videoURL = plan.video.url, let audioURL = plan.audio.url,
              let videoInit = plan.video.initialization, let videoIndex = plan.video.index,
              let audioInit = plan.audio.initialization, let audioIndex = plan.audio.index else {
            throw LeanStereoError.missingByteRanges
        }
        #if os(visionOS) || os(iOS)
        let audioSession = AVAudioSession.sharedInstance()
        if audioSession.category != .playback { try audioSession.setCategory(.playback, mode: .moviePlayback) }
        #endif

        isOpening = true
        hasEnded = false
        failure = nil
        deliveredFrames = 0
        lateFrames = 0
        position = startAt
        wantsPlayback = shouldPlay
        layout = nil
        let resolved: ImmersiveLayout
        do {
            resolved = try await ImmersiveLayout.resolve(plan, headers: headers)
            try checkCurrent(token)
        } catch {
            if token == generation { isOpening = false }
            throw error
        }
        layout = resolved
        let engine = LeanStereoEngine(packing: resolved.packing, fps: plan.video.fps)
        self.engine = engine
        videoRenderer = engine.videoRenderer
        observeInterruptions()

        do {
            try await engine.prepare(
                codec: plan.codec,
                video: HTTPByteRangeLoader(url: videoURL, headers: headers),
                videoRanges: (videoInit.start...videoInit.end, videoIndex.start...videoIndex.end),
                audio: HTTPByteRangeLoader(url: audioURL, headers: headers),
                audioRanges: (audioInit.start...audioInit.end, audioIndex.start...audioIndex.end),
                expectedSize: (plan.video.width, plan.video.height))
            try checkCurrent(token)
            decoderName = engine.decoderName + " · lean pipeline"
            // Samples may only flow once the renderer is attached to RealityKit.
            while boundRenderer !== engine.videoRenderer || bindings == 0 {
                try checkCurrent(token)
                try await Task.sleep(for: .milliseconds(20))
            }
            rendererFed = true
            let start = try await engine.start(at: startAt)
            try checkCurrent(token)
            engine.setRate(wantsPlayback && !isInterrupted ? rate : 0, at: start)
            isOpening = false
            startMonitor(token: token)
            return true
        } catch {
            if token == generation {
                engine.shutdown()
                self.engine = nil
                videoRenderer = nil
                isOpening = false
            }
            throw error
        }
    }

    /// Also ends an interruption: another app taking the audio never sends its end.
    public func play() {
        let refeeds = needsRefeed
        wantsPlayback = true
        isInterrupted = false
        if refeeds { isBuffering = false }
        guard let engine, isSettled else { return }
        if refeeds {
            seek(to: position)
        } else {
            engine.setRate(rate)
        }
    }

    /// The renderer stopped decoding while another app was in front: `play()` feeds it anew from the
    /// position, or only the sound would go on.
    public var needsRefeed: Bool {
        wasInterrupted || engine?.videoRenderer.requiresFlushToResumeDecoding == true
    }

    public func pause() {
        wantsPlayback = false
        engine?.setRate(0)
    }

    public func seek(to seconds: Double) {
        guard let engine, !isOpening else { return }
        wasInterrupted = false
        hasEnded = false
        isBuffering = false
        failure = nil
        position = seconds
        if isRenewing {
            resumeAt = seconds
            return
        }
        let token = generation
        let previous = seekTask
        previous?.cancel()
        engine.setRate(0)
        rendererFed = true
        seekTask = Task { [weak self] in
            await previous?.value
            do {
                try Task.checkCancellation()
                let start = try await engine.seek(to: seconds)
                guard let self, token == self.generation, !Task.isCancelled else { return }
                engine.setRate(self.wantsPlayback && !self.isInterrupted ? self.rate : 0, at: start)
                self.seekTask = nil
            } catch is CancellationError {
            } catch {
                guard let self, token == self.generation, !Task.isCancelled else { return }
                self.seekTask = nil
                self.failure = Self.describe(error)
            }
        }
    }

    public func stop() {
        generation += 1
        monitorTask?.cancel()
        monitorTask = nil
        seekTask?.cancel()
        seekTask = nil
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        interruptionObserver = nil
        engine?.shutdown()
        engine = nil
        videoRenderer = nil
        boundRenderer = nil
        bindings = 0
        rendererFed = false
        resumeAt = nil
        renewal?.cancel()
        renewal = nil
        layout = nil
        isOpening = false
        isBuffering = false
        isInterrupted = false
        wasInterrupted = false
        wantsPlayback = false
    }

    /// Call after attaching this exact renderer to RealityKit. This opens the enqueue gate.
    /// Bindings are counted, so a target can move between scenes (portal window → immersive
    /// space) without a gap: the new one binds before or after the old one releases.
    public func bindVideoTarget(_ renderer: AVSampleBufferVideoRenderer) {
        guard renderer === engine?.videoRenderer else { return }
        let resumes = bindings == 0 && boundRenderer === renderer
        bindings += 1
        boundRenderer = renderer
        if resumeAt != nil {
            restartVideoAfterHandover()
        } else if resumes, wantsPlayback, isSettled, !isInterrupted {
            engine?.setRate(rate)
        }
    }

    /// Call before a new `VideoMaterial` takes `renderer` (the window's portal → the immersive
    /// space and back). AVFoundation throws when a video target is added to a renderer that has
    /// been fed samples; then this puts a fresh renderer in its place, published through
    /// `videoRenderer` (surfaces are keyed by it, so a new one replaces the asking surface), and
    /// returns false. The feed resumes where it was once the fresh renderer is bound.
    public func claimVideoRenderer(_ renderer: AVSampleBufferVideoRenderer) async -> Bool {
        while isOpening, rendererFed, renderer === engine?.videoRenderer {
            do { try await Task.sleep(for: .milliseconds(20)) } catch { return false }
        }
        guard renderer === engine?.videoRenderer else { return false }
        guard rendererFed else { return true }
        if let renewal {
            await renewal.value
            return false
        }
        let task = Task { await renewRenderer() }
        renewal = task
        await task.value
        if renewal == task { renewal = nil }
        return false
    }

    private func renewRenderer() async {
        guard let engine else { return }
        let token = generation
        let interrupted = seekTask
        isBuffering = false
        resumeAt = resumeAt ?? (interrupted == nil ? engine.currentTime : position)
        interrupted?.cancel()
        seekTask = nil
        engine.setRate(0)
        await interrupted?.value
        guard token == generation else { return }
        let fresh = await engine.replaceVideoRenderer()
        guard token == generation, self.engine === engine else { return }
        rendererFed = false
        boundRenderer = nil
        bindings = 0
        videoRenderer = fresh
    }

    /// Feeds a fresh renderer from the current position, as a seek does. Waits a moment, so that
    /// a second surface appearing at the same time can still take the renderer before it's fed.
    private func restartVideoAfterHandover() {
        let token = generation
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, token == self.generation, self.renewal == nil, let time = self.resumeAt else { return }
            self.resumeAt = nil
            self.seek(to: time)
        }
    }

    public func releaseVideoTarget(_ renderer: AVSampleBufferVideoRenderer) {
        guard boundRenderer === renderer, bindings > 0 else { return }
        bindings -= 1
        guard bindings == 0 else { return }
        // Stay bound for the gate: a target may follow right away (scene handover). Without one, hold.
        engine?.setRate(0)
    }

    private func checkCurrent(_ token: Int) throws {
        guard token == generation, !Task.isCancelled else { throw CancellationError() }
    }

    private func startMonitor(token: Int) {
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, token == self.generation, let engine = self.engine else { return }
                let stats = engine.statistics
                let isPositioned = self.seekTask == nil && !self.isRenewing
                if isPositioned { self.position = engine.currentTime }
                self.deliveredFrames = stats.frames
                self.lateFrames = stats.late
                if isPositioned, let failure = stats.failure, self.failure == nil {
                    engine.setRate(0)
                    self.failure = failure
                }
                if stats.ended, !self.hasEnded, isPositioned, engine.currentTime >= stats.lastEnd - 0.05 {
                    engine.setRate(0)
                    self.hasEnded = true
                }
                if isPositioned { self.updateBuffering(engine) }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func updateBuffering(_ engine: LeanStereoEngine) {
        if isBuffering {
            guard engine.isRefilled else { return }
            isBuffering = false
            if wantsPlayback, !isInterrupted, bindings > 0 { engine.setRate(rate) }
        } else if wantsPlayback, isSettled, engine.pauseIfStarved() {
            isBuffering = true
        }
    }

    private func observeInterruptions() {
        #if os(visionOS) || os(iOS)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated {
                guard let self, let raw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                switch type {
                case .began:
                    self.isInterrupted = true
                    self.wasInterrupted = true
                    self.wantsPlayback = false
                    self.engine?.setRate(0)
                case .ended:
                    // Never resume on our own; the view decides.
                    self.isInterrupted = false
                @unknown default: break
                }
            }
        }
        #endif
    }

    nonisolated static func describe(_ error: any Error) -> String {
        if let error = error as? LeanStereoError { return "lean: \(error)" }
        if let error = error as? ByteRangeError { return "lean: http \(error)" }
        if let error = error as? MP4Error { return "lean: mp4 \(error)" }
        if let error = error as? AV1DecoderError { return "lean: dav1d \(error)" }
        if let error = error as? VideoToolboxDecoderError { return "lean: videotoolbox \(error)" }
        return "lean: \(String(reflecting: type(of: error))) (\((error as NSError).code))"
    }
}

extension StereoDecodeBudget {
    /// What this pipeline decodes in real time on this device. With an AV1 hardware decoder
    /// (M3 and later, e.g. the M5 Vision Pro) every codec goes through VideoToolbox: no limit, and
    /// AV1 wins a tie for its better picture at the same bitrate. Without one (M2) AV1 goes through
    /// dav1d in software and is capped, and VP9 in hardware wins a tie.
    public static var leanPipeline: StereoDecodeBudget {
        forDevice(hardwareAV1: VideoToolboxDecoder.hasHardwareAV1)
    }

    static func forDevice(hardwareAV1: Bool) -> StereoDecodeBudget {
        hardwareAV1 ? StereoDecodeBudget(preference: [.av1, .vp9, .h264])
            : StereoDecodeBudget(maxPixelRate: [.av1: softwareAV1PixelRate], preference: [.vp9, .av1, .h264])
    }
}
