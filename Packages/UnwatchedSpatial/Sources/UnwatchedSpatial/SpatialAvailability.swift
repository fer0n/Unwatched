import Foundation
import UnwatchedStereoCore

/// What a video offers beyond 2D, read from its raw VISIONOS player response.
public enum SpatialAvailability: Sendable, Equatable {
    /// Only a flat picture, or nothing this app plays in 3D yet.
    case none
    /// Frame-packed 3D on a flat surface.
    case stereo

    /// VR180 and 360° videos count as `.none` until the app shows them in a portal.
    public init(response data: Data, videoID: String) throws {
        let catalog = try StereoStreamCatalog.parse(data, expectedVideoID: videoID)
        do {
            self = try catalog.playbackPlans().isEmpty ? .none : .stereo
        } catch StereoProbeError.noStereo, StereoProbeError.noPlayableStereo, StereoProbeError.missingAudio {
            self = .none
        }
    }
}
