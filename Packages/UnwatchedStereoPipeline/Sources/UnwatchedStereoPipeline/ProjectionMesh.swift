import Foundation
import simd

public enum ProjectionMeshError: Error, Sendable, Equatable {
    case truncated
    case unsupportedEncoding(String)
    case invalid(String)
}

/// A Spherical Video V2 projection mesh (`mshp`), as YouTube ships it in WebM's ProjectionPrivate.
/// Triangles only (strips and fans are expanded). Coordinates are right-handed, +Y up, -Z forward;
/// texture coordinates have their origin at the bottom left and cover one eye's view.
public struct ProjectionMesh: Sendable, Equatable {
    public var positions: [SIMD3<Float>]
    public var textureCoordinates: [SIMD2<Float>]
    public var triangles: [UInt32]

    /// `payload` is the `mshp` box body: version/flags, CRC, encoding, then `mesh` boxes.
    /// A stereo frame shares the first mesh between both eyes, so only that one is returned.
    public static func parse(mshp payload: Data) throws -> ProjectionMesh {
        let bytes = [UInt8](payload)
        guard bytes.count >= 12 else { throw ProjectionMeshError.truncated }
        let encoding = String(decoding: bytes[8..<12], as: UTF8.self)
        var meshes = Data(bytes[12...])
        switch encoding {
        case "raw ": break
        case "dfl8":
            guard let inflated = try? (meshes as NSData).decompressed(using: .zlib) as Data else {
                throw ProjectionMeshError.invalid("deflate")
            }
            meshes = inflated
        default: throw ProjectionMeshError.unsupportedEncoding(encoding)
        }
        let boxes = [UInt8](meshes)
        var offset = 0
        while offset + 8 <= boxes.count {
            let size = Int(UInt32(boxes[offset]) << 24 | UInt32(boxes[offset + 1]) << 16
                           | UInt32(boxes[offset + 2]) << 8 | UInt32(boxes[offset + 3]))
            guard size >= 8, offset + size <= boxes.count else { throw ProjectionMeshError.truncated }
            if String(decoding: boxes[(offset + 4)..<(offset + 8)], as: UTF8.self) == "mesh" {
                return try parseMesh(Array(boxes[(offset + 8)..<(offset + size)]))
            }
            offset += size
        }
        throw ProjectionMeshError.invalid("no mesh box")
    }

    private static func parseMesh(_ bytes: [UInt8]) throws -> ProjectionMesh {
        var bits = BitReader(bytes)
        _ = try bits.read(1)
        let coordinateCount = Int(try bits.read(31))
        guard coordinateCount > 0, coordinateCount < 1 << 20 else { throw ProjectionMeshError.invalid("coordinate count") }
        var coordinates: [Float] = []
        coordinates.reserveCapacity(coordinateCount)
        for _ in 0..<coordinateCount { coordinates.append(Float(bitPattern: UInt32(try bits.read(32)))) }
        _ = try bits.read(1)
        let vertexCount = Int(try bits.read(31))
        guard vertexCount > 0, vertexCount < 1 << 20 else { throw ProjectionMeshError.invalid("vertex count") }
        let coordinateBits = bitWidth(coordinateCount * 2)
        var indices = [Int](repeating: 0, count: 5)
        var positions: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = []
        positions.reserveCapacity(vertexCount)
        uvs.reserveCapacity(vertexCount)
        for _ in 0..<vertexCount {
            for component in 0..<5 {
                indices[component] += zigzag(try bits.read(coordinateBits))
                guard coordinates.indices.contains(indices[component]) else { throw ProjectionMeshError.invalid("coordinate index") }
            }
            positions.append(SIMD3(coordinates[indices[0]], coordinates[indices[1]], coordinates[indices[2]]))
            uvs.append(SIMD2(coordinates[indices[3]], coordinates[indices[4]]))
        }
        bits.align()
        _ = try bits.read(1)
        let listCount = Int(try bits.read(31))
        let vertexBits = bitWidth(vertexCount * 2)
        var triangles: [UInt32] = []
        for _ in 0..<listCount {
            _ = try bits.read(8) // texture id
            let type = try bits.read(8)
            _ = try bits.read(1)
            let count = Int(try bits.read(31))
            var list: [UInt32] = []
            list.reserveCapacity(min(count, vertexCount * 6))
            var current = 0
            for _ in 0..<count {
                current += zigzag(try bits.read(vertexBits))
                guard current >= 0, current < vertexCount else { throw ProjectionMeshError.invalid("vertex index") }
                list.append(UInt32(current))
            }
            bits.align()
            switch type {
            case 0: triangles += list.prefix(list.count - list.count % 3)
            case 1:
                guard list.count >= 3 else { continue }
                for index in 2..<list.count {
                    let (a, b, c) = (list[index - 2], list[index - 1], list[index])
                    guard a != b, b != c, a != c else { continue } // degenerate strip joints
                    triangles += index.isMultiple(of: 2) ? [a, b, c] : [b, a, c]
                }
            case 2:
                guard list.count >= 3 else { continue }
                for index in 2..<list.count { triangles += [list[0], list[index - 1], list[index]] }
            default: throw ProjectionMeshError.invalid("index type \(type)")
            }
        }
        guard !triangles.isEmpty else { throw ProjectionMeshError.invalid("no triangles") }
        return ProjectionMesh(positions: positions, textureCoordinates: uvs, triangles: triangles)
    }

    /// True when no vertex lies behind the viewer (VR180). Full spheres and cubes (360°) are not.
    public var isFrontHemisphere: Bool {
        positions.allSatisfy { $0.z <= 0.01 * max(1, simd_length($0)) }
    }

    /// A unit UV sphere for plain equirectangular 360° streams, in the same conventions as a
    /// parsed mesh: u grows left to right from behind the viewer, v bottom to top.
    public static func equirectangular(columns: Int = 96, rows: Int = 48) -> ProjectionMesh {
        var positions: [SIMD3<Float>] = [], uvs: [SIMD2<Float>] = [], triangles: [UInt32] = []
        for row in 0...rows {
            let v = Float(row) / Float(rows)
            let elevation = (v - 0.5) * .pi
            for column in 0...columns {
                let u = Float(column) / Float(columns)
                let azimuth = (u - 0.5) * 2 * .pi
                positions.append(SIMD3(sin(azimuth) * cos(elevation), sin(elevation), -cos(azimuth) * cos(elevation)))
                uvs.append(SIMD2(u, v))
            }
        }
        let stride = UInt32(columns + 1)
        for row in 0..<UInt32(rows) {
            for column in 0..<UInt32(columns) {
                let a = row * stride + column, b = a + 1, c = a + stride, d = c + 1
                triangles += [a, c, b, b, c, d]
            }
        }
        return ProjectionMesh(positions: positions, textureCoordinates: uvs, triangles: triangles)
    }

    private static func bitWidth(_ value: Int) -> Int {
        max(1, Int.bitWidth - (value - 1).leadingZeroBitCount)
    }

    private static func zigzag(_ value: UInt64) -> Int {
        Int(value >> 1) ^ -Int(value & 1)
    }
}

private struct BitReader {
    let bytes: [UInt8]
    var position = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func read(_ count: Int) throws -> UInt64 {
        guard position + count <= bytes.count * 8 else { throw ProjectionMeshError.truncated }
        var value: UInt64 = 0
        for _ in 0..<count {
            value = value << 1 | UInt64(bytes[position >> 3] >> (7 - UInt8(position & 7)) & 1)
            position += 1
        }
        return value
    }

    mutating func align() { position = (position + 7) & ~7 }
}
