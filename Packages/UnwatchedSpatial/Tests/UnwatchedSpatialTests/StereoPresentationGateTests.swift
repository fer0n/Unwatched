import Testing
@testable import UnwatchedSpatial

struct StereoPresentationGateTests {
    private var ready: StereoPresentationGate.Readiness {
        .init(initialSamplesReady: true, isStereo: true,
              imageWidth: 3840, imageHeight: 2160,
              surfaceWidth: 1600, surfaceHeight: 900, eyeAspectRatio: 16.0 / 9.0)
    }

    enum MissingReadiness: Sendable {
        case samples, stereo, imageWidth, imageHeight, layoutWidth, layoutHeight, aspectRatio
    }

    @Test(arguments: [MissingReadiness.samples, .stereo, .imageWidth, .imageHeight,
                      .layoutWidth, .layoutHeight, .aspectRatio])
    func remainsCoveredWhileAnyReadinessConditionIsMissing(_ missing: MissingReadiness) {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        var snapshot = ready
        switch missing {
        case .samples: snapshot.initialSamplesReady = false
        case .stereo: snapshot.isStereo = false
        case .imageWidth: snapshot.imageWidth = 0
        case .imageHeight: snapshot.imageHeight = 0
        case .layoutWidth: snapshot.surfaceWidth = 0
        case .layoutHeight: snapshot.surfaceHeight = 0
        case .aspectRatio: snapshot.surfaceWidth = 2000
        }
        #expect(gate.update(snapshot, elapsed: .seconds(1), token: token) == .none)
        #expect(gate.state == .covered)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity, -1, 0])
    func invalidImageAndLayoutDimensionsCannotRevealVideo(_ dimension: Double) {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        var snapshot = ready
        snapshot.imageWidth = dimension
        #expect(gate.update(snapshot, elapsed: .zero, token: token) == .none)
        snapshot = ready
        snapshot.surfaceHeight = dimension
        #expect(gate.update(snapshot, elapsed: .zero, token: token) == .none)
        snapshot = ready
        snapshot.eyeAspectRatio = dimension
        #expect(gate.update(snapshot, elapsed: .zero, token: token) == .none)
        #expect(gate.state == .covered)
    }

    /// A projection mesh has no flat shape to match; the picture still has to be there, and in stereo.
    @Test func meshNeedsNoSurfaceShape() {
        var mesh = StereoPresentationGate.Readiness(initialSamplesReady: true, isStereo: false,
                                                    imageWidth: 7680, imageHeight: 4096)
        var gate = StereoPresentationGate()
        let token = gate.begin()
        #expect(gate.update(mesh, elapsed: .zero, token: token) == .none)
        mesh.imageWidth = 0
        mesh.isStereo = true
        #expect(gate.update(mesh, elapsed: .zero, token: token) == .none)
        mesh.imageWidth = 7680
        #expect(gate.update(mesh, elapsed: .zero, token: token) == .reveal)
    }

    @Test func readyVideoRevealsImmediatelyAndOnlyOnce() {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        #expect(gate.update(ready, elapsed: .zero, token: token) == .reveal)
        #expect(gate.state == .revealed)
        #expect(gate.update(ready, elapsed: .seconds(1), token: token) == .none)
    }

    @Test func lateStereoConfirmationReleasesTheCover() {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        var mono = ready
        mono.isStereo = false
        #expect(gate.update(mono, elapsed: .seconds(2), token: token) == .none)
        #expect(gate.update(ready, elapsed: .seconds(3), token: token) == .reveal)
    }

    @Test func missingReadinessTimesOutAtThirtySecondsAndOnlyOnce() {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        var pending = ready
        pending.initialSamplesReady = false
        #expect(gate.update(pending, elapsed: .milliseconds(29999), token: token) == .none)
        #expect(gate.state == .covered)
        #expect(gate.update(pending, elapsed: .seconds(30), token: token) == .timeout)
        #expect(gate.state == .timedOut)
        #expect(gate.update(ready, elapsed: .seconds(31), token: token) == .none)
        #expect(gate.state == .timedOut)
    }

    @Test func readinessArrivingAtTheDeadlineCannotBypassTimeout() {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        #expect(gate.update(ready, elapsed: .seconds(30), token: token) == .timeout)
    }

    @Test func alreadyRevealedPlaybackNeverTimesOut() {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        #expect(gate.update(ready, elapsed: .zero, token: token) == .reveal)
        #expect(gate.update(ready, elapsed: .seconds(60), token: token) == .none)
        #expect(gate.state == .revealed)
    }

    @Test func rendererReplacementIsCoveredAndRejectsOldReadiness() {
        var gate = StereoPresentationGate()
        let oldToken = gate.begin()
        #expect(gate.update(ready, elapsed: .zero, token: oldToken) == .reveal)
        let newToken = gate.begin()
        #expect(newToken != oldToken)
        #expect(gate.state == .covered)
        #expect(gate.update(ready, elapsed: .seconds(1), token: oldToken) == .none)
        #expect(gate.state == .covered)
        #expect(gate.update(ready, elapsed: .seconds(1), token: newToken) == .reveal)
    }

    @Test func oldTimeoutCannotStopANewRenderer() {
        var gate = StereoPresentationGate()
        let oldToken = gate.begin()
        let newToken = gate.begin()
        #expect(gate.update(ready, elapsed: .seconds(60), token: oldToken) == .none)
        #expect(gate.state == .covered)
        #expect(gate.update(ready, elapsed: .zero, token: newToken) == .reveal)
    }

    @Test func stopOrDisappearanceInvalidatesPendingSignals() {
        var gate = StereoPresentationGate()
        let token = gate.begin()
        gate.stop()
        #expect(gate.state == .inactive)
        #expect(gate.update(ready, elapsed: .zero, token: token) == .none)
        #expect(gate.update(ready, elapsed: .seconds(60), token: token) == .none)
        #expect(gate.state == .inactive)
    }

    @Test func retryAfterTimeoutGetsANewCoveredSession() {
        var gate = StereoPresentationGate()
        let oldToken = gate.begin()
        #expect(gate.update(ready, elapsed: .seconds(30), token: oldToken) == .timeout)
        let newToken = gate.begin()
        #expect(gate.state == .covered)
        #expect(gate.update(ready, elapsed: .zero, token: newToken) == .reveal)
    }

    @Test func boundSurfaceIsCoveredBeforeAnyReadinessSignal() {
        var gate = StereoPresentationGate()
        _ = gate.begin()
        #expect(gate.state == .covered)
    }
}
