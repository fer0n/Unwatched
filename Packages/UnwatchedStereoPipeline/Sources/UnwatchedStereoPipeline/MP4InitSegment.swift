import Foundation

/// The one track of a DASH initialization segment (YouTube's adaptive formats carry exactly one).
public struct MP4TrackInfo: Sendable, Equatable {
    public enum Media: Sendable, Equatable {
        /// `configOBUs` are the av1C box's configuration OBUs (usually the sequence header).
        case av1(width: Int, height: Int, configOBUs: Data)
        /// `avcC` is the complete avcC box payload (AVCDecoderConfigurationRecord).
        case h264(width: Int, height: Int, avcC: Data)
        /// `esDescriptor` is the esds payload after version/flags: the magic cookie Core Audio expects.
        case aac(sampleRate: Double, channels: Int, objectType: UInt8, esDescriptor: Data)
    }

    public let trackID: UInt32
    public let timescale: UInt32
    public let media: Media
    let defaults: FragmentDefaults
    /// For AV1: the complete av1C box payload, as VideoToolbox wants it in the format description.
    var av1C: Data?
    /// Media time the edit list maps to presentation time 0 (B-frame delay, AAC priming). In ticks.
    let editMediaTime: Int64

    struct FragmentDefaults: Sendable, Equatable {
        var duration: UInt32 = 0
        var size: UInt32 = 0
        var flags: UInt32 = 0
    }

    public static func parse(initSegment data: Data) throws -> MP4TrackInfo {
        let moov = try MP4Box.parse(data).first("moov")
        let moovChildren = try moov.children()
        let trak = try moovChildren.first("trak")
        let trakChildren = try trak.children()

        var tkhd = MP4Reader(try trakChildren.first("tkhd").payload)
        let tkhdVersion = try tkhd.fullBoxHeader().version
        try tkhd.skip(tkhdVersion == 1 ? 16 : 8)
        let trackID = try tkhd.u32()

        let mdiaChildren = try trakChildren.first("mdia").children()
        var mdhd = MP4Reader(try mdiaChildren.first("mdhd").payload)
        let mdhdVersion = try mdhd.fullBoxHeader().version
        try mdhd.skip(mdhdVersion == 1 ? 16 : 8)
        let timescale = try mdhd.u32()
        guard timescale > 0 else { throw MP4Error.invalid("timescale") }

        let stbl = try mdiaChildren.first("minf").children().first("stbl")
        let stsd = try stbl.children().first("stsd")
        // stsd: version/flags + entry count, then the sample entries.
        guard let entry = try stsd.children(skipping: 8).first else { throw MP4Error.missingBox("sample entry") }

        let media: Media
        var av1C: Data?
        switch entry.type {
        case "av01": (media, av1C) = try parseAV1(entry)
        case "avc1", "avc3": media = try parseH264(entry)
        case "mp4a": media = try parseAAC(entry)
        default: throw MP4Error.unsupported("sample entry \(entry.type)")
        }

        var defaults = FragmentDefaults()
        if let mvex = moovChildren.first(where: { $0.type == "mvex" }) {
            for trex in try mvex.children() where trex.type == "trex" {
                var reader = MP4Reader(trex.payload)
                _ = try reader.fullBoxHeader()
                guard try reader.u32() == trackID else { continue }
                _ = try reader.u32() // default_sample_description_index
                defaults = FragmentDefaults(duration: try reader.u32(), size: try reader.u32(), flags: try reader.u32())
            }
        }
        var info = MP4TrackInfo(trackID: trackID, timescale: timescale, media: media, defaults: defaults,
                                editMediaTime: try parseEditMediaTime(trakChildren))
        info.av1C = av1C
        return info
    }

    /// The first non-empty edit's media_time; 0 without an edit list.
    static func parseEditMediaTime(_ trakChildren: [MP4Box]) throws -> Int64 {
        guard let edts = trakChildren.first(where: { $0.type == "edts" }),
              let elst = try edts.children().first(where: { $0.type == "elst" }) else { return 0 }
        var reader = MP4Reader(elst.payload)
        let version = try reader.fullBoxHeader().version
        let count = try reader.u32()
        for _ in 0..<count {
            let mediaTime: Int64
            if version == 1 {
                _ = try reader.u64() // segment_duration
                mediaTime = Int64(bitPattern: try reader.u64())
            } else {
                _ = try reader.u32()
                mediaTime = Int64(Int32(bitPattern: try reader.u32()))
            }
            try reader.skip(4) // media_rate
            if mediaTime >= 0 { return mediaTime } // -1 is an empty edit
        }
        return 0
    }

    private static func parseH264(_ entry: MP4Box) throws -> Media {
        var reader = MP4Reader(entry.payload)
        try reader.skip(24)
        let width = Int(try reader.u16())
        let height = Int(try reader.u16())
        let avcC = try entry.children(skipping: 78).first("avcC")
        guard avcC.payload.count >= 7 else { throw MP4Error.truncated }
        return .h264(width: width, height: height, avcC: avcC.payload)
    }

    private static func parseAV1(_ entry: MP4Box) throws -> (Media, av1C: Data) {
        var reader = MP4Reader(entry.payload)
        // reserved(6) data_reference_index(2) pre_defined(2) reserved(2) pre_defined(12)
        try reader.skip(24)
        let width = Int(try reader.u16())
        let height = Int(try reader.u16())
        let av1C = try entry.children(skipping: 78).first("av1C")
        // av1C: marker/version, profile/level, tier/depth/..., delay byte; then configOBUs.
        guard av1C.payload.count >= 4 else { throw MP4Error.truncated }
        let configOBUs = av1C.payload.subdata(in: (av1C.payload.startIndex + 4)..<av1C.payload.endIndex)
        return (.av1(width: width, height: height, configOBUs: configOBUs), av1C.payload)
    }

    private static func parseAAC(_ entry: MP4Box) throws -> Media {
        var reader = MP4Reader(entry.payload)
        try reader.skip(8) // reserved(6) data_reference_index(2)
        let version = try reader.u16()
        try reader.skip(6) // revision(2) vendor(4)
        let channels = Int(try reader.u16())
        try reader.skip(6) // sample size(2) compression id(2) packet size(2)
        let sampleRate = Double(try reader.u32() >> 16)
        let childrenOffset = 28 + (version == 1 ? 16 : version == 2 ? 36 : 0)
        let esds = try entry.children(skipping: childrenOffset).first("esds")
        guard esds.payload.count > 4 else { throw MP4Error.truncated }
        let descriptor = esds.payload.subdata(in: (esds.payload.startIndex + 4)..<esds.payload.endIndex)
        let objectType = try Self.aacObjectType(esDescriptor: descriptor)
        guard sampleRate > 0, channels > 0 else { throw MP4Error.invalid("audio format") }
        return .aac(sampleRate: sampleRate, channels: channels, objectType: objectType, esDescriptor: descriptor)
    }

    /// The audio object type from the AudioSpecificConfig inside an ES_Descriptor (ISO 14496-1).
    static func aacObjectType(esDescriptor: Data) throws -> UInt8 {
        var reader = MP4Reader(esDescriptor)
        func descriptorLength() throws -> Int {
            var length = 0
            for _ in 0..<4 {
                let byte = try reader.u8()
                length = length << 7 | Int(byte & 0x7F)
                if byte & 0x80 == 0 { break }
            }
            return length
        }
        guard try reader.u8() == 0x03 else { throw MP4Error.invalid("ES_Descriptor") }
        _ = try descriptorLength()
        _ = try reader.u16() // ES_ID
        let flags = try reader.u8()
        if flags & 0x80 != 0 { try reader.skip(2) }                 // dependsOn_ES_ID
        if flags & 0x40 != 0 { try reader.skip(Int(try reader.u8())) } // URL
        if flags & 0x20 != 0 { try reader.skip(2) }                 // OCR_ES_Id
        guard try reader.u8() == 0x04 else { throw MP4Error.invalid("DecoderConfigDescriptor") }
        _ = try descriptorLength()
        try reader.skip(13) // objectTypeIndication, streamType, bufferSize, max/avg bitrate
        guard try reader.u8() == 0x05 else { throw MP4Error.invalid("DecoderSpecificInfo") }
        guard try descriptorLength() >= 2 else { throw MP4Error.invalid("AudioSpecificConfig") }
        let objectType = try reader.u8() >> 3
        guard objectType != 31 else { throw MP4Error.unsupported("extended AAC object type") }
        return objectType
    }
}

/// A `sidx` box: where each media segment sits in the file and when it starts.
public struct MP4SegmentIndex: Sendable, Equatable {
    public struct Segment: Sendable, Equatable {
        /// Absolute byte range in the media file.
        public let byteRange: ClosedRange<Int64>
        public let startTime: Double
        public let duration: Double
    }

    public let segments: [Segment]

    var endTime: Double { segments.last.map { $0.startTime + $0.duration } ?? 0 }

    /// `fileOffset` is the absolute offset of the sidx box itself (YouTube's indexRange start).
    public static func parse(_ data: Data, fileOffset: Int64) throws -> MP4SegmentIndex {
        let sidx = try MP4Box.parse(data).first("sidx")
        var reader = MP4Reader(sidx.payload)
        let version = try reader.fullBoxHeader().version
        _ = try reader.u32() // reference_ID
        let timescale = try reader.u32()
        guard timescale > 0 else { throw MP4Error.invalid("sidx timescale") }
        let earliest = version == 0 ? UInt64(try reader.u32()) : try reader.u64()
        let firstOffset = version == 0 ? UInt64(try reader.u32()) : try reader.u64()
        try reader.skip(2)
        let count = Int(try reader.u16())

        guard firstOffset < Int64.max / 2, earliest < Int64.max / 2 else { throw MP4Error.invalid("sidx offset") }
        var offset = fileOffset + Int64(sidx.start + sidx.size) + Int64(firstOffset)
        var time = earliest
        var segments: [Segment] = []
        segments.reserveCapacity(count)
        for _ in 0..<count {
            let reference = try reader.u32()
            guard reference & 0x8000_0000 == 0 else { throw MP4Error.unsupported("hierarchical sidx") }
            let size = Int64(reference & 0x7FFF_FFFF)
            let duration = try reader.u32()
            _ = try reader.u32() // SAP fields
            guard size > 0 else { throw MP4Error.invalid("empty segment") }
            segments.append(Segment(byteRange: offset...(offset + size - 1),
                                    startTime: Double(time) / Double(timescale),
                                    duration: Double(duration) / Double(timescale)))
            offset += size
            time += UInt64(duration)
        }
        guard !segments.isEmpty else { throw MP4Error.invalid("no segments") }
        return MP4SegmentIndex(segments: segments)
    }

    /// The segment that contains `time`, clamped to the first and last segment.
    public func segmentIndex(containing time: Double) -> Int {
        guard let index = segments.lastIndex(where: { $0.startTime <= time }) else { return 0 }
        return index
    }
}
