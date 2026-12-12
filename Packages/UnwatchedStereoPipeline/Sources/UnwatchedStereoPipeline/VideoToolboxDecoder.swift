import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

/// What the video worker needs from a decoder. Frames may come out in decode order;
/// the worker restores presentation order. One owner calls everything.
protocol VideoFrameDecoder: AnyObject {
    var name: String { get }
    func decode(_ sample: MP4Sample, ticksPerSecond: Int32, output: (CVPixelBuffer, Int64) throws -> Void) throws
    /// Drops all state for a seek. The next sample must be a key frame.
    func flush() throws
    func finish(output: (CVPixelBuffer, Int64) throws -> Void) throws
}

extension AV1Decoder: VideoFrameDecoder {
    var name: String { "libdav1d \(Self.version) (software)" }

    func decode(_ sample: MP4Sample, ticksPerSecond: Int32, output: (CVPixelBuffer, Int64) throws -> Void) throws {
        try decode(sample.data, timestamp: sample.presentationTime) { try output($0.pixelBuffer, $0.timestamp) }
    }

    func finish(output: (CVPixelBuffer, Int64) throws -> Void) throws {
        try finish { (frame: Frame) in try output(frame.pixelBuffer, frame.timestamp) }
    }
}

public enum VideoToolboxDecoderError: Error, Sendable, Equatable {
    case hardwareUnavailable(String)
    case format(OSStatus)
    case session(OSStatus)
    case decode(OSStatus)
    case invalidVP9Header
}

/// Hardware decode of H.264 and AV1 (avcC/av1C from the MP4 init segment) and VP9 (vpcC synthesized
/// from the first key frame, since WebM carries none) into 8-bit NV12 buffers.
final class VideoToolboxDecoder: VideoFrameDecoder {
    enum Codec {
        case h264(avcC: Data, width: Int, height: Int)
        /// Only where the chip has an AV1 decoder (M3 and later, so the M5 Vision Pro, not the M2).
        case av1(av1C: Data, width: Int, height: Int)
        case vp9(width: Int, height: Int)
    }

    /// True where VideoToolbox decodes AV1 in hardware; elsewhere AV1 goes through dav1d.
    static var hasHardwareAV1: Bool { VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) }

    let name: String
    private let codec: Codec
    private var session: VTDecompressionSession?
    private var format: CMVideoFormatDescription?

    init(_ codec: Codec) throws {
        self.codec = codec
        switch codec {
        case .h264:
            name = "VideoToolbox H.264 (hardware)"
        case .av1:
            name = "VideoToolbox AV1 (hardware)"
            guard Self.hasHardwareAV1 else { throw VideoToolboxDecoderError.hardwareUnavailable("AV1") }
        case .vp9:
            name = "VideoToolbox VP9 (hardware, supplemental)"
            Self.registerVP9()
            guard VTIsHardwareDecodeSupported(kCMVideoCodecType_VP9) else {
                throw VideoToolboxDecoderError.hardwareUnavailable("VP9")
            }
        }
        switch codec {
        case let .h264(avcC, width, height):
            try makeSession(format: Self.formatDescription(codecType: kCMVideoCodecType_H264, width: width, height: height,
                                                           atoms: ["avcC": avcC]))
        case let .av1(av1C, width, height):
            try makeSession(format: Self.formatDescription(codecType: kCMVideoCodecType_AV1, width: width, height: height,
                                                           atoms: ["av1C": av1C]))
        case .vp9:
            break
        }
    }

    deinit {
        if let session { VTDecompressionSessionInvalidate(session) }
    }

    static func registerVP9() {
        #if os(visionOS) || os(iOS) || os(tvOS)
        if #available(iOS 26.2, tvOS 26.2, visionOS 26.2, *) {
            VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)
        }
        #else
        VTRegisterSupplementalVideoDecoderIfAvailable(kCMVideoCodecType_VP9)
        #endif
    }

    func decode(_ sample: MP4Sample, ticksPerSecond: Int32, output: (CVPixelBuffer, Int64) throws -> Void) throws {
        if session == nil, case let .vp9(width, height) = codec {
            // A stream (and a seek) starts on a key frame, whose header names profile, depth and color.
            guard sample.isSync, let header = VP9KeyFrameHeader(sample.data) else { throw VideoToolboxDecoderError.invalidVP9Header }
            try makeSession(format: Self.formatDescription(codecType: kCMVideoCodecType_VP9, width: width, height: height,
                                                           atoms: ["vpcC": header.vpcC(width: width, height: height)]))
        }
        guard let session, let format else { throw VideoToolboxDecoderError.session(kVTInvalidSessionErr) }

        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: sample.data.count,
                                                        blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                                        dataLength: sample.data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                        blockBufferOut: &block)
        guard status == noErr, let block else { throw VideoToolboxDecoderError.decode(status) }
        status = sample.data.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0,
                                          dataLength: sample.data.count)
        }
        guard status == noErr else { throw VideoToolboxDecoderError.decode(status) }
        var timing = CMSampleTimingInfo(duration: CMTime(value: Int64(sample.duration), timescale: ticksPerSecond),
                                        presentationTimeStamp: CMTime(value: sample.presentationTime, timescale: ticksPerSecond),
                                        decodeTimeStamp: CMTime(value: sample.decodeTime, timescale: ticksPerSecond))
        var size = sample.data.count
        var buffer: CMSampleBuffer?
        status = CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
                                           sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                           sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &buffer)
        guard status == noErr, let buffer else { throw VideoToolboxDecoderError.decode(status) }

        // Synchronous decode: the handler runs before DecodeFrame returns.
        let collected = DecodedFrames()
        status = VTDecompressionSessionDecodeFrame(session, sampleBuffer: buffer, flags: [], infoFlagsOut: nil) {
            status, flags, image, presentationTime, _ in
            if status != noErr { collected.status = status; return }
            guard !flags.contains(.frameDropped), let image else { return }
            collected.frames.append((image, presentationTime))
        }
        guard status == noErr else { throw VideoToolboxDecoderError.decode(status) }
        guard collected.status == noErr else { throw VideoToolboxDecoderError.decode(collected.status) }
        for (image, time) in collected.frames {
            try output(image, CMTimeConvertScale(time, timescale: ticksPerSecond, method: .roundHalfAwayFromZero).value)
        }
    }

    func flush() throws {
        guard let session else { return }
        VTDecompressionSessionWaitForAsynchronousFrames(session)
    }

    func finish(output: (CVPixelBuffer, Int64) throws -> Void) throws { try flush() }

    private func makeSession(format: CMVideoFormatDescription) throws {
        let attributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
            kCVPixelBufferMetalCompatibilityKey: true
        ]
        var created: VTDecompressionSession?
        let status = VTDecompressionSessionCreate(allocator: nil, formatDescription: format, decoderSpecification: nil,
                                                  imageBufferAttributes: attributes as CFDictionary,
                                                  outputCallback: nil, decompressionSessionOut: &created)
        guard status == noErr, let created else { throw VideoToolboxDecoderError.session(status) }
        session = created
        self.format = format
    }

    private static func formatDescription(codecType: CMVideoCodecType, width: Int, height: Int,
                                          atoms: [String: Data]) throws -> CMVideoFormatDescription {
        let extensions: [CFString: Any] = [kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms: atoms]
        var format: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: codecType, width: Int32(width), height: Int32(height),
                                                    extensions: extensions as CFDictionary, formatDescriptionOut: &format)
        guard status == noErr, let format else { throw VideoToolboxDecoderError.format(status) }
        return format
    }
}

private final class DecodedFrames: @unchecked Sendable {
    var frames: [(CVImageBuffer, CMTime)] = []
    var status: OSStatus = noErr
}

/// The fields of a VP9 key frame's uncompressed header that a vpcC record needs (VP9 spec 6.2).
struct VP9KeyFrameHeader: Equatable {
    let profile: UInt8
    let bitDepth: UInt8
    let colorSpace: UInt8
    let fullRange: Bool
    /// vpcC chroma_subsampling: 1 = 4:2:0 colocated, 2 = 4:2:2, 3 = 4:4:4.
    let chromaSubsampling: UInt8

    init?(_ data: Data) {
        var bits = BitReader(data)
        guard bits.read(2) == 2 else { return nil } // frame_marker
        let low = bits.read(1), high = bits.read(1)
        let profile = UInt8(high << 1 | low)
        if profile == 3 { _ = bits.read(1) }
        guard bits.read(1) == 0, bits.read(1) == 0 else { return nil } // show_existing_frame, frame_type KEY
        _ = bits.read(2) // show_frame, error_resilient_mode
        guard bits.read(8) == 0x49, bits.read(8) == 0x83, bits.read(8) == 0x42, !bits.overrun else { return nil }
        var depth: UInt8 = 8
        if profile >= 2 { depth = bits.read(1) == 1 ? 12 : 10 }
        let colorSpace = UInt8(bits.read(3))
        var fullRange = false
        var subsampling: UInt8 = 1
        if colorSpace != 7 { // not sRGB
            fullRange = bits.read(1) == 1
            if profile == 1 || profile == 3 {
                let x = bits.read(1), y = bits.read(1)
                _ = bits.read(1)
                subsampling = x == 1 && y == 0 ? 2 : x == 0 && y == 0 ? 3 : 1
            }
        } else {
            fullRange = true
            subsampling = 3
            if profile == 1 || profile == 3 { _ = bits.read(1) }
        }
        guard !bits.overrun else { return nil }
        self.profile = profile
        bitDepth = depth
        self.colorSpace = colorSpace
        self.fullRange = fullRange
        chromaSubsampling = subsampling
    }

    /// The complete vpcC box payload: version 1, flags, then the VPCodecConfigurationRecord.
    func vpcC(width: Int, height: Int) -> Data {
        // VP9 color_space → ISO/IEC 23001-8 code points (primaries, transfer, matrix).
        let (primaries, transfer, matrix): (UInt8, UInt8, UInt8) = switch colorSpace {
        case 1, 3: (6, 6, 6)   // BT.601 / SMPTE 170
        case 2: (1, 1, 1)      // BT.709
        case 4: (7, 7, 7)      // SMPTE 240
        case 5: (9, 14, 9)     // BT.2020 (SDR transfer)
        case 7: (1, 13, 0)     // sRGB
        default: (2, 2, 2)     // unspecified
        }
        return Data([1, 0, 0, 0, profile, Self.level(width: width, height: height),
                     bitDepth << 4 | chromaSubsampling << 1 | (fullRange ? 1 : 0),
                     primaries, transfer, matrix, 0, 0])
    }

    /// The lowest VP9 level whose maximum picture size fits (VP9 levels table).
    static func level(width: Int, height: Int) -> UInt8 {
        let pixels = width * height
        let levels: [(Int, UInt8)] = [(36_864, 10), (73_728, 11), (122_880, 20), (245_760, 21), (552_960, 30),
                                      (983_040, 31), (2_228_224, 40), (8_912_896, 50), (35_651_584, 60)]
        return levels.first { pixels <= $0.0 }?.1 ?? 62
    }
}

private struct BitReader {
    let data: Data
    var position = 0
    var overrun = false
    init(_ data: Data) { self.data = data }

    mutating func read(_ count: Int) -> Int {
        var value = 0
        for _ in 0..<count {
            let byte = position / 8
            guard byte < data.count else { overrun = true; return value }
            let bit = Int(data[data.startIndex + byte] >> (7 - UInt8(position % 8))) & 1
            value = value << 1 | bit
            position += 1
        }
        return value
    }
}
