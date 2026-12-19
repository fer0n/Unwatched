import Foundation

public enum StereoPacking: String, Sendable, Equatable {
    case sideBySide = "STEREO_LAYOUT_LEFT_RIGHT"
    case topBottom = "STEREO_LAYOUT_TOP_BOTTOM"
}

/// How the picture maps onto the viewer, from `projectionType` in the response.
public enum StereoProjection: Sendable, Equatable {
    case rectangular
    /// Full sphere, equirectangular (360°).
    case equirectangular
    /// The geometry ships inside the stream (WebM `Projection`). YouTube uses it for VR180
    /// (a half-equirectangular grid) and for 360° as an equi-angular cubemap. The response
    /// doesn't say which, nor whether the picture is stereo.
    case mesh
}

public enum StereoCodec: String, Sendable, Equatable {
    case av1 = "AV1"
    case vp9 = "VP9"
    case h264 = "H.264"
}

public enum StereoProbeError: Error, Sendable, Equatable {
    case responseTooLarge
    case wrongVideo
    case unavailable(String)
    case noStereo
    case noPlayableStereo
    /// The response has playable stereo, but not in the codec that was picked.
    case codecUnavailable(StereoCodec)
    /// A mesh projection needs the WebM (VP9) representation, the only one that carries the mesh.
    case missingProjectionSource
    case missingAudio
    case unsupportedTransport
}

public struct StereoByteRange: Sendable, Equatable, Decodable {
    public let start: Int64
    public let end: Int64

    private enum CodingKeys: String, CodingKey { case start, end }

    public init(start: Int64, end: Int64) {
        self.start = start
        self.end = end
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) throws -> Int64 {
            if let text = try? values.decode(String.self, forKey: key), let result = Int64(text) { return result }
            return try values.decode(Int64.self, forKey: key)
        }
        start = try number(.start)
        end = try number(.end)
        guard start >= 0, end >= start, end < 64 * 1024 * 1024 else {
            throw DecodingError.dataCorruptedError(forKey: .end, in: values, debugDescription: "Invalid media head range")
        }
    }
}

public struct StereoStreamFormat: Sendable, Equatable {
    public let itag: Int
    public let mimeType: String
    public let width: Int
    public let height: Int
    public let fps: Int
    public let bitrate: Int
    public let packing: StereoPacking?
    public let projection: String?
    public let url: URL?
    public let initialization: StereoByteRange?
    public let index: StereoByteRange?
    public let defaultAudio: Bool

    var isLoadable: Bool { url != nil && initialization != nil && index != nil }

    public var projectionKind: StereoProjection? {
        switch projection {
        case "RECTANGULAR", nil: .rectangular
        case "EQUIRECTANGULAR", "EQUIRECTANGULAR_THREED_TOP_BOTTOM": .equirectangular
        case "MESH": .mesh
        default: nil
        }
    }

    /// `stereoLayout` is absent for immersive formats; only the 3D equirectangular type names it.
    public var impliedPacking: StereoPacking? {
        packing ?? (projection == "EQUIRECTANGULAR_THREED_TOP_BOTTOM" ? .topBottom : nil)
    }

    /// The height the quality setting compares, as for 2D: one eye's short side, so that
    /// 3840 × 4320 top-bottom counts as 2160p.
    public var qualityHeight: Int {
        switch impliedPacking {
        case .topBottom: min(width, height / 2)
        case .sideBySide: min(width / 2, height)
        case nil: min(width, height)
        }
    }

    public var codec: StereoCodec? {
        if mimeType.contains("av01.") { return .av1 }
        if mimeType.contains("vp09.") || mimeType.contains("vp9") { return .vp9 }
        if mimeType.contains("avc1.") { return .h264 }
        return nil
    }
}

public struct StereoStreamCatalog: Sendable {
    public let videoID: String
    public let title: String
    public let duration: Double
    public let formats: [StereoStreamFormat]

    public static func parse(_ data: Data, expectedVideoID: String) throws -> Self {
        guard data.count <= 4 * 1024 * 1024 else { throw StereoProbeError.responseTooLarge }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.playabilityStatus.status == "OK" else {
            throw StereoProbeError.unavailable(response.playabilityStatus.status)
        }
        guard response.videoDetails?.videoId == expectedVideoID else { throw StereoProbeError.wrongVideo }
        let raw = (response.streamingData?.formats ?? []) + (response.streamingData?.adaptiveFormats ?? [])
        let formats = raw.compactMap { format -> StereoStreamFormat? in
            guard let itag = format.itag, let mimeType = format.mimeType else { return nil }
            return StereoStreamFormat(
                itag: itag, mimeType: mimeType,
                width: format.width ?? 0, height: format.height ?? 0,
                fps: format.fps ?? 30, bitrate: format.bitrate ?? 0,
                packing: format.stereoLayout.flatMap(StereoPacking.init(rawValue:)),
                projection: format.projectionType,
                url: format.url.flatMap(Self.mediaURL),
                initialization: format.initRange, index: format.indexRange,
                defaultAudio: format.audioTrack?.audioIsDefault ?? false
            )
        }
        let duration = response.videoDetails?.lengthSeconds.flatMap(Double.init) ?? 0
        return Self(videoID: expectedVideoID, title: response.videoDetails?.title ?? "", duration: duration, formats: formats)
    }

    /// URLs come from YouTube's response, never from a user-selected file or server.
    /// Do not let malformed response data introduce local-file or credential-bearing sources.
    private static func mediaURL(_ string: String) -> URL? {
        guard let url = URL(string: string), url.scheme == "https",
              url.user == nil, url.password == nil, let host = url.host?.lowercased(),
              host == "googlevideo.com" || host.hasSuffix(".googlevideo.com") else { return nil }
        return url
    }

    private struct Response: Decodable {
        let playabilityStatus: Playability
        let videoDetails: Details?
        let streamingData: Streaming?
    }
    private struct Playability: Decodable { let status: String }
    private struct Details: Decodable { let videoId: String?; let title: String?; let lengthSeconds: String? }
    private struct Streaming: Decodable { let formats: [Format]?; let adaptiveFormats: [Format]? }
    private struct AudioTrack: Decodable { let audioIsDefault: Bool? }
    private struct Format: Decodable {
        let itag: Int?
        let mimeType: String?
        let width: Int?
        let height: Int?
        let fps: Int?
        let bitrate: Int?
        let stereoLayout: String?
        let projectionType: String?
        let url: String?
        let initRange: StereoByteRange?
        let indexRange: StereoByteRange?
        let audioTrack: AudioTrack?
    }
}
