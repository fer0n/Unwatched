import CoreGraphics

/// Renderer-local geometry, sampled by the presentation readiness task.
/// Deliberately not observable: RealityView layout must not invalidate SwiftUI state.
@MainActor
final class StereoSurfaceMetrics {
    var size: CGSize = .zero
}
