import Foundation

/// Minimal EBML reading for WebM DASH: element IDs keep their marker bits, sizes drop them.
enum EBML {
    struct Element {
        let id: UInt32
        /// Offset of the element's header within the parsed slice.
        let start: Int
        /// Offset of the element's data within the parsed slice.
        let dataStart: Int
        /// nil for an unknown size (live streams); YouTube's on-demand files always state it.
        let size: Int?
        var dataEnd: Int? { size.map { dataStart + $0 } }
    }

    static let segment: UInt32 = 0x1853_8067
    static let info: UInt32 = 0x1549_A966
    static let timecodeScale: UInt32 = 0x2A_D7B1
    static let duration: UInt32 = 0x4489
    static let tracks: UInt32 = 0x1654_AE6B
    static let trackEntry: UInt32 = 0xAE
    static let trackNumber: UInt32 = 0xD7
    static let trackType: UInt32 = 0x83
    static let codecID: UInt32 = 0x86
    static let video: UInt32 = 0xE0
    static let pixelWidth: UInt32 = 0xB0
    static let pixelHeight: UInt32 = 0xBA
    static let stereoMode: UInt32 = 0x53B8
    static let projection: UInt32 = 0x7670
    static let projectionType: UInt32 = 0x7671
    static let projectionPrivate: UInt32 = 0x7672
    static let cues: UInt32 = 0x1C53_BB6B
    static let cuePoint: UInt32 = 0xBB
    static let cueTime: UInt32 = 0xB3
    static let cueTrackPositions: UInt32 = 0xB7
    static let cueTrack: UInt32 = 0xF7
    static let cueClusterPosition: UInt32 = 0xF1
    static let cluster: UInt32 = 0x1F43_B675
    static let clusterTimecode: UInt32 = 0xE7
    static let simpleBlock: UInt32 = 0xA3
    static let blockGroup: UInt32 = 0xA0
    static let block: UInt32 = 0xA1
    static let referenceBlock: UInt32 = 0xFB

    static func readID(_ data: Data, at offset: Int) throws -> (UInt32, Int) {
        let (value, length) = try readVInt(data, at: offset, keepMarker: true)
        guard length <= 4 else { throw MP4Error.invalid("EBML id") }
        return (UInt32(value), length)
    }

    /// Returns nil as the value for the reserved all-ones (unknown) size.
    static func readSize(_ data: Data, at offset: Int) throws -> (Int?, Int) {
        let (value, length) = try readVInt(data, at: offset, keepMarker: false)
        let unknown = (UInt64(1) << (7 * UInt64(length))) - 1
        guard value != unknown else { return (nil, length) }
        // halved, so that offset + size can't overflow
        guard value <= UInt64(Int.max / 2) else { throw MP4Error.invalid("EBML size") }
        return (Int(value), length)
    }

    static func readVInt(_ data: Data, at offset: Int, keepMarker: Bool) throws -> (UInt64, Int) {
        guard offset < data.count else { throw MP4Error.truncated }
        let first = data[data.startIndex + offset]
        guard first != 0 else { throw MP4Error.invalid("EBML vint") }
        let length = first.leadingZeroBitCount + 1
        guard offset + length <= data.count else { throw MP4Error.truncated }
        var value = UInt64(keepMarker ? first : first & (0xFF >> length))
        for index in 1..<length { value = value << 8 | UInt64(data[data.startIndex + offset + index]) }
        return (value, length)
    }

    /// Elements between `start` and `end`. With `partial`, an element cut off by the end of the
    /// slice is still returned (the init range ends inside the Segment) and iteration stops there.
    static func elements(in data: Data, from start: Int = 0, to end: Int? = nil, partial: Bool = false) throws -> [Element] {
        let limit = end ?? data.count
        var elements: [Element] = []
        var offset = start
        while offset < limit {
            guard let (id, idLength) = try? readID(data, at: offset),
                  let (size, sizeLength) = try? readSize(data, at: offset + idLength) else {
                if partial { break }
                throw MP4Error.truncated
            }
            let element = Element(id: id, start: offset, dataStart: offset + idLength + sizeLength, size: size)
            elements.append(element)
            guard let elementEnd = element.dataEnd, elementEnd <= limit else {
                if partial || element.size == nil { break }
                throw MP4Error.truncated
            }
            offset = elementEnd
        }
        return elements
    }

    static func uint(_ data: Data, _ element: Element) throws -> UInt64 {
        guard let size = element.size, size <= 8, element.dataStart + size <= data.count else { throw MP4Error.truncated }
        var value: UInt64 = 0
        for index in 0..<size { value = value << 8 | UInt64(data[data.startIndex + element.dataStart + index]) }
        return value
    }

    static func float(_ data: Data, _ element: Element) throws -> Double {
        let bits = try uint(data, element)
        switch element.size {
        case 4: return Double(Float(bitPattern: UInt32(bits)))
        case 8: return Double(bitPattern: bits)
        default: throw MP4Error.invalid("EBML float")
        }
    }

    static func string(_ data: Data, _ element: Element) throws -> String {
        guard let end = element.dataEnd, end <= data.count else { throw MP4Error.truncated }
        let bytes = data.subdata(in: (data.startIndex + element.dataStart)..<(data.startIndex + end))
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    static func children(of element: Element, in data: Data) throws -> [Element] {
        try elements(in: data, from: element.dataStart, to: element.dataEnd ?? data.count, partial: true)
    }
}

/// The video track of a WebM DASH representation (YouTube serves VP9 this way).
public struct WebMTrackInfo: Sendable, Equatable {
    public let trackNumber: UInt64
    public let codecID: String
    public let width: Int
    public let height: Int
    /// Matroska StereoMode: 0 mono, 1 side by side (left first), 3 top-bottom (left first).
    public var stereoMode: UInt64 = 0
    /// Matroska ProjectionType: 0 rectangular, 1 equirectangular, 2 cubemap, 3 mesh.
    public var projectionType: UInt64 = 0
    /// For a mesh: the Spherical Video V2 `mshp` box payload (full box header first).
    public var projectionPrivate: Data?
    /// Ticks per second of block timestamps: 1e9 / TimecodeScale.
    public let ticksPerSecond: Int32
    /// Absolute offsets: where the Segment's data starts (cue positions count from here) and ends.
    let segmentDataStart: Int64
    let segmentEnd: Int64
    let durationTicks: Double?

    /// `data` starts at file offset 0 and reaches at least past the Tracks element.
    public static func parse(initSegment data: Data) throws -> WebMTrackInfo {
        let top = try EBML.elements(in: data, partial: true)
        guard let segment = top.first(where: { $0.id == EBML.segment }) else { throw MP4Error.missingBox("Segment") }
        guard let segmentSize = segment.size else { throw MP4Error.unsupported("live WebM (unknown segment size)") }
        let children = try EBML.children(of: segment, in: data)

        var timecodeScale: UInt64 = 1_000_000
        var duration: Double?
        if let info = children.first(where: { $0.id == EBML.info }) {
            for element in try EBML.children(of: info, in: data) {
                if element.id == EBML.timecodeScale { timecodeScale = try EBML.uint(data, element) }
                if element.id == EBML.duration { duration = try EBML.float(data, element) }
            }
        }
        guard timecodeScale > 0, 1_000_000_000 % timecodeScale == 0 else { throw MP4Error.unsupported("TimecodeScale \(timecodeScale)") }

        guard let tracks = children.first(where: { $0.id == EBML.tracks }) else { throw MP4Error.missingBox("Tracks") }
        for entry in try EBML.children(of: tracks, in: data) where entry.id == EBML.trackEntry {
            var number: UInt64?, type: UInt64?, codec = "", width = 0, height = 0
            var stereoMode: UInt64 = 0, projectionType: UInt64 = 0, projectionPrivate: Data?
            for element in try EBML.children(of: entry, in: data) {
                switch element.id {
                case EBML.trackNumber: number = try EBML.uint(data, element)
                case EBML.trackType: type = try EBML.uint(data, element)
                case EBML.codecID: codec = try EBML.string(data, element)
                case EBML.video:
                    for field in try EBML.children(of: element, in: data) {
                        if field.id == EBML.pixelWidth { width = Int(clamping: try EBML.uint(data, field)) }
                        if field.id == EBML.pixelHeight { height = Int(clamping: try EBML.uint(data, field)) }
                        if field.id == EBML.stereoMode { stereoMode = try EBML.uint(data, field) }
                        if field.id == EBML.projection {
                            for part in try EBML.children(of: field, in: data) {
                                if part.id == EBML.projectionType { projectionType = try EBML.uint(data, part) }
                                if part.id == EBML.projectionPrivate, let end = part.dataEnd, end <= data.count {
                                    projectionPrivate = data.subdata(in: (data.startIndex + part.dataStart)..<(data.startIndex + end))
                                }
                            }
                        }
                    }
                default: break
                }
            }
            guard type == 1, let number else { continue } // 1: video
            return WebMTrackInfo(trackNumber: number, codecID: codec, width: width, height: height,
                                 stereoMode: stereoMode, projectionType: projectionType,
                                 projectionPrivate: projectionPrivate,
                                 ticksPerSecond: Int32(1_000_000_000 / timecodeScale),
                                 segmentDataStart: Int64(segment.dataStart),
                                 segmentEnd: Int64(segment.dataStart + segmentSize), durationTicks: duration)
        }
        throw MP4Error.missingBox("video TrackEntry")
    }

    /// Clusters as segments, from the Cues element.
    func segmentIndex(cues data: Data) throws -> MP4SegmentIndex {
        guard let cues = try EBML.elements(in: data).first(where: { $0.id == EBML.cues }) else { throw MP4Error.missingBox("Cues") }
        var points: [(time: UInt64, position: Int64)] = []
        for point in try EBML.children(of: cues, in: data) where point.id == EBML.cuePoint {
            var time: UInt64?
            for element in try EBML.children(of: point, in: data) {
                if element.id == EBML.cueTime { time = try EBML.uint(data, element) }
                guard element.id == EBML.cueTrackPositions, let time else { continue }
                var track: UInt64?, position: UInt64?
                for field in try EBML.children(of: element, in: data) {
                    if field.id == EBML.cueTrack { track = try EBML.uint(data, field) }
                    if field.id == EBML.cueClusterPosition { position = try EBML.uint(data, field) }
                }
                if track == trackNumber, let position {
                    guard position < Int64.max / 2 else { throw MP4Error.invalid("cue position") }
                    points.append((time, Int64(position)))
                }
            }
        }
        points.sort { $0.position < $1.position }
        guard !points.isEmpty else { throw MP4Error.invalid("no cue points") }
        var segments: [MP4SegmentIndex.Segment] = []
        for (number, point) in points.enumerated() {
            let start = segmentDataStart + point.position
            let end = number + 1 < points.count ? segmentDataStart + points[number + 1].position : segmentEnd
            let nextTime = number + 1 < points.count ? Double(points[number + 1].time) : (durationTicks ?? Double(point.time))
            guard end > start else { throw MP4Error.invalid("cue order") }
            segments.append(MP4SegmentIndex.Segment(
                byteRange: start...(end - 1),
                startTime: Double(point.time) / Double(ticksPerSecond),
                duration: max(0, nextTime - Double(point.time)) / Double(ticksPerSecond)))
        }
        return MP4SegmentIndex(segments: segments)
    }

    /// The video frames of one or more Clusters, in order. Timestamps are ticks of `ticksPerSecond`.
    func samples(inClusters data: Data) throws -> [MP4Sample] {
        var frames: [(data: Data, time: Int64, isSync: Bool)] = []
        for cluster in try EBML.elements(in: data) where cluster.id == EBML.cluster {
            var clusterTime: Int64 = 0
            for element in try EBML.children(of: cluster, in: data) {
                switch element.id {
                case EBML.clusterTimecode:
                    guard let time = Int64(exactly: try EBML.uint(data, element)), time < Int64.max / 2 else {
                        throw MP4Error.invalid("cluster time")
                    }
                    clusterTime = time
                case EBML.simpleBlock:
                    if let frame = try block(element, in: data, clusterTime: clusterTime, simple: true) { frames.append(frame) }
                case EBML.blockGroup:
                    let children = try EBML.children(of: element, in: data)
                    let isKey = !children.contains { $0.id == EBML.referenceBlock }
                    if let block = children.first(where: { $0.id == EBML.block }),
                       let frame = try self.block(block, in: data, clusterTime: clusterTime, simple: false) {
                        frames.append((frame.data, frame.time, isKey))
                    }
                default: break
                }
            }
        }
        // VP9 in WebM has no reordering: block order is presentation order. Durations come from the next frame.
        return frames.enumerated().map { index, frame in
            let next = index + 1 < frames.count ? frames[index + 1].time : frame.time
            return MP4Sample(data: frame.data, decodeTime: frame.time, compositionOffset: 0,
                             duration: UInt32(clamping: max(0, next - frame.time)), isSync: frame.isSync)
        }
    }

    private func block(_ element: EBML.Element, in data: Data, clusterTime: Int64,
                       simple: Bool) throws -> (data: Data, time: Int64, isSync: Bool)? {
        guard let end = element.dataEnd, end <= data.count else { throw MP4Error.truncated }
        let (track, trackLength) = try EBML.readVInt(data, at: element.dataStart, keepMarker: false)
        guard track == trackNumber else { return nil }
        let header = element.dataStart + trackLength
        guard header + 3 <= end else { throw MP4Error.truncated }
        guard header + 3 < end else { return nil }
        let relative = Int16(bitPattern: UInt16(data[data.startIndex + header]) << 8 | UInt16(data[data.startIndex + header + 1]))
        let flags = data[data.startIndex + header + 2]
        guard flags & 0x06 == 0 else { throw MP4Error.unsupported("laced video block") }
        let payload = data.subdata(in: (data.startIndex + header + 3)..<(data.startIndex + end))
        return (payload, clusterTime + Int64(relative), simple ? flags & 0x80 != 0 : true)
    }
}

/// One WebM DASH representation: init (EBML header up to Tracks), Cues, and Clusters.
public struct WebMTrack: SegmentedTrack {
    public let info: WebMTrackInfo
    public let index: MP4SegmentIndex
    let loader: any ByteRangeLoading

    public var ticksPerSecond: Int32 { info.ticksPerSecond }

    public static func open(loader: any ByteRangeLoading,
                            initRange: ClosedRange<Int64>, indexRange: ClosedRange<Int64>) async throws -> WebMTrack {
        guard initRange.lowerBound == 0 else { throw MP4Error.unsupported("init range not at file start") }
        let info: WebMTrackInfo
        let index: MP4SegmentIndex
        if initRange.upperBound + 1 == indexRange.lowerBound {
            let data = try await loader.load(0...indexRange.upperBound)
            let split = Int(indexRange.lowerBound)
            info = try WebMTrackInfo.parse(initSegment: data.prefix(split))
            index = try info.segmentIndex(cues: data.subdata(in: split..<data.count))
        } else {
            async let initData = loader.load(initRange)
            async let cueData = loader.load(indexRange)
            info = try WebMTrackInfo.parse(initSegment: try await initData)
            index = try info.segmentIndex(cues: try await cueData)
        }
        return WebMTrack(info: info, index: index, loader: loader)
    }

    public func samples(inSegment number: Int) async throws -> [MP4Sample] {
        let data = try await loader.load(index.segments[number].byteRange)
        try Task.checkCancellation()
        return try info.samples(inClusters: data)
    }
}
