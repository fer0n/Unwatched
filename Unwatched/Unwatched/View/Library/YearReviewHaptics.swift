//
//  YearReviewHaptics.swift
//  Unwatched
//

import SwiftUI
import CoreHaptics

struct LandingHaptic: ViewModifier {
    let isActive: Bool
    let delay: Double

    @State private var landed = false

    func body(content: Content) -> some View {
        content
            .sensoryFeedback(.impact(weight: .heavy), trigger: landed) { $1 }
            .task(id: isActive) {
                landed = false
                guard isActive else { return }
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                landed = true
            }
    }
}

/// Light ticks while a `countUp` runs, spaced along its ease-out so they slow down as the number does.
/// The last tick is left to the landing haptic.
struct CountUpHaptics: ViewModifier {
    let isActive: Bool
    let skipped: Bool
    let duration: Double
    let delay: Double
    let ticks: Int

    func body(content: Content) -> some View {
        content
            .task(id: ReviewPhase(isActive: isActive, skipped: skipped)) {
                guard isActive, !skipped, ticks > 1 else { return }
                let curve = UnitCurve.easeOut.inverse
                let taps = (1..<ticks).map { index in
                    ReviewHaptics.Tap(
                        time: curve.value(at: Double(index) / Double(ticks)) * duration,
                        intensity: 0.6,
                        sharpness: 0.4
                    )
                }
                await ReviewHaptics.play(taps, after: delay)
            }
    }
}

/// Plays runs of taps as one Core Haptics pattern, so quick ones land on time and none get merged
/// or dropped the way state-driven `sensoryFeedback` triggers do.
@MainActor
enum ReviewHaptics {
    struct Tap: Sendable {
        var time: Double
        var intensity: Double
        var sharpness = 0.5

        static let dayTick = Tap(time: 0, intensity: 0.5, sharpness: 0.5)
    }

    private static let isSupported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    private static var engine: CHHapticEngine?

    /// Plays `taps` (times relative to the start) `delay` from now; stops early when the task is cancelled.
    static func play(_ taps: [Tap], after delay: Double) async {
        guard !taps.isEmpty else { return }
        let events = taps.map { tap in
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(tap.intensity)),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(tap.sharpness))
                ],
                relativeTime: tap.time
            )
        }
        await play(events: events, curves: [], length: (taps.map(\.time).max() ?? 0) + 0.1, after: delay)
    }

    /// A soft swell up to `peak` at `peakTime`, then fading out over `duration`.
    static func swell(duration: Double, peakTime: Double, peak: Double, after delay: Double) async {
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.1)
            ],
            relativeTime: 0,
            duration: duration
        )
        let curve = CHHapticParameterCurve(
            parameterID: .hapticIntensityControl,
            controlPoints: [
                .init(relativeTime: 0, value: 0),
                .init(relativeTime: peakTime, value: Float(peak)),
                .init(relativeTime: duration, value: 0)
            ],
            relativeTime: 0
        )
        await play(events: [event], curves: [curve], length: duration, after: delay)
    }

    private static func play(
        events: [CHHapticEvent],
        curves: [CHHapticParameterCurve],
        length: Double,
        after delay: Double
    ) async {
        guard isSupported else { return }
        let clock = ContinuousClock()
        let requested = clock.now
        guard let engine = await runningEngine(), !Task.isCancelled,
              let pattern = try? CHHapticPattern(events: events, parameterCurves: curves),
              let player = try? engine.makePlayer(with: pattern) else { return }
        // starting the engine takes a moment the first time; keep the requested start
        let late = requested.duration(to: clock.now) / .seconds(1)
        let remaining = delay - late
        guard remaining > -length else { return }
        try? player.start(atTime: remaining > 0 ? engine.currentTime + remaining : CHHapticTimeImmediate)
        try? await Task.sleep(for: .seconds(max(remaining, 0) + length))
        if Task.isCancelled {
            try? player.stop(atTime: CHHapticTimeImmediate)
        }
    }

    private static func runningEngine() async -> CHHapticEngine? {
        if engine == nil {
            guard let created = try? CHHapticEngine() else { return nil }
            created.playsHapticsOnly = true
            created.isAutoShutdownEnabled = true
            engine = created
        }
        guard let engine else { return nil }
        // restarts after a reset, an auto shutdown or the app going to the background
        do {
            try await engine.start()
        } catch {
            return nil
        }
        return engine
    }
}

extension View {
    func landingHaptic(_ isActive: Bool, after delay: Double) -> some View {
        modifier(LandingHaptic(isActive: isActive, delay: delay))
    }

    func countUpHaptics(
        _ isActive: Bool,
        skipped: Bool = false,
        duration: Double = CountUpTiming.duration,
        delay: Double = CountUpTiming.delay,
        ticks: Int = 24
    ) -> some View {
        modifier(CountUpHaptics(isActive: isActive, skipped: skipped, duration: duration, delay: delay, ticks: ticks))
    }
}
