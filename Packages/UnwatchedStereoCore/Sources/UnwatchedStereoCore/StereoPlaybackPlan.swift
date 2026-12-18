import Foundation

public struct StereoPlaybackPlan: Sendable, Equatable {
    public let video: StereoStreamFormat
    public let audio: StereoStreamFormat
    /// nil: mono, or (for `.mesh`) not known until the stream's own metadata is read.
    public let packing: StereoPacking?
    public let codec: StereoCodec
    public let duration: Double
    public let projection: StereoProjection
    /// For `.mesh`: the WebM representation whose init segment carries the mesh and stereo mode.
    public let projectionSource: StereoStreamFormat?

    public init(video: StereoStreamFormat, audio: StereoStreamFormat, packing: StereoPacking?, codec: StereoCodec,
                duration: Double, projection: StereoProjection = .rectangular, projectionSource: StereoStreamFormat? = nil) {
        self.video = video
        self.audio = audio
        self.packing = packing
        self.codec = codec
        self.duration = duration
        self.projection = projection
        self.projectionSource = projectionSource
    }

    public var eyeWidth: Int { packing == .sideBySide ? video.width / 2 : video.width }
    public var eyeHeight: Int { packing == .topBottom ? video.height / 2 : video.height }
    public var aspectRatio: Double { Double(eyeWidth) / Double(eyeHeight) }
}

/// What the device decodes in real time. Software AV1 (dav1d) on an M2 Vision Pro keeps up with
/// 4K60 but not with YouTube's VR180 7680 × 4096 at 60 fps; hardware decoders have no limit here.
public struct StereoDecodeBudget: Sendable, Equatable {
    /// Pixels per second (width × height × fps) per codec; a missing codec is unlimited.
    public var maxPixelRate: [StereoCodec: Int]
    /// Tie-break between codecs offering the same resolution, e.g. hardware before software.
    public var preference: [StereoCodec]
    /// The quality setting's cap on `StereoStreamFormat.qualityHeight`, 0 for none. Unlike the
    /// device limits it gives way: with nothing within it, the smallest stream plays.
    public var maxHeight: Int

    public init(maxPixelRate: [StereoCodec: Int] = [:], preference: [StereoCodec] = [.av1, .vp9, .h264],
                maxHeight: Int = 0) {
        self.maxPixelRate = maxPixelRate
        self.preference = preference
        self.maxHeight = maxHeight
    }

    public func capped(at height: Int) -> StereoDecodeBudget {
        var budget = self
        budget.maxHeight = height
        return budget
    }

    public static let unlimited = StereoDecodeBudget()
    /// Software AV1 on the M2 Vision Pro: 4K60, i.e. 3840 × 2160 × 60 (the same rate as
    /// 3840 × 4320 × 30). Measured on the device (2026-12-06, 7680 × 4096): dav1d alone 57 fps,
    /// with the NV12 copy 51 fps, so 8K60 cannot keep up; 8K30 would, but leaves too little
    /// headroom for rendering and heat over a whole video.
    public static let softwareAV1PixelRate = 3840 * 2160 * 60

    func allows(_ format: StereoStreamFormat) -> Bool {
        guard let codec = format.codec, let limit = maxPixelRate[codec] else { return true }
        return format.width * format.height * max(1, format.fps) <= limit
    }
}

/// Which kind of content a session plays.
public enum StereoContentKind: Sendable, Equatable {
    /// Frame-packed 3D on a flat surface (`RECTANGULAR` with a `stereoLayout`).
    case frameCompatible
    /// 180° and 360°, mono or stereo (`EQUIRECTANGULAR*` or `MESH`).
    case immersive
}

extension StereoStreamCatalog {
    public func plans(for kind: StereoContentKind, codec: StereoCodec? = nil,
                      budget: StereoDecodeBudget = .unlimited) throws -> [StereoPlaybackPlan] {
        switch kind {
        case .frameCompatible: try playbackPlans(codec: codec, budget: budget)
        case .immersive: try immersivePlans(codec: codec, budget: budget)
        }
    }

    /// `codec` nil: AV1 and VP9, never H.264; the higher resolution within `budget` first, on a
    /// tie the budget's preferred codec. A picked codec yields only that codec's best stream.
    public func playbackPlans(codec picked: StereoCodec? = nil,
                              budget: StereoDecodeBudget = .unlimited) throws -> [StereoPlaybackPlan] {
        guard formats.contains(where: { $0.mimeType.hasPrefix("video/") && $0.packing != nil }) else {
            throw StereoProbeError.noStereo
        }
        let videos = candidates(codec: picked, budget: budget, where: Self.acceptsFlat)
        guard !videos.isEmpty else {
            if let picked, (try? playbackPlans())?.isEmpty == false { throw StereoProbeError.codecUnavailable(picked) }
            throw StereoProbeError.noPlayableStereo
        }
        let audio = try bestAudio()
        return firstPerCodec(videos, budget: budget).compactMap { video in
            guard let packing = video.packing, let codec = video.codec else { return nil }
            return StereoPlaybackPlan(video: video, audio: audio, packing: packing, codec: codec, duration: duration)
        }
    }

    /// Same codec order as `playbackPlans`. Mesh plans carry the WebM source of the mesh.
    public func immersivePlans(codec picked: StereoCodec? = nil,
                               budget: StereoDecodeBudget = .unlimited) throws -> [StereoPlaybackPlan] {
        guard formats.contains(where: Self.isImmersive) else { throw StereoProbeError.noStereo }
        let videos = candidates(codec: picked, budget: budget, where: Self.acceptsImmersive)
        guard !videos.isEmpty else {
            if let picked, (try? immersivePlans())?.isEmpty == false { throw StereoProbeError.codecUnavailable(picked) }
            throw StereoProbeError.noPlayableStereo
        }
        let audio = try bestAudio()
        // Any WebM rendition holds the same mesh; the smallest is the cheapest init segment to read.
        let meshSource = formats.filter {
            $0.mimeType.hasPrefix("video/webm") && $0.projectionKind == .mesh && $0.url != nil
                && $0.initialization != nil
        }.min { $0.width * $0.height < $1.width * $1.height }
        return try firstPerCodec(videos, budget: budget).compactMap { video in
            guard let codec = video.codec, let projection = video.projectionKind else { return nil }
            if projection == .mesh, meshSource == nil { throw StereoProbeError.missingProjectionSource }
            return StereoPlaybackPlan(video: video, audio: audio, packing: video.impliedPacking, codec: codec,
                                      duration: duration, projection: projection,
                                      projectionSource: projection == .mesh ? meshSource : nil)
        }
    }

    /// The qualities `budget` allows before its cap, highest first, each with its highest frame
    /// rate: what a cap can pick from.
    public func qualities(for kind: StereoContentKind, codec picked: StereoCodec? = nil,
                          budget: StereoDecodeBudget = .unlimited) -> [(height: Int, fps: Int)] {
        let accepts = kind == .immersive ? Self.acceptsImmersive : Self.acceptsFlat
        var best: [Int: Int] = [:]
        for format in candidates(codec: picked, budget: budget.capped(at: 0), where: accepts) {
            best[format.qualityHeight] = max(best[format.qualityHeight] ?? 0, format.fps)
        }
        return best.sorted { $0.key > $1.key }.map { (height: $0.key, fps: $0.value) }
    }

    private static func acceptsFlat(_ format: StereoStreamFormat) -> Bool {
        guard format.packing != nil, format.projection == "RECTANGULAR" else { return false }
        return (format.packing == .topBottom ? format.height : format.width).isMultiple(of: 4)
    }

    private static func isImmersive(_ format: StereoStreamFormat) -> Bool {
        format.mimeType.hasPrefix("video/")
            && (format.projectionKind == .equirectangular || format.projectionKind == .mesh)
    }

    private static func acceptsImmersive(_ format: StereoStreamFormat) -> Bool {
        guard isImmersive(format) else { return false }
        if let packing = format.impliedPacking {
            return (packing == .topBottom ? format.height : format.width).isMultiple(of: 4)
        }
        return true
    }

    private func candidates(codec picked: StereoCodec?, budget: StereoDecodeBudget,
                            where accepts: (StereoStreamFormat) -> Bool) -> [StereoStreamFormat] {
        let allowedCodecs: [StereoCodec] = picked.map { [$0] } ?? [.av1, .vp9]
        let playable = formats.filter { format in
            guard format.mimeType.hasPrefix("video/"), format.isLoadable,
                  let codec = format.codec, allowedCodecs.contains(codec),
                  format.width > 0, format.height > 0,
                  format.width <= 16384, format.height <= 16384,
                  format.width.isMultiple(of: 2), format.height.isMultiple(of: 2),
                  budget.allows(format) else { return false }
            return accepts(format)
        }
        var capped = playable
        if budget.maxHeight > 0 {
            capped = playable.filter { $0.qualityHeight <= budget.maxHeight }
            if capped.isEmpty, let smallest = playable.map(\.qualityHeight).min() {
                capped = playable.filter { $0.qualityHeight == smallest }
            }
        }
        return capped.sorted { left, right in
            if left.codec != right.codec { return left.codec == .av1 }
            let leftPixels = left.width * left.height, rightPixels = right.width * right.height
            if leftPixels != rightPixels { return leftPixels > rightPixels }
            if left.bitrate != right.bitrate { return left.bitrate > right.bitrate }
            return left.itag < right.itag
        }
    }

    /// Each codec's best stream, the highest resolution first; on a tie the preferred codec.
    private func firstPerCodec(_ videos: [StereoStreamFormat], budget: StereoDecodeBudget) -> [StereoStreamFormat] {
        var seen: [StereoCodec] = []
        let best = videos.filter { video in
            guard let codec = video.codec, !seen.contains(codec) else { return false }
            seen.append(codec)
            return true
        }
        func rank(_ codec: StereoCodec?) -> Int { codec.flatMap { budget.preference.firstIndex(of: $0) } ?? .max }
        return best.sorted { left, right in
            let leftPixels = left.width * left.height, rightPixels = right.width * right.height
            if leftPixels != rightPixels { return leftPixels > rightPixels }
            return rank(left.codec) < rank(right.codec)
        }
    }

    private func bestAudio() throws -> StereoStreamFormat {
        let audio = formats.filter {
            $0.mimeType.hasPrefix("audio/mp4") && $0.mimeType.contains("mp4a.") && $0.isLoadable
        }.sorted { left, right in
            if left.defaultAudio != right.defaultAudio { return left.defaultAudio }
            return left.bitrate > right.bitrate
        }.first
        guard let audio else { throw StereoProbeError.missingAudio }
        return audio
    }
}
