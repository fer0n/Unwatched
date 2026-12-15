import Foundation

public enum MP4Error: Error, Sendable, Equatable {
    case truncated
    case missingBox(String)
    case unsupported(String)
    case invalid(String)
}

/// Big-endian reader over a byte slice. Offsets are relative to the slice start.
struct MP4Reader {
    let data: Data
    private(set) var offset = 0

    init(_ data: Data) { self.data = data }

    var remaining: Int { data.count - offset }

    mutating func skip(_ count: Int) throws {
        guard count >= 0, count <= remaining else { throw MP4Error.truncated }
        offset += count
    }

    mutating func bytes(_ count: Int) throws -> Data {
        guard count >= 0, count <= remaining else { throw MP4Error.truncated }
        let start = data.startIndex + offset
        offset += count
        return data.subdata(in: start..<(start + count))
    }

    mutating func u8() throws -> UInt8 {
        guard remaining >= 1 else { throw MP4Error.truncated }
        defer { offset += 1 }
        return data[data.startIndex + offset]
    }

    mutating func u16() throws -> UInt16 { UInt16(try uint(2)) }
    mutating func u24() throws -> UInt32 { UInt32(try uint(3)) }
    mutating func u32() throws -> UInt32 { UInt32(try uint(4)) }
    mutating func u64() throws -> UInt64 { try uint(8) }
    mutating func s32() throws -> Int32 { Int32(bitPattern: try u32()) }

    /// Version byte and 24-bit flags of a full box.
    mutating func fullBoxHeader() throws -> (version: UInt8, flags: UInt32) {
        (try u8(), try u24())
    }

    private mutating func uint(_ count: Int) throws -> UInt64 {
        guard remaining >= count else { throw MP4Error.truncated }
        var value: UInt64 = 0
        let start = data.startIndex + offset
        for index in start..<(start + count) { value = value << 8 | UInt64(data[index]) }
        offset += count
        return value
    }
}

struct MP4Box {
    let type: String
    /// Offset of the box header within the parsed slice.
    let start: Int
    let size: Int
    let payload: Data

    /// Top-level boxes of `data`, in order.
    static func parse(_ data: Data) throws -> [MP4Box] {
        var boxes: [MP4Box] = []
        var reader = MP4Reader(data)
        while reader.remaining >= 8 {
            let start = reader.offset
            var size = Int(try reader.u32())
            let type = String(decoding: try reader.bytes(4), as: UTF8.self)
            var header = 8
            if size == 1 {
                let large = try reader.u64()
                guard large <= UInt64(Int.max) else { throw MP4Error.invalid("box size") }
                size = Int(large)
                header = 16
            } else if size == 0 {
                size = data.count - start
            }
            guard size >= header, size <= data.count - start else { throw MP4Error.truncated }
            let payload = try reader.bytes(size - header)
            boxes.append(MP4Box(type: type, start: start, size: size, payload: payload))
        }
        return boxes
    }

    func children(skipping prefix: Int = 0) throws -> [MP4Box] {
        guard prefix <= payload.count else { throw MP4Error.truncated }
        return try MP4Box.parse(payload.subdata(in: (payload.startIndex + prefix)..<payload.endIndex))
    }
}

extension Array where Element == MP4Box {
    func first(_ type: String) throws -> MP4Box {
        guard let box = first(where: { $0.type == type }) else { throw MP4Error.missingBox(type) }
        return box
    }
}
