/// Presentation-only readiness; does not drive the playback clock or decoder.
struct StereoPresentationGate {
    enum State: Equatable { case inactive, covered, revealed, timedOut }
    enum Effect: Equatable { case none, reveal, timeout }

    struct Readiness: Sendable {
        var initialSamplesReady: Bool
        var isStereo: Bool
        var imageWidth: Double
        var imageHeight: Double
        var surfaceWidth: Double
        var surfaceHeight: Double
        var eyeAspectRatio: Double

        var isReady: Bool {
            guard initialSamplesReady, isStereo,
                  [imageWidth, imageHeight, surfaceWidth, surfaceHeight, eyeAspectRatio]
                    .allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
            // Coordinate conversion may introduce rounding, but not a different eye layout.
            return abs(surfaceWidth / surfaceHeight - eyeAspectRatio) <= eyeAspectRatio * 0.01
        }
    }

    private(set) var state: State = .inactive
    private var generation = 0

    mutating func begin() -> Int {
        generation += 1
        state = .covered
        return generation
    }

    mutating func stop() {
        generation += 1
        state = .inactive
    }

    mutating func update(_ readiness: Readiness, elapsed: Duration, token: Int) -> Effect {
        guard token == generation, state == .covered else { return .none }
        if elapsed >= .seconds(30) {
            state = .timedOut
            return .timeout
        }
        guard readiness.isReady else { return .none }
        state = .revealed
        return .reveal
    }
}
