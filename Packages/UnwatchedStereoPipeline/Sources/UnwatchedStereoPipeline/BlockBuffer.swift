import CoreMedia
import Foundation

enum BlockBuffer {
    /// A block buffer holding a copy of `data`; an empty `data` fails instead of crashing.
    static func copying(_ data: Data) -> (CMBlockBuffer?, OSStatus) {
        guard !data.isEmpty else { return (nil, kCMBlockBufferBadLengthParameterErr) }
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: data.count,
                                                        blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
                                                        dataLength: data.count, flags: kCMBlockBufferAssureMemoryNowFlag,
                                                        blockBufferOut: &block)
        guard status == noErr, let block else { return (nil, status) }
        status = data.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0,
                                          dataLength: data.count)
        }
        return status == noErr ? (block, noErr) : (nil, status)
    }
}
