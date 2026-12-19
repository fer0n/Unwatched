import CoreGraphics
import Testing
@testable import UnwatchedSpatial

@MainActor
struct StereoSurfaceMetricsTests {
    @Test func newSurfaceHasNoMeasuredLayout() {
        let metrics = StereoSurfaceMetrics()
        #expect(metrics.size == .zero)
    }

    @Test func retainedReferenceSeesTheLatestLayout() {
        let metrics = StereoSurfaceMetrics()
        let retained = metrics
        metrics.size = CGSize(width: 1600, height: 900)
        #expect(retained.size == CGSize(width: 1600, height: 900))
        metrics.size = CGSize(width: 800, height: 450)
        #expect(retained.size == CGSize(width: 800, height: 450))
    }

    @Test func missingLayoutReplacesPreviouslyValidGeometryAndKeepsVideoCovered() {
        let metrics = StereoSurfaceMetrics()
        metrics.size = CGSize(width: 1600, height: 900)
        metrics.size = .zero
        var gate = StereoPresentationGate()
        let token = gate.begin()
        let readiness = StereoPresentationGate.Readiness(
            initialSamplesReady: true, isStereo: true, imageWidth: 3840, imageHeight: 2160,
            surfaceWidth: metrics.size.width, surfaceHeight: metrics.size.height, eyeAspectRatio: 16.0 / 9.0
        )
        #expect(gate.update(readiness, elapsed: .zero, token: token) == .none)
        #expect(gate.state == .covered)
    }

    @Test func replacementSurfaceDoesNotReuseOrReceiveOldLayout() {
        let oldMetrics = StereoSurfaceMetrics()
        oldMetrics.size = CGSize(width: 1600, height: 900)
        let newMetrics = StereoSurfaceMetrics()
        #expect(newMetrics.size == .zero)
        newMetrics.size = CGSize(width: 800, height: 450)
        oldMetrics.size = .zero
        #expect(newMetrics.size == CGSize(width: 800, height: 450))
    }
}
