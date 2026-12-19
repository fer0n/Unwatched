import AudioToolbox
import CoreMedia
import Foundation
import Synchronization
import Testing
import UnwatchedStereoCore
import VideoToolbox
@testable import UnwatchedStereoPipeline

/// Fixtures are DASH-style fragmented MP4 (ftyp, moov+mvex, sidx, moof/mdat per second), like
/// YouTube's adaptive formats: a 256×288 top-bottom test pattern (AV1 and H.264 with B-frames in fMP4,
/// VP9 in WebM with Cues before the Clusters) and 44.1 kHz stereo AAC, 3 s each, a key frame per second.
/// Regenerate with ffmpeg … -movflags +dash+global_sidx+frag_keyframe (MP4) or -f webm -dash 1
/// -cluster_time_limit 1000 -reserve_index_space 4096 (WebM).
enum Fixture {
    static func data(_ name: String, extension fileExtension: String = "mp4") throws -> Data {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: fileExtension, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    /// Init (ftyp+moov) and index (sidx) ranges, as YouTube reports them in initRange / indexRange.
    static func ranges(_ data: Data) throws -> (initRange: ClosedRange<Int64>, indexRange: ClosedRange<Int64>) {
        let boxes = try MP4Box.parse(data)
        let sidx = try boxes.first("sidx")
        return (0...Int64(sidx.start - 1), Int64(sidx.start)...Int64(sidx.start + sidx.size - 1))
    }

    /// WebM: init is everything before Cues, index is the Cues element.
    static func webMRanges(_ data: Data) throws -> (initRange: ClosedRange<Int64>, indexRange: ClosedRange<Int64>) {
        let segment = try #require(try EBML.elements(in: data, partial: true).first { $0.id == EBML.segment })
        let cues = try #require(try EBML.children(of: segment, in: data).first { $0.id == EBML.cues })
        return (0...Int64(cues.start - 1), Int64(cues.start)...Int64(try #require(cues.dataEnd) - 1))
    }

    /// AV1 plays everywhere: in hardware where the chip has a decoder, otherwise through dav1d.
    static let playableCodecs: [StereoCodec] = [.av1, .h264, .vp9]

    static func video(_ codec: StereoCodec) throws -> (data: Data, initRange: ClosedRange<Int64>, indexRange: ClosedRange<Int64>) {
        switch codec {
        case .av1, .h264:
            let data = try Fixture.data(codec == .av1 ? "video-av1-tb" : "video-h264-tb")
            let ranges = try Fixture.ranges(data)
            return (data, ranges.initRange, ranges.indexRange)
        case .vp9:
            let data = try Fixture.data("video-vp9-tb", extension: "webm")
            let ranges = try Fixture.webMRanges(data)
            return (data, ranges.initRange, ranges.indexRange)
        }
    }
}

final class MemoryLoader: ByteRangeLoading {
    let data: Data
    let requests = Mutex<[ClosedRange<Int64>]>([])
    init(_ data: Data) { self.data = data }
    func load(_ range: ClosedRange<Int64>) async throws -> Data {
        requests.withLock { $0.append(range) }
        return data.subdata(in: Int(range.lowerBound)..<Int(range.upperBound + 1))
    }
}

/// Holds back everything past the first media segment until `release`.
final class StallingLoader: ByteRangeLoading {
    private let base: MemoryLoader
    private let limit: Int64
    private let released = Mutex(false)
    init(_ data: Data, stallsAt limit: Int64) {
        base = MemoryLoader(data)
        self.limit = limit
    }
    func release() { released.withLock { $0 = true } }
    func load(_ range: ClosedRange<Int64>) async throws -> Data {
        while range.lowerBound >= limit, !released.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
        return try await base.load(range)
    }
}

struct MP4ParsingTests {
    @Test func parsesTheAV1InitSegment() throws {
        let data = try Fixture.data("video-av1-tb")
        let info = try MP4TrackInfo.parse(initSegment: data)
        guard case let .av1(width, height, configOBUs) = info.media else { Issue.record("not AV1"); return }
        #expect(width == 256)
        #expect(height == 288)
        #expect(!configOBUs.isEmpty)
        #expect(info.timescale > 0)
        // The whole av1C payload (marker and version byte first), configOBUs at its end.
        let av1C = try #require(info.av1C)
        #expect(av1C.first == 0x81)
        #expect(av1C.suffix(configOBUs.count) == configOBUs)
    }

    @Test func parsesTheAACInitSegment() throws {
        let info = try MP4TrackInfo.parse(initSegment: try Fixture.data("audio-aac"))
        guard case let .aac(sampleRate, channels, objectType, cookie) = info.media else { Issue.record("not AAC"); return }
        #expect(sampleRate == 44100)
        #expect(channels == 2)
        #expect(objectType == 2) // AAC-LC
        #expect(cookie.first == 0x03)
    }

    @Test func segmentIndexCoversTheFileContiguously() throws {
        let data = try Fixture.data("video-av1-tb")
        let ranges = try Fixture.ranges(data)
        let sidx = data.subdata(in: Int(ranges.indexRange.lowerBound)..<Int(ranges.indexRange.upperBound + 1))
        let index = try MP4SegmentIndex.parse(sidx, fileOffset: ranges.indexRange.lowerBound)
        #expect(index.segments.count == 3)
        #expect(index.segments.first?.byteRange.lowerBound == ranges.indexRange.upperBound + 1)
        // The last segment ends with the last mdat; ffmpeg appends an mfra index after it.
        let lastMdat = try #require(try MP4Box.parse(data).last { $0.type == "mdat" })
        #expect(index.segments.last?.byteRange.upperBound == Int64(lastMdat.start + lastMdat.size - 1))
        for (previous, next) in zip(index.segments, index.segments.dropFirst()) {
            #expect(previous.byteRange.upperBound + 1 == next.byteRange.lowerBound)
            #expect(abs(previous.startTime + previous.duration - next.startTime) < 0.001)
        }
        #expect(index.segmentIndex(containing: 0) == 0)
        #expect(index.segmentIndex(containing: 1.5) == 1)
        #expect(index.segmentIndex(containing: 99) == 2)
    }

    @Test func fragmentsYieldEveryFrameInOrderStartingWithAKeyFrame() async throws {
        let data = try Fixture.data("video-av1-tb")
        let ranges = try Fixture.ranges(data)
        let loader = MemoryLoader(data)
        let track = try await DASHTrack.open(loader: loader, initRange: ranges.initRange, indexRange: ranges.indexRange)
        #expect(loader.requests.withLock { $0.count } == 1) // init and sidx are adjacent: one request
        var all: [MP4Sample] = []
        for number in track.index.segments.indices {
            let samples = try await track.samples(inSegment: number)
            #expect(samples.first?.isSync == true)
            all += samples
        }
        #expect(all.count == 90)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.decodeTime < $1.decodeTime })
        #expect(abs(track.seconds(all[30].presentationTime) - 1.0) < 0.05)
    }
}

struct DecodeTests {
    @Test func dav1dDecodesEveryFrameToNV12() async throws {
        let data = try Fixture.data("video-av1-tb")
        let ranges = try Fixture.ranges(data)
        let track = try await DASHTrack.open(loader: MemoryLoader(data), initRange: ranges.initRange, indexRange: ranges.indexRange)
        guard case let .av1(_, _, configOBUs) = track.info.media else { Issue.record("not AV1"); return }
        let decoder = try AV1Decoder(configOBUs: configOBUs)
        var timestamps: [Int64] = []
        var expected: [Int64] = []
        for number in track.index.segments.indices {
            for sample in try await track.samples(inSegment: number) {
                expected.append(sample.presentationTime)
                try decoder.decode(sample.data, timestamp: sample.presentationTime) { frame in
                    #expect(CVPixelBufferGetWidth(frame.pixelBuffer) == 256)
                    #expect(CVPixelBufferGetHeight(frame.pixelBuffer) == 288)
                    #expect(CVPixelBufferGetPixelFormatType(frame.pixelBuffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                    timestamps.append(frame.timestamp)
                }
            }
        }
        try decoder.finish { timestamps.append($0.timestamp) }
        #expect(timestamps == expected)
    }

    @Test func decodingResumesAfterAFlushAtAKeyFrame() async throws {
        let data = try Fixture.data("video-av1-tb")
        let ranges = try Fixture.ranges(data)
        let track = try await DASHTrack.open(loader: MemoryLoader(data), initRange: ranges.initRange, indexRange: ranges.indexRange)
        guard case let .av1(_, _, configOBUs) = track.info.media else { Issue.record("not AV1"); return }
        let decoder = try AV1Decoder(configOBUs: configOBUs)
        for sample in try await track.samples(inSegment: 0).prefix(10) {
            try decoder.decode(sample.data, timestamp: sample.presentationTime) { _ in }
        }
        try decoder.flush()
        var frames = 0
        for sample in try await track.samples(inSegment: 2) {
            try decoder.decode(sample.data, timestamp: sample.presentationTime) { _ in frames += 1 }
        }
        try decoder.finish { _ in frames += 1 }
        #expect(frames == 30)
    }
}

struct DecodeBudgetTests {
    @Test func softwareAV1IsCappedAndLosesTiesToHardwareVP9() {
        let budget = StereoDecodeBudget.forDevice(hardwareAV1: false)
        #expect(budget.maxPixelRate[.av1] == 3840 * 2160 * 60)
        #expect(budget.preference.first == .vp9)
    }

    @Test func hardwareAV1IsUnlimitedAndWinsTies() {
        let budget = StereoDecodeBudget.forDevice(hardwareAV1: true)
        #expect(budget.maxPixelRate.isEmpty)
        #expect(budget.preference.first == .av1)
    }
}

struct SampleFactoryTests {
    @Test func videoSamplesDeclareTheFramePacking() throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 256, 288, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
        let factory = StereoVideoSampleFactory(packing: .topBottom)
        let sample = try factory.sample(try #require(buffer), presentationTime: CMTime(value: 1, timescale: 30),
                                        duration: CMTime(value: 1, timescale: 30))
        let format = try #require(CMSampleBufferGetFormatDescription(sample))
        let extensions = try #require(CMFormatDescriptionGetExtensions(format) as? [String: Any])
        #expect(extensions[kCMFormatDescriptionExtension_ViewPackingKind as String] as? String
                == kCMFormatDescriptionViewPackingKind_OverUnder as String)
        #expect(extensions[kCMFormatDescriptionExtension_HasLeftStereoEyeView as String] as? Bool == true)
        #expect(CMSampleBufferGetPresentationTimeStamp(sample) == CMTime(value: 1, timescale: 30))
    }

    /// The renderer decodes AAC itself; a wrong magic cookie would only show up as silence on device.
    @Test func aacSamplesDecodeWithTheirMagicCookie() async throws {
        let data = try Fixture.data("audio-aac")
        let ranges = try Fixture.ranges(data)
        let track = try await DASHTrack.open(loader: MemoryLoader(data), initRange: ranges.initRange, indexRange: ranges.indexRange)
        guard case let .aac(rate, channels, objectType, cookie) = track.info.media else { Issue.record("not AAC"); return }
        let factory = try AACSampleFactory(sampleRate: rate, channels: channels, objectType: objectType, esDescriptor: cookie)
        let packets = try await track.samples(inSegment: 0)
        let sample = try factory.sample(packets[1].data, presentationTime: CMTime(value: packets[1].presentationTime,
                                                                                 timescale: CMTimeScale(track.info.timescale)))
        #expect(CMSampleBufferGetNumSamples(sample) == 1)

        // Decode a few packets through Core Audio with the same description and cookie.
        var input = try #require(CMAudioFormatDescriptionGetStreamBasicDescription(factory.format)).pointee
        var output = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                                 mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                 mBytesPerPacket: UInt32(4 * channels), mFramesPerPacket: 1,
                                                 mBytesPerFrame: UInt32(4 * channels), mChannelsPerFrame: UInt32(channels),
                                                 mBitsPerChannel: 32, mReserved: 0)
        var converter: AudioConverterRef?
        #expect(AudioConverterNew(&input, &output, &converter) == noErr)
        let audioConverter = try #require(converter)
        defer { AudioConverterDispose(audioConverter) }
        let status = cookie.withUnsafeBytes { raw in
            AudioConverterSetProperty(audioConverter, kAudioConverterDecompressionMagicCookie, UInt32(raw.count), raw.baseAddress!)
        }
        #expect(status == noErr)

        final class Feed { var packets: [Data]; var current = Data(); var description = AudioStreamPacketDescription()
            init(_ packets: [Data]) { self.packets = packets } }
        let feed = Feed(packets.prefix(8).map(\.data))
        var pcm = [Float](repeating: 0, count: 1024 * channels)
        var produced: UInt32 = 0
        for _ in 0..<4 {
            var frames: UInt32 = 1024
            let result = pcm.withUnsafeMutableBytes { raw -> OSStatus in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: UInt32(channels),
                                                                                  mDataByteSize: UInt32(raw.count), mData: raw.baseAddress))
                return AudioConverterFillComplexBuffer(audioConverter, { _, count, data, descriptions, user in
                    let feed = Unmanaged<Feed>.fromOpaque(user!).takeUnretainedValue()
                    guard !feed.packets.isEmpty else { count.pointee = 0; return 1 }
                    feed.current = feed.packets.removeFirst()
                    feed.description = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0,
                                                                    mDataByteSize: UInt32(feed.current.count))
                    feed.current.withUnsafeMutableBytes { bytes in
                        data.pointee.mBuffers.mData = bytes.baseAddress
                        data.pointee.mBuffers.mDataByteSize = UInt32(bytes.count)
                    }
                    withUnsafeMutablePointer(to: &feed.description) { descriptions?.pointee = $0 }
                    count.pointee = 1
                    return noErr
                }, Unmanaged.passUnretained(feed).toOpaque(), &frames, &list, nil)
            }
            #expect(result == noErr || result == 1)
            produced += frames
        }
        #expect(produced > 0)
        #expect(pcm.contains { $0 != 0 })
    }
}

struct WebMAndH264Tests {
    @Test func parsesTheWebMInitAndCues() async throws {
        let video = try Fixture.video(.vp9)
        let track = try await WebMTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
        #expect(track.info.codecID == "V_VP9")
        #expect(track.info.width == 256)
        #expect(track.info.height == 288)
        #expect(track.ticksPerSecond == 1000)
        #expect(track.index.segments.count == 3)
        #expect(track.index.segments.last?.byteRange.upperBound == Int64(video.data.count - 1))
        for (previous, next) in zip(track.index.segments, track.index.segments.dropFirst()) {
            #expect(previous.byteRange.upperBound + 1 == next.byteRange.lowerBound)
        }
        var all: [MP4Sample] = []
        for number in track.index.segments.indices {
            let samples = try await track.samples(inSegment: number)
            #expect(samples.first?.isSync == true)
            all += samples
        }
        #expect(all.count == 90)
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.presentationTime < $1.presentationTime })
    }

    @Test func readsTheVP9KeyFrameHeader() async throws {
        let video = try Fixture.video(.vp9)
        let track = try await WebMTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
        let first = try #require(try await track.samples(inSegment: 0).first)
        let header = try #require(VP9KeyFrameHeader(first.data))
        #expect(header.profile == 0)
        #expect(header.bitDepth == 8)
        #expect(header.chromaSubsampling == 1)
        let vpcC = header.vpcC(width: 256, height: 288)
        #expect(vpcC.count == 12)
        #expect(vpcC[4] == 0) // profile
        #expect(vpcC[6] >> 4 == 8) // bit depth
        #expect(VP9KeyFrameHeader.level(width: 3840, height: 4320) == 60)
        #expect(VP9KeyFrameHeader.level(width: 1920, height: 2160) == 50)
    }

    @Test func h264HasReorderedFramesAndAnEditListStartingAtZero() async throws {
        let video = try Fixture.video(.h264)
        let track = try await DASHTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
        guard case let .h264(width, height, avcC) = track.info.media else { Issue.record("not H.264"); return }
        #expect(width == 256 && height == 288)
        #expect(avcC.first == 1)
        let samples = try await track.samples(inSegment: 0)
        #expect(samples.contains { $0.compositionOffset != samples[0].compositionOffset }) // B-frames
        // ffmpeg writes no edit list for DASH H.264: the first picture is presented two frames
        // (1024 ticks at 15360/s) after decoding starts, exactly as ffprobe reports it.
        #expect(track.info.editMediaTime == 0)
        #expect(samples.map(\.presentationTime).min() == 1024)
        let decodeOrder = samples.map(\.presentationTime)
        #expect(decodeOrder != decodeOrder.sorted())
    }

    @Test(arguments: [StereoCodec.h264, .vp9] + (VideoToolboxDecoder.hasHardwareAV1 ? [.av1] : []))
    func videoToolboxDecodesEveryFrame(codec: StereoCodec) async throws {
        let video = try Fixture.video(codec)
        let track: any SegmentedTrack
        let decoder: VideoToolboxDecoder
        if codec == .vp9 {
            track = try await WebMTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
            VideoToolboxDecoder.registerVP9()
            try #require(VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9), "VP9 hardware decoding needed for this test")
            decoder = try VideoToolboxDecoder(.vp9(width: 256, height: 288))
        } else if codec == .av1 {
            let mp4 = try await DASHTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
            track = mp4
            decoder = try VideoToolboxDecoder(.av1(av1C: try #require(mp4.info.av1C), width: 256, height: 288))
        } else {
            let mp4 = try await DASHTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
            guard case let .h264(_, _, avcC) = mp4.info.media else { Issue.record("not H.264"); return }
            track = mp4
            decoder = try VideoToolboxDecoder(.h264(avcC: avcC, width: 256, height: 288))
        }
        var times: [Int64] = []
        for number in track.index.segments.indices {
            for sample in try await track.samples(inSegment: number) {
                try decoder.decode(sample, ticksPerSecond: track.ticksPerSecond) { buffer, time in
                    #expect(CVPixelBufferGetWidth(buffer) == 256)
                    #expect(CVPixelBufferGetHeight(buffer) == 288)
                    #expect(CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                    times.append(time)
                }
            }
        }
        #expect(times.count == 90)
    }

    @Test func editListShiftsPresentationToZero() throws {
        func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
            let size = UInt32(8 + payload.count)
            return withUnsafeBytes(of: size.bigEndian, Array.init) + Array(type.utf8) + payload
        }
        func u32(_ value: Int32) -> [UInt8] { withUnsafeBytes(of: value.bigEndian, Array.init) }
        // elst v0: an empty edit (media_time -1), then the real one starting at media time 2048.
        let elst = box("elst", [0, 0, 0, 0] + u32(2) + u32(100) + u32(-1) + u32(0x0001_0000)
                                             + u32(3000) + u32(2048) + u32(0x0001_0000))
        let children = try MP4Box.parse(Data(box("edts", elst)))
        #expect(try MP4TrackInfo.parseEditMediaTime(children) == 2048)
        #expect(try MP4TrackInfo.parseEditMediaTime([]) == 0)
    }

    @Test func reorderingRestoresPresentationOrder() throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 2, 2, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &buffer)
        let image = try #require(buffer)
        var reorder = PresentationReorder()
        reorder.expect([0, 3, 1, 2, 6, 4, 5])
        var out: [Int64] = []
        for time in [Int64(0), 3, 1, 2, 6, 4, 5] { out += reorder.add(image, time).map(\.1) }
        out += reorder.drain().map(\.1)
        #expect(out == [0, 1, 2, 3, 4, 5, 6])
    }
}

struct EngineTests {
    private func preparedEngine(_ codec: StereoCodec, videoLoader: (any ByteRangeLoading)? = nil) async throws -> LeanStereoEngine {
        let video = try Fixture.video(codec), audio = try Fixture.data("audio-aac")
        let audioRanges = try Fixture.ranges(audio)
        let engine = LeanStereoEngine(packing: .topBottom, fps: 30)
        let times = enqueuedVideoTimes
        engine.videoSampleSinkForTesting = { sample in
            times.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
        }
        try await engine.prepare(codec: codec,
                                 video: videoLoader ?? MemoryLoader(video.data), videoRanges: (video.initRange, video.indexRange),
                                 audio: MemoryLoader(audio), audioRanges: (audioRanges.initRange, audioRanges.indexRange),
                                 expectedSize: (256, 288))
        return engine
    }

    private let enqueuedVideoTimes = SharedTimes()

    final class SharedTimes: Sendable {
        private let times = Mutex<[Double]>([])
        func append(_ time: Double) { times.withLock { $0.append(time) } }
        var all: [Double] { times.withLock { $0 } }
    }

    @Test(.timeLimit(.minutes(1)), arguments: Fixture.playableCodecs)
    func playsThroughToTheEndInPresentationOrder(codec: StereoCodec) async throws {
        let engine = try await preparedEngine(codec)
        defer { engine.shutdown() }
        try await engine.start(at: 0)
        engine.setRate(1, at: 0)
        while !engine.statistics.ended || engine.currentTime < engine.statistics.lastEnd - 0.05 {
            #expect(engine.statistics.failure == nil)
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(engine.statistics.frames == 90)
        #expect(engine.statistics.failure == nil)
        let times = enqueuedVideoTimes.all
        #expect(zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
        // H.264's first picture is presented two frames in (see h264HasReorderedFrames…).
        let firstPicture = codec == .h264 ? 1024.0 / 15360 : 0
        #expect(abs((times.first ?? -1) - firstPicture) < 0.001)
    }

    @Test(.timeLimit(.minutes(1)))
    func playsAtDoubleSpeed() async throws {
        let engine = try await preparedEngine(.h264)
        defer { engine.shutdown() }
        try await engine.start(at: 0)
        let clock = ContinuousClock()
        let started = clock.now
        engine.setRate(2, at: 0)
        while !engine.statistics.ended || engine.currentTime < engine.statistics.lastEnd - 0.05 {
            try await Task.sleep(for: .milliseconds(50))
        }
        // 3 s of media
        #expect(started.duration(to: clock.now) < .seconds(2.5))
        #expect(engine.statistics.frames == 90)
    }

    @Test(.timeLimit(.minutes(1)), arguments: Fixture.playableCodecs)
    func seekingSkipsTheFramesBeforeTheTarget(codec: StereoCodec) async throws {
        let engine = try await preparedEngine(codec)
        defer { engine.shutdown() }
        try await engine.start(at: 0)
        try await engine.seek(to: 2.5)
        engine.setRate(1, at: 2.5)
        while !engine.statistics.ended { try await Task.sleep(for: .milliseconds(50)) }
        // The last segment starts at 2.0 s; it is decoded from there, but only frames from 2.5 s on are enqueued.
        #expect((14...17).contains(engine.statistics.frames))
        let afterSeek = enqueuedVideoTimes.all.suffix(engine.statistics.frames)
        #expect(afterSeek.allSatisfy { $0 + 1.0 / 30 > 2.5 })
        #expect(engine.statistics.failure == nil)
    }

    @Test(.timeLimit(.minutes(1)), arguments: Fixture.playableCodecs, [3.05, 60])
    func startingPastTheEndPlaysTheLastFrames(codec: StereoCodec, time: Double) async throws {
        let engine = try await preparedEngine(codec)
        defer { engine.shutdown() }
        #expect(try await engine.start(at: time) < 3)
        #expect(try await engine.seek(to: time) < 3)
        #expect(engine.statistics.failure == nil)
        #expect(engine.statistics.frames > 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func theClockWaitsForAStalledStream() async throws {
        let video = try Fixture.video(.h264)
        let opened = try await DASHTrack.open(loader: MemoryLoader(video.data), initRange: video.initRange, indexRange: video.indexRange)
        let loader = StallingLoader(video.data, stallsAt: opened.index.segments[1].byteRange.lowerBound)
        let engine = try await preparedEngine(.h264, videoLoader: loader)
        defer { engine.shutdown() }
        try await engine.start(at: 0)
        engine.setRate(1, at: 0)
        while !engine.pauseIfStarved() { try await Task.sleep(for: .milliseconds(50)) }
        let stalledAt = engine.currentTime
        #expect(abs(stalledAt - engine.statistics.videoEnd) < 0.01)
        try await Task.sleep(for: .milliseconds(300))
        #expect(engine.currentTime == stalledAt)
        #expect(!engine.isRefilled)
        loader.release()
        while !engine.isRefilled { try await Task.sleep(for: .milliseconds(20)) }
        engine.setRate(1)
        while !engine.statistics.ended || engine.currentTime < engine.statistics.lastEnd - 0.05 {
            #expect(!engine.pauseIfStarved())
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(engine.statistics.frames == 90)
        #expect(engine.statistics.late == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func supersededSeeksNeverOverlapInTheDecoder() async throws {
        let engine = try await preparedEngine(.av1)
        defer { engine.shutdown() }
        try await engine.start(at: 0)
        for _ in 0..<40 {
            var seek: Task<Void, any Error>?
            for step in 0..<6 {
                let previous = seek
                previous?.cancel()
                seek = Task {
                    _ = await previous?.result
                    try Task.checkCancellation()
                    try await engine.seek(to: Double(step) * 0.4)
                }
                try await Task.sleep(for: .milliseconds(step % 3))
            }
            try await seek?.value
            #expect(engine.statistics.failure == nil)
        }
    }

    @Test func rejectsAMismatchedVideoSize() async throws {
        let video = try Fixture.video(.h264), audio = try Fixture.data("audio-aac")
        let audioRanges = try Fixture.ranges(audio)
        let engine = LeanStereoEngine(packing: .topBottom, fps: 30)
        await #expect(throws: LeanStereoError.dimensionsMismatch(expected: "3840x4320", actual: "256x288")) {
            try await engine.prepare(codec: .h264,
                                     video: MemoryLoader(video.data), videoRanges: (video.initRange, video.indexRange),
                                     audio: MemoryLoader(audio), audioRanges: (audioRanges.initRange, audioRanges.indexRange),
                                     expectedSize: (3840, 4320))
        }
    }

    @Test func rejectsAVideoTrackOfAnotherCodec() async throws {
        let video = try Fixture.video(.av1), audio = try Fixture.data("audio-aac")
        let audioRanges = try Fixture.ranges(audio)
        let engine = LeanStereoEngine(packing: .topBottom, fps: 30)
        await #expect(throws: LeanStereoError.unexpectedTrack("video track is not H.264")) {
            try await engine.prepare(codec: .h264,
                                     video: MemoryLoader(video.data), videoRanges: (video.initRange, video.indexRange),
                                     audio: MemoryLoader(audio), audioRanges: (audioRanges.initRange, audioRanges.indexRange),
                                     expectedSize: (256, 288))
        }
    }
}
