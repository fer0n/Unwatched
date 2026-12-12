import AudioToolbox
import CoreMedia
import CoreVideo
import Foundation
import UnwatchedStereoCore

public enum StereoSampleError: Error, Sendable, Equatable {
    case format(OSStatus)
    case sample(OSStatus)
}

/// Wraps decoded frames as frame-packed stereo samples. The view packing in the format
/// description is what makes RealityKit present both eyes instead of the packed 2D picture.
/// Mono (nil) frames go out without stereo extensions.
final class StereoVideoSampleFactory {
    private let packing: StereoPacking?
    private var cached: (base: CMVideoFormatDescription, stereo: CMVideoFormatDescription)?

    init(packing: StereoPacking?) { self.packing = packing }

    func sample(_ buffer: CVPixelBuffer, presentationTime: CMTime, duration: CMTime) throws -> CMSampleBuffer {
        let format = try formatDescription(for: buffer)
        var timing = CMSampleTimingInfo(duration: duration, presentationTimeStamp: presentationTime, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                                                              sampleTiming: &timing, sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw StereoSampleError.sample(status) }
        return sample
    }

    private func formatDescription(for buffer: CVPixelBuffer) throws -> CMVideoFormatDescription {
        if let cached, CMVideoFormatDescriptionMatchesImageBuffer(cached.base, imageBuffer: buffer) { return cached.stereo }
        var base: CMVideoFormatDescription?
        var status = CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &base)
        guard status == noErr, let base else { throw StereoSampleError.format(status) }
        var extensions = CMFormatDescriptionGetExtensions(base) as? [String: Any] ?? [:]
        if let packing {
            extensions[kCMFormatDescriptionExtension_ViewPackingKind as String] = packing == .sideBySide
                ? kCMFormatDescriptionViewPackingKind_SideBySide : kCMFormatDescriptionViewPackingKind_OverUnder
            extensions[kCMFormatDescriptionExtension_HasLeftStereoEyeView as String] = true
            extensions[kCMFormatDescriptionExtension_HasRightStereoEyeView as String] = true
        }
        let dimensions = CMVideoFormatDescriptionGetDimensions(base)
        var stereo: CMVideoFormatDescription?
        status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: CVPixelBufferGetPixelFormatType(buffer),
                                                width: dimensions.width, height: dimensions.height,
                                                extensions: extensions as CFDictionary, formatDescriptionOut: &stereo)
        guard status == noErr, let stereo else { throw StereoSampleError.format(status) }
        cached = (base, stereo)
        return stereo
    }
}

/// Compressed AAC access units for AVSampleBufferAudioRenderer, which decodes them itself.
final class AACSampleFactory {
    let format: CMAudioFormatDescription

    init(sampleRate: Double, channels: Int, objectType: UInt8, esDescriptor: Data) throws {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: AudioFormatFlags(objectType),
            mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        var created: CMAudioFormatDescription?
        let status = esDescriptor.withUnsafeBytes { cookie in
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &description, layoutSize: 0, layout: nil,
                                           magicCookieSize: cookie.count, magicCookie: cookie.baseAddress,
                                           extensions: nil, formatDescriptionOut: &created)
        }
        guard status == noErr, let created else { throw StereoSampleError.format(status) }
        format = created
    }

    func sample(_ bytes: Data, presentationTime: CMTime) throws -> CMSampleBuffer {
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes.count,
                                                        blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                                        dataLength: bytes.count, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                        blockBufferOut: &block)
        guard status == noErr, let block else { throw StereoSampleError.sample(status) }
        status = bytes.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes.count)
        }
        guard status == noErr else { throw StereoSampleError.sample(status) }
        var packet = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(bytes.count))
        var sample: CMSampleBuffer?
        status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format,
                                                                      sampleCount: 1, presentationTimeStamp: presentationTime,
                                                                      packetDescriptions: &packet, sampleBufferOut: &sample)
        guard status == noErr, let sample else { throw StereoSampleError.sample(status) }
        return sample
    }
}
