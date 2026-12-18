import Foundation

/// One compressed access unit from a movie fragment.
public struct MP4Sample: Sendable {
    public let data: Data
    /// Decode time in track timescale ticks.
    public let decodeTime: Int64
    public let compositionOffset: Int64
    public let duration: UInt32
    public let isSync: Bool

    public var presentationTime: Int64 { decodeTime + compositionOffset }
}

enum MP4Fragment {
    /// All samples of `track` in a media segment (one or more moof/mdat pairs).
    /// `fileOffset` is the segment's absolute offset, needed only for an explicit base_data_offset.
    static func samples(in segment: Data, fileOffset: Int64, track: MP4TrackInfo) throws -> [MP4Sample] {
        var samples: [MP4Sample] = []
        for moof in try MP4Box.parse(segment) where moof.type == "moof" {
            for traf in try moof.children() where traf.type == "traf" {
                try parseTrackFragment(traf, moofStart: moof.start, segment: segment,
                                       fileOffset: fileOffset, track: track, into: &samples)
            }
        }
        return samples
    }

    private static func parseTrackFragment(_ traf: MP4Box, moofStart: Int, segment: Data, fileOffset: Int64,
                                           track: MP4TrackInfo, into samples: inout [MP4Sample]) throws {
        let children = try traf.children()
        var tfhd = MP4Reader(try children.first("tfhd").payload)
        let tfhdFlags = try tfhd.fullBoxHeader().flags
        guard try tfhd.u32() == track.trackID else { return }
        var base = Int64(moofStart)
        if tfhdFlags & 0x01 != 0 {
            let dataOffset = try tfhd.u64()
            guard dataOffset < Int64.max / 2 else { throw MP4Error.invalid("base data offset") }
            base = Int64(dataOffset) - fileOffset
        }
        if tfhdFlags & 0x02 != 0 { _ = try tfhd.u32() } // sample_description_index
        var defaults = track.defaults
        if tfhdFlags & 0x08 != 0 { defaults.duration = try tfhd.u32() }
        if tfhdFlags & 0x10 != 0 { defaults.size = try tfhd.u32() }
        if tfhdFlags & 0x20 != 0 { defaults.flags = try tfhd.u32() }

        var decodeTime: Int64 = 0
        if let tfdt = children.first(where: { $0.type == "tfdt" }) {
            var reader = MP4Reader(tfdt.payload)
            let version = try reader.fullBoxHeader().version
            let time = version == 1 ? try reader.u64() : UInt64(try reader.u32())
            guard time < Int64.max / 2 else { throw MP4Error.invalid("decode time") }
            decodeTime = Int64(time)
        }

        var dataOffset = base
        for trun in children where trun.type == "trun" {
            var reader = MP4Reader(trun.payload)
            let (version, flags) = try reader.fullBoxHeader()
            let count = Int(try reader.u32())
            if flags & 0x001 != 0 { dataOffset = base + Int64(try reader.s32()) }
            let firstFlags: UInt32? = flags & 0x004 != 0 ? try reader.u32() : nil
            for index in 0..<count {
                let duration = flags & 0x100 != 0 ? try reader.u32() : defaults.duration
                let size = flags & 0x200 != 0 ? try reader.u32() : defaults.size
                var sampleFlags = flags & 0x400 != 0 ? try reader.u32() : defaults.flags
                if index == 0, let firstFlags { sampleFlags = firstFlags }
                var composition: Int64 = 0
                if flags & 0x800 != 0 {
                    let raw = try reader.u32()
                    composition = version == 0 ? Int64(raw) : Int64(Int32(bitPattern: raw))
                }
                let start = Int(dataOffset), end = start + Int(size)
                guard start >= 0, size > 0, end <= segment.count else { throw MP4Error.truncated }
                let data = segment.subdata(in: (segment.startIndex + start)..<(segment.startIndex + end))
                samples.append(MP4Sample(data: data, decodeTime: decodeTime,
                                         compositionOffset: composition - track.editMediaTime,
                                         duration: duration, isSync: sampleFlags & 0x0001_0000 == 0))
                dataOffset += Int64(size)
                decodeTime += Int64(duration)
            }
        }
    }
}
