import Foundation
import UnwatchedStereoCore
#if os(visionOS)
import UnwatchedStereoPipeline
#endif

/// What a video offers beyond 2D, read from its raw VISIONOS player response.
public enum SpatialAvailability: Sendable, Equatable {
    /// Only a flat picture, or nothing this app plays.
    case none
    /// Frame-packed 3D on a flat surface.
    case stereo
    /// VR180 or 360°, mono or 3D: a projection around the viewer, seen through a portal in the
    /// window or all around in an immersive space.
    case immersive

    public init(response data: Data, videoID: String) throws {
        let catalog = try StereoStreamCatalog.parse(data, expectedVideoID: videoID)
        if Self.offers(.frameCompatible, catalog) {
            self = .stereo
        } else if Self.offers(.immersive, catalog) {
            self = .immersive
        } else {
            self = .none
        }
    }

    /// How a session plays it; nil for `.none`.
    public var contentKind: StereoContentKind? {
        switch self {
        case .none: nil
        case .stereo: .frameCompatible
        case .immersive: .immersive
        }
    }

    /// Only streams this device decodes in real time count: a 3D video it can't play stays 2D,
    /// rather than offering 3D that falls back at once.
    private static var budget: StereoDecodeBudget {
        #if os(visionOS)
        .leanPipeline
        #else
        .unlimited
        #endif
    }

    private static func offers(_ kind: StereoContentKind, _ catalog: StereoStreamCatalog) -> Bool {
        do {
            return try !catalog.plans(for: kind, budget: budget).isEmpty
        } catch {
            return false
        }
    }
}
