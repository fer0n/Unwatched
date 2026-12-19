import simd
import Testing
@testable import UnwatchedSpatial

@MainActor
struct PortalShapeAnimationTests {
    private let small = SIMD3<Float>(0.8, 0.45, 0.005)
    private let large = SIMD3<Float>(1.6, 0.9, 0.03)

    @Test func firstShapeIsBuiltAtOnce() {
        let animation = PortalShapeAnimation()
        #expect(animation.retarget(small, animated: true) == small)
        #expect(!animation.isAnimating)
        #expect(animation.advance(by: 0.1) == nil)
    }

    @Test func sameShapeChangesNothing() {
        let animation = PortalShapeAnimation()
        _ = animation.retarget(small, animated: true)
        #expect(animation.retarget(small + 0.0001, animated: true) == nil)
        #expect(!animation.isAnimating)
    }

    @Test func sizeAndCornersMoveTogetherAndArrive() throws {
        let animation = PortalShapeAnimation()
        _ = animation.retarget(small, animated: true)
        #expect(animation.retarget(large, animated: true) == nil)
        let step = try #require(animation.advance(by: 0.1))
        #expect(all(step .> small) && all(step .< large))
        var last = step
        for _ in 0..<100 {
            guard let next = animation.advance(by: 1.0 / 90) else { break }
            #expect(all(next .>= last))
            last = next
        }
        #expect(last == large)
        #expect(!animation.isAnimating)
    }

    @Test func retargetStartsFromWhereItIs() throws {
        let animation = PortalShapeAnimation()
        _ = animation.retarget(small, animated: true)
        _ = animation.retarget(large, animated: true)
        let midway = try #require(animation.advance(by: 0.15))
        _ = animation.retarget(small, animated: true)
        let back = try #require(animation.advance(by: 1.0 / 90))
        #expect(all(back .<= midway) && all(back .> small))
    }

    @Test func withoutAnimationItJumps() {
        let animation = PortalShapeAnimation()
        _ = animation.retarget(small, animated: true)
        #expect(animation.retarget(large, animated: false) == large)
        #expect(!animation.isAnimating)
    }
}
