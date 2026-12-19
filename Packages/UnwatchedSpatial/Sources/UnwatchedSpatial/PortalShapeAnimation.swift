import simd
import SwiftUI

/// Width, height and corner radius of the portal, in metres, on their way to what the layout last
/// asked for. The plane is rebuilt at each step rather than scaled, so its corners stay round while
/// they change; corners and size move together, from the moment either changes.
@MainActor
final class PortalShapeAnimation {
    /// What the layout last asked for.
    private(set) var target: SIMD3<Float>?
    /// What the plane shows now.
    private(set) var shown: SIMD3<Float>?
    private var from: SIMD3<Float>?
    private var elapsed: TimeInterval = 0

    /// SwiftUI's default animation, as the layout around the surface has.
    static let spring = Spring.smooth
    private static let settlingDuration = spring.settlingDuration(target: 1.0, epsilon: 0.001)

    /// Differences below this, in metres, are none.
    private static let tolerance: Float = 0.0005

    var isAnimating: Bool { from != nil }

    /// A new shape from the layout. Returns the shape to build now, if the plane should change at
    /// once: the first shape, or any when not animated. Otherwise `advance` gets there.
    func retarget(_ newTarget: SIMD3<Float>, animated: Bool) -> SIMD3<Float>? {
        if let target, !any(abs(target - newTarget) .> Self.tolerance) { return nil }
        target = newTarget
        guard animated, let shown else {
            from = nil
            shown = newTarget
            return newTarget
        }
        // from wherever it is now, also when a step is still on its way
        from = shown
        elapsed = 0
        return nil
    }

    /// One frame on. Returns the shape to build, or nil when nothing moves.
    func advance(by deltaTime: TimeInterval) -> SIMD3<Float>? {
        guard let from, let target else { return nil }
        elapsed += deltaTime
        guard elapsed < Self.settlingDuration else {
            self.from = nil
            shown = target
            return target
        }
        let progress = Float(Self.spring.value(target: 1.0, time: elapsed))
        let shape = from + (target - from) * progress
        shown = shape
        return shape
    }
}
