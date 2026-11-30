//
//  YearReviewComponents.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

enum YearReviewFormat {
    static func hours(_ time: TimeInterval) -> String {
        Duration.seconds(time).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    /// Whole hours from 10 h up.
    static func roundedHours(_ time: TimeInterval) -> String {
        guard time >= 10 * 3600 else { return hours(time) }
        return Duration.seconds(time)
            .formatted(.units(allowed: [.hours], width: .abbreviated, fractionalPart: .hide(rounded: .down)))
    }

    static func timestamp(_ time: TimeInterval, hourDigits: Int) -> String {
        Duration.seconds(max(time, 0))
            .formatted(.time(pattern: .hourMinute(padHourToLength: hourDigits, roundSeconds: .down)))
    }

    static func days(_ days: Int) -> String {
        Duration.seconds(Double(days) * 86400).formatted(.units(allowed: [.days], width: .wide))
    }

    static func digits(_ value: Double) -> Int {
        String(Int(max(value, 0))).count
    }

    /// Whole `unit`s padded to `digits`, so a count-up keeps the same width throughout.
    static func padded(
        _ seconds: TimeInterval,
        unit: Duration.UnitsFormatStyle.Unit,
        digits: Int,
        width: Duration.UnitsFormatStyle.UnitWidth = .wide
    ) -> String {
        Duration.seconds(max(seconds, 0)).formatted(unitsStyle(unit, digits: digits, width: width))
    }

    private static func unitsStyle(
        _ unit: Duration.UnitsFormatStyle.Unit,
        digits: Int,
        width: Duration.UnitsFormatStyle.UnitWidth
    ) -> Duration.UnitsFormatStyle {
        Duration.UnitsFormatStyle(
            allowedUnits: [unit], width: width, zeroValueUnits: .show(length: digits), valueLength: digits,
            fractionalPart: .hide(rounded: .down)
        )
    }

    /// Like `padded`, with the unit shortened, smaller and dimmed next to the number.
    static func paddedNumber(
        _ seconds: TimeInterval,
        unit: Duration.UnitsFormatStyle.Unit,
        digits: Int,
        unitFont: Font
    ) -> AttributedString {
        let style = unitsStyle(unit, digits: digits, width: .abbreviated)
        var text = Duration.seconds(max(seconds, 0)).formatted(style.attributed)
        for run in text.runs where run.measurement == .unit {
            text[run.range].font = unitFont
            text[run.range].foregroundColor = .white.opacity(0.6)
        }
        return text
    }

    /// A count-up format for `target` seconds whose text keeps the same digit count while counting.
    static func countingHours(target: TimeInterval) -> (Double) -> String {
        let targetHours = (target / 3600).rounded(.down)
        guard targetHours > 0 else {
            let digits = digits(target / 60)
            return { padded($0, unit: .minutes, digits: digits, width: .abbreviated) }
        }
        let digits = digits(targetHours)
        return { value in
            let hours = (value / 3600).rounded(.down) * 3600
            let hoursText = padded(hours, unit: .hours, digits: digits, width: .abbreviated)
            let minutesText = padded(value - hours, unit: .minutes, digits: 2, width: .abbreviated)
            return "\(hoursText) \(minutesText)"
        }
    }

    static func gmt(_ style: Date.FormatStyle) -> Date.FormatStyle {
        var style = style
        style.timeZone = .gmt
        return style
    }

    private static let monthCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        return calendar
    }()

    static func monthName(_ index: Int) -> String {
        monthCalendar.standaloneMonthSymbols[index]
    }

    static func shortMonthName(_ index: Int) -> String {
        monthCalendar.veryShortStandaloneMonthSymbols[index]
    }
}

struct CountUpText: View, Animatable {
    var value: Double
    let target: Double
    let format: (Double) -> AttributedString
    let sizing: AttributedString

    /// - Parameter skipped: nudges the value past `target` (never shown) so a running count-up restarts quickly.
    init(
        target: Double,
        isOn: Bool,
        skipped: Bool = false,
        widest: AttributedString? = nil,
        attributed format: @escaping (Double) -> AttributedString
    ) {
        let nudge = skipped ? max(abs(target), 1) * 1e-6 : 0
        self.value = isOn ? target + nudge : 0
        self.target = target
        self.format = format
        self.sizing = widest ?? format(target)
    }

    init(target: Double, isOn: Bool, skipped: Bool = false, format: @escaping (Double) -> String) {
        self.init(target: target, isOn: isOn, skipped: skipped) { AttributedString(format($0)) }
    }

    /// Shows `value` as it animates, sized for `final`.
    init(value: Double, final: Double, format: @escaping (Double) -> String) {
        self.value = value
        self.target = final
        self.format = { AttributedString(format($0)) }
        self.sizing = AttributedString(format(final))
    }

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text(sizing)
            .hidden()
            .overlay {
                Text(format(min(value, target)))
            }
            .monospacedDigit()
    }
}

struct ReviewPhase: Hashable {
    let isActive: Bool
    let skipped: Bool
}

extension View {
    /// Animates while the slide is active, fast-forwards to the end state once skipped, resets after it fades out.
    func reviewAnimation(
        isActive: Bool,
        skipped: Bool,
        reset: @escaping () -> Void,
        finish: @escaping () -> Void,
        animate: @escaping () async -> Void
    ) -> some View {
        task(id: ReviewPhase(isActive: isActive, skipped: skipped)) {
            guard isActive else {
                await YearReviewReset.afterFade()
                reset()
                return
            }
            guard !skipped else {
                withAnimation(YearReviewSkip.animation, finish)
                return
            }
            await animate()
        }
    }
}

enum CountUpTiming {
    static let delay = 0.3
    static let duration = 2.2
    static let totalTimeDuration = 2.6

    static func total(duration: Double = duration) -> Double {
        delay + duration
    }
}

enum ReviewSchedule {
    /// ~1 s for a few days, up to 3.5 s for a year.
    static func fillDuration(days count: Int) -> Double {
        min(3.5, 0.3 + 0.45 * log2(Double(max(count, 1)) + 1))
    }

    /// Calls `update` with 1 through `count` on a fixed schedule from the start, skipping ahead when late.
    /// With `tick`, a haptic tap marks each step but the last, played as one pattern on the same schedule.
    @MainActor
    static func run(
        count: Int,
        delay: Double,
        step: Double,
        tick: ReviewHaptics.Tap? = nil,
        update: (Int) -> Void
    ) async {
        guard count > 0, step > 0 else {
            if count > 0 { update(count) }
            return
        }
        let taps = tick.map { tick in
            (0..<(count - 1)).map { index in
                ReviewHaptics.Tap(time: Double(index) * step, intensity: tick.intensity, sharpness: tick.sharpness)
            }
        } ?? []
        async let haptics: Void = ReviewHaptics.play(taps, after: delay)
        let times = (0..<count).map { delay + Double($0) * step }
        await run(at: times) { update($0 + 1) }
        await haptics
    }

    /// Calls `update(i)` at `times[i]` seconds from now; skips ahead when late.
    @MainActor
    static func run(at times: [Double], update: (Int) -> Void) async {
        let clock = ContinuousClock()
        let start = clock.now
        var next = 0
        while next < times.count {
            try? await clock.sleep(until: start + .seconds(times[next]), tolerance: tolerance)
            guard !Task.isCancelled else { return }
            let elapsed = start.duration(to: clock.now) / .seconds(1)
            while next + 1 < times.count, times[next + 1] <= elapsed { next += 1 }
            update(next)
            next += 1
        }
    }

    /// Half a frame at 120 Hz.
    private static let tolerance: Duration = .milliseconds(4)
}

enum YearReviewSkip {
    static let animation = Animation.easeOut(duration: 0.4)
}

enum YearReviewReset {
    static let fadeDuration = 0.3

    static func afterFade() async {
        try? await Task.sleep(for: .seconds(fadeDuration))
    }
}

extension View {
    func countUp(
        _ isActive: Bool,
        skipped: Bool = false,
        duration: Double = CountUpTiming.duration,
        delay: Double = CountUpTiming.delay
    ) -> some View {
        let animation: Animation = if !isActive {
            .linear(duration: 0).delay(YearReviewReset.fadeDuration)
        } else if skipped {
            YearReviewSkip.animation
        } else {
            .easeOut(duration: duration).delay(delay)
        }
        return self.animation(animation, value: [isActive, skipped])
    }
}

/// A soft warm highlight sweeping across the content, with a short glow, each time `isOn` turns true.
private struct ReviewShine: ViewModifier {
    let isOn: Bool
    let haptic: Bool

    @State private var sweep = -0.6
    @State private var glow = 0.0
    @State private var isShining = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isShining {
                    shine(masking: content)
                }
            }
            .shadow(color: .white.opacity(0.7 * glow), radius: isShining ? 18 * glow : 0)
            .task(id: isOn) {
                var reset = Transaction()
                reset.disablesAnimations = true
                withTransaction(reset) {
                    sweep = -0.6
                    glow = 0
                    isShining = false
                }
                guard isOn else { return }
                isShining = true
                // swells with the glow and fades with it
                async let swell: Void = haptic
                    ? ReviewHaptics.swell(duration: 1.1, peakTime: 0.3, peak: 0.55, after: 0.15)
                    : ()
                try? await Task.sleep(for: .seconds(0.15))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 1)) { sweep = 1.6 }
                withAnimation(.easeOut(duration: 0.3)) { glow = 1 }
                try? await Task.sleep(for: .seconds(0.3))
                guard !Task.isCancelled else { return }
                withAnimation(.easeIn(duration: 0.9)) { glow = 0 }
                try? await Task.sleep(for: .seconds(0.9))
                guard !Task.isCancelled else { return }
                isShining = false
                await swell
            }
    }

    private func shine(masking content: Content) -> some View {
        GeometryReader { geometry in
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: Color(red: 1, green: 0.92, blue: 0.75).opacity(0.7), location: 0.4),
                    .init(color: Color(red: 1, green: 0.97, blue: 0.9), location: 0.5),
                    .init(color: Color(red: 1, green: 0.92, blue: 0.75).opacity(0.7), location: 0.6),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: geometry.size.width * 0.45, height: geometry.size.height * 2)
            .rotationEffect(.degrees(20))
            .position(x: geometry.size.width * sweep, y: geometry.size.height / 2)
        }
        .mask(content)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// - Parameter haptic: plays a soft swell with the glow
    func reviewShine(_ isOn: Bool, haptic: Bool = false) -> some View {
        modifier(ReviewShine(isOn: isOn, haptic: haptic))
    }

    func reviewNumber(size: CGFloat) -> some View {
        font(.system(size: size, weight: .black))
            .minimumScaleFactor(0.5)
            .lineLimit(1)
    }
}

struct ReviewCaption: View {
    let text: Text

    var body: some View {
        text
            .font(.title3.weight(.semibold))
            .textCase(.uppercase)
            .opacity(0.75)
            .multilineTextAlignment(.center)
    }
}

struct DurationBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(.white.opacity(0.2))
            .frame(height: 8)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(.white)
                        .frame(width: max(8, geometry.size.width * fraction))
                }
            }
    }
}

struct YearReviewChannelImage: View {
    @Environment(\.displayScale) private var displayScale

    let channelId: String
    let images: [String: StatsChannelImage]
    let size: CGFloat

    var body: some View {
        let image = images[channelId]
        CachedImageView(imageUrl: image?.thumbnailUrl, maxPixelSize: ceil(180 * displayScale)) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fill)
        } placeholder: {
            Image(systemName: "person.crop.circle.fill")
                .resizable()
                .opacity(0.6)
        }
        .frame(width: size, height: size)
        .channelImageClip(isPodcast: images.isPodcast(channelId))
    }
}
