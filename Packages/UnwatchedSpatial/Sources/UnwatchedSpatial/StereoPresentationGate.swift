/// The timeout only counts while the scene is active, so a change of either starts the watch anew.
struct ReadinessWatch: Hashable {
    var token: Int?
    var isActive: Bool
}

/// Presentation-only readiness; does not drive the playback clock or decoder.
struct StereoPresentationGate {
    enum State: Equatable { case inactive, covered, revealed, timedOut }
    enum Effect: Equatable { case none, reveal, timeout }

    struct Readiness: Sendable {
        var initialSamplesReady: Bool
        /// Shown as the stream needs it: in stereo when it is frame-packed.
        var isStereo: Bool
        var imageWidth: Double
        var imageHeight: Double
        var surfaceWidth: Double = 0
        var surfaceHeight: Double = 0
        /// The flat surface must have the eye's shape; nil for a projection mesh, which has none.
        var eyeAspectRatio: Double?

        var isReady: Bool {
            guard initialSamplesReady, isStereo,
                  [imageWidth, imageHeight].allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
            guard let eyeAspectRatio else { return true }
            guard [surfaceWidth, surfaceHeight, eyeAspectRatio].allSatisfy({ $0.isFinite && $0 > 0 }) else {
                return false
            }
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
