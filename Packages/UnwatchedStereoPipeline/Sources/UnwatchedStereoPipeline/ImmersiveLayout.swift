import Foundation
import simd
import UnwatchedStereoCore

/// How a stream is to be presented, once the stream's own metadata has been read.
public struct ImmersiveLayout: Sendable, Equatable {
    /// nil: a flat, frame-compatible picture.
    public let mesh: ProjectionMesh?
    public let packing: StereoPacking?

    /// Only the front half of the sphere (VR180).
    public var isHemisphere: Bool { mesh?.isFrontHemisphere ?? false }

    public var summary: String {
        let shape: String
        if let mesh {
            shape = (mesh.isFrontHemisphere ? "180° mesh" : "360° mesh") + " (\(mesh.positions.count) vertices)"
        } else {
            shape = "rectangular"
        }
        return shape + " · " + (packing?.rawValue ?? "mono")
    }

    /// `.mesh` plans read the WebM init segment of `projectionSource`: YouTube's response names
    /// neither the shape nor the stereo mode of mesh formats.
    public static func resolve(_ plan: StereoPlaybackPlan, headers: [String: String]) async throws -> ImmersiveLayout {
        switch plan.projection {
        case .rectangular: return ImmersiveLayout(mesh: nil, packing: plan.packing)
        case .equirectangular: return ImmersiveLayout(mesh: .equirectangular(), packing: plan.packing)
        case .mesh:
            guard let source = plan.projectionSource, let url = source.url, let range = source.initialization else {
                throw StereoProbeError.missingProjectionSource
            }
            let data = try await HTTPByteRangeLoader(url: url, headers: headers).load(range.start...range.end)
            return try layout(webMInit: data)
        }
    }

    static func layout(webMInit data: Data) throws -> ImmersiveLayout {
        let info = try WebMTrackInfo.parse(initSegment: data)
        let packing: StereoPacking? = switch info.stereoMode {
        case 0: nil
        case 1: .sideBySide
        case 3: .topBottom
        default: throw LeanStereoError.unexpectedTrack("StereoMode \(info.stereoMode)")
        }
        switch info.projectionType {
        case 1: return ImmersiveLayout(mesh: .equirectangular(), packing: packing)
        case 3:
            guard let payload = info.projectionPrivate else { throw LeanStereoError.unexpectedTrack("mesh without data") }
            return ImmersiveLayout(mesh: try ProjectionMesh.parse(mshp: payload), packing: packing)
        default: throw LeanStereoError.unexpectedTrack("ProjectionType \(info.projectionType)")
        }
    }
}
