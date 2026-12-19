import Accelerate
import dav1d
import CoreVideo
import Foundation

public enum AV1DecoderError: Error, Sendable, Equatable {
    case open(Int32)
    case send(Int32)
    case picture(Int32)
    case unsupportedPicture(String)
    case pixelBuffer(CVReturn)
}

/// dav1d in software, producing 8-bit NV12 pixel buffers for AVSampleBufferVideoRenderer.
/// Not thread-safe: one owner (the video worker) calls everything.
public final class AV1Decoder {
    public struct Frame {
        public let pixelBuffer: CVPixelBuffer
        /// The timestamp passed in with the sample that produced this picture.
        public let timestamp: Int64
    }

    private var context: OpaquePointer?
    private let configOBUs: Data
    private var pool: CVPixelBufferPool?
    private var poolKey: (width: Int, height: Int, format: OSType)?
    private static let again = -EAGAIN
    /// Benchmark only: when false, pictures are counted and dropped without the NV12 copy.
    var convertsPictures = true
    /// Pictures dav1d has returned so far, converted or not.
    private(set) var decodedPictures = 0

    public static var version: String { String(cString: dav1d_version()) }

    /// `threads` 0: one per core.
    public init(configOBUs: Data, threads: Int = 0) throws {
        self.configOBUs = configOBUs
        var settings = Dav1dSettings()
        dav1d_default_settings(&settings)
        settings.n_threads = Int32(threads)
        settings.max_frame_delay = 0 // dav1d's own choice for the thread count
        let result = dav1d_open(&context, &settings)
        guard result == 0, context != nil else { throw AV1DecoderError.open(result) }
        try primeSequenceHeader()
    }

    deinit { dav1d_close(&context) }

    /// Drops all decoder state, for a seek. The next sample must be a key frame.
    public func flush() throws {
        dav1d_flush(context)
        try primeSequenceHeader()
    }

    public func decode(_ bytes: Data, timestamp: Int64, output: (Frame) throws -> Void) throws {
        var data = Dav1dData()
        guard let destination = dav1d_data_create(&data, bytes.count) else { throw AV1DecoderError.send(-ENOMEM) }
        bytes.copyBytes(to: destination, count: bytes.count)
        data.m.timestamp = timestamp
        defer { if data.sz > 0 { dav1d_data_unref(&data) } }
        while data.sz > 0 {
            let result = dav1d_send_data(context, &data)
            guard result == 0 || result == Self.again else { throw AV1DecoderError.send(result) }
            try drain(output: output)
        }
    }

    /// Returns the pictures still inside the decoder at the end of the stream.
    public func finish(output: (Frame) throws -> Void) throws { try drain(output: output) }

    private func primeSequenceHeader() throws {
        guard !configOBUs.isEmpty else { return }
        try decode(configOBUs, timestamp: Int64.min) { _ in }
    }

    private func drain(output: (Frame) throws -> Void) throws {
        while true {
            var picture = Dav1dPicture()
            let result = dav1d_get_picture(context, &picture)
            if result == Self.again { return }
            guard result == 0 else { throw AV1DecoderError.picture(result) }
            defer { dav1d_picture_unref(&picture) }
            decodedPictures += 1
            guard convertsPictures else { continue }
            try output(Frame(pixelBuffer: try makePixelBuffer(picture), timestamp: picture.m.timestamp))
        }
    }

    private func makePixelBuffer(_ picture: Dav1dPicture) throws -> CVPixelBuffer {
        guard picture.p.layout == DAV1D_PIXEL_LAYOUT_I420, picture.p.bpc == 8 else {
            throw AV1DecoderError.unsupportedPicture("layout \(picture.p.layout.rawValue), \(picture.p.bpc) bit")
        }
        guard let lumaSource = picture.data.0, let cbSource = picture.data.1, let crSource = picture.data.2 else {
            throw AV1DecoderError.unsupportedPicture("missing planes")
        }
        let width = Int(picture.p.w), height = Int(picture.p.h)
        let fullRange = picture.seq_hdr?.pointee.color_range == 1
        let format = fullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let buffer = try allocate(width: width, height: height, format: format)

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let lumaDestination = CVPixelBufferGetBaseAddressOfPlane(buffer, 0),
              let chromaDestination = CVPixelBufferGetBaseAddressOfPlane(buffer, 1) else {
            throw AV1DecoderError.pixelBuffer(kCVReturnInvalidPixelBufferAttributes)
        }
        let lumaStride = Int(picture.stride.0), chromaStride = Int(picture.stride.1)
        let lumaRowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let chromaRowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 1)
        let chromaWidth = (width + 1) / 2, chromaHeight = (height + 1) / 2

        // In horizontal bands across cores: at 8K one serial pass takes milliseconds per frame,
        // during which dav1d gets no new data. Each band covers whole chroma rows (two luma rows each).
        let bands = Self.bands(forChromaRows: chromaHeight)
        let rowsPerBand = (chromaHeight + bands - 1) / bands
        let failures = ConversionFailures()
        let planes = Planes(luma: lumaSource, cb: cbSource, cr: crSource,
                            lumaOut: lumaDestination, chromaOut: chromaDestination)
        DispatchQueue.concurrentPerform(iterations: bands) { band in
            let chromaStart = band * rowsPerBand
            let chromaRows = min(rowsPerBand, chromaHeight - chromaStart)
            guard chromaRows > 0 else { return }
            let lumaStart = chromaStart * 2
            let lumaRows = min(chromaRows * 2, height - lumaStart)
            var lumaIn = vImage_Buffer(data: planes.luma + lumaStart * lumaStride, height: vImagePixelCount(lumaRows),
                                       width: vImagePixelCount(width), rowBytes: lumaStride)
            var lumaOut = vImage_Buffer(data: planes.lumaOut + lumaStart * lumaRowBytes, height: vImagePixelCount(lumaRows),
                                        width: vImagePixelCount(width), rowBytes: lumaRowBytes)
            vImageCopyBuffer(&lumaIn, &lumaOut, 1, vImage_Flags(kvImageDoNotTile))

            // Interleave the I420 chroma planes into NV12's CbCr plane.
            var cb = vImage_Buffer(data: planes.cb + chromaStart * chromaStride, height: vImagePixelCount(chromaRows),
                                   width: vImagePixelCount(chromaWidth), rowBytes: chromaStride)
            var cr = vImage_Buffer(data: planes.cr + chromaStart * chromaStride, height: vImagePixelCount(chromaRows),
                                   width: vImagePixelCount(chromaWidth), rowBytes: chromaStride)
            let chromaOut = planes.chromaOut + chromaStart * chromaRowBytes
            let error: vImage_Error = withUnsafePointer(to: &cb) { cbPointer in
                withUnsafePointer(to: &cr) { crPointer in
                    var sources: [UnsafePointer<vImage_Buffer>?] = [cbPointer, crPointer]
                    var destinations: [UnsafeMutableRawPointer?] = [chromaOut, chromaOut + 1]
                    return vImageConvert_PlanarToChunky8(&sources, &destinations, 2, 2,
                                                         vImagePixelCount(chromaWidth), vImagePixelCount(chromaRows),
                                                         chromaRowBytes, vImage_Flags(kvImageDoNotTile))
                }
            }
            if error != kvImageNoError { failures.record(error) }
        }
        if let error = failures.first { throw AV1DecoderError.unsupportedPicture("chroma interleave \(error)") }

        // YouTube's SDR stereo is BT.709; the format description picks these up from the buffer.
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        return buffer
    }

    /// About 128 chroma rows per band, at most one band per core; small pictures stay serial.
    static func bands(forChromaRows rows: Int) -> Int {
        max(1, min(ProcessInfo.processInfo.activeProcessorCount, rows / 128))
    }

    private func allocate(width: Int, height: Int, format: OSType) throws -> CVPixelBuffer {
        if poolKey?.width != width || poolKey?.height != height || poolKey?.format != format {
            let attributes: [CFString: Any] = [
                kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height,
                kCVPixelBufferPixelFormatTypeKey: format,
                kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
                kCVPixelBufferMetalCompatibilityKey: true
            ]
            var created: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &created)
            guard status == kCVReturnSuccess, let created else { throw AV1DecoderError.pixelBuffer(status) }
            pool = created
            poolKey = (width, height, format)
        }
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &buffer)
        guard status == kCVReturnSuccess, let buffer else { throw AV1DecoderError.pixelBuffer(status) }
        return buffer
    }
}

/// Plane base addresses for the conversion bands, which touch disjoint rows only.
private struct Planes: @unchecked Sendable {
    let luma: UnsafeMutableRawPointer
    let cb: UnsafeMutableRawPointer
    let cr: UnsafeMutableRawPointer
    let lumaOut: UnsafeMutableRawPointer
    let chromaOut: UnsafeMutableRawPointer
}

/// Collects a vImage error from any band of a concurrent conversion.
private final class ConversionFailures: @unchecked Sendable {
    private let lock = NSLock()
    private var error: vImage_Error?
    var first: vImage_Error? { lock.withLock { error } }
    func record(_ value: vImage_Error) { lock.withLock { if error == nil { error = value } } }
}
