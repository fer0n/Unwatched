//
//  YearReviewBusiestPeriod.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewBusiestPeriod: View {
    let periods: [ReviewPeriod]
    let unit: ReviewPeriodUnit
    let busiest: Int
    let isActive: Bool
    var skipped = false

    @State private var grown = false
    @State private var highlighted: Int?
    @State private var landed = false
    @State private var widestName: CGFloat = 0
    @State private var availableWidth: CGFloat = 0

    private static let nameSize: CGFloat = 64

    var body: some View {
        let shown = highlighted ?? busiest
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                ReviewCaption(text: Text(unit.caption))
                Text(periods[shown].name(unit))
                    .font(.system(size: Self.nameSize * sharedNameScale, weight: .black))
                    .lineLimit(1)
                    .fixedSize()
                    // minWidth 0: a name rounding wider would feed back into the scale
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: 80)
                    .background { widestNameProbe }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
                    .transaction { $0.animation = nil }
                    .scaleEffect(landed ? 1 : 0.85)
                    .opacity(highlighted == nil ? 0 : 1)
                Text(YearReviewFormat.hours(periods[shown].time))
                    .font(.title3)
                    .monospacedDigit()
                    .frame(height: 28)
                    .transaction { $0.animation = nil }
                    .opacity(landed ? 0.8 : 0)
            }
            bars
        }
        .sensoryFeedback(.selection, trigger: highlighted) { $1 != nil && !skipped }
        .sensoryFeedback(.impact(weight: .heavy), trigger: landed) { $1 && !skipped }
        .reviewAnimation(isActive: isActive, skipped: skipped) {
            grown = false
            highlighted = nil
            landed = false
        } finish: {
            grown = true
            highlighted = busiest
            landed = true
        } animate: {
            await run()
        }
    }

    private var sharedNameScale: CGFloat {
        widestName > 0 && availableWidth > 0 ? min(1, availableWidth / widestName) : 1
    }

    private var widestNameProbe: some View {
        ZStack {
            ForEach(periods.indices, id: \.self) { index in
                Text(periods[index].name(unit))
                    .font(.system(size: Self.nameSize, weight: .black))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .hidden()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widestName = $0 }
    }

    private var bars: some View {
        let longest = max(periods.map(\.time).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(periods.indices, id: \.self) { index in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(index == highlighted ? 1 : 0.35))
                        .frame(height: barHeight(index, longest: longest))
                        .frame(maxWidth: 28)
                    Text(periods[index].shortName(unit))
                        .font(.caption2)
                        .opacity(0.7)
                }
            }
        }
        .frame(height: 140, alignment: .bottom)
    }

    /// Bars stay level while the highlight cycles, so the winner only shows once it lands.
    private func barHeight(_ index: Int, longest: TimeInterval) -> CGFloat {
        if landed { return max(2, 120 * periods[index].time / longest) }
        return grown ? 60 : 2
    }

    static func duration(busiest: Int, count: Int) -> Double {
        (slotTimes(slotPath(busiest, count: count)).last ?? growDelay) + landDuration
    }

    private static let growDelay = 0.8
    private static let landDuration = 0.7
    private static let fastDelay = 0.11
    private static let slowestDelay = 0.6
    private static let slowdownSteps = 6

    /// One pass over every bar, then on to the winner.
    private static func slotPath(_ busiest: Int, count: Int) -> [Int] {
        Array(0..<count) + Array(0...busiest)
    }

    /// When each slot lights up, from the start; the last entry is when the winner lands.
    private static func slotTimes(_ path: [Int]) -> [Double] {
        var time = growDelay
        var times = [time]
        for step in path.indices {
            time += slotDelay(remaining: path.count - step)
            times.append(time)
        }
        return times
    }

    /// Full speed, then an ease-in slowdown over the last few slots.
    private static func slotDelay(remaining: Int) -> Double {
        guard remaining <= slowdownSteps else { return fastDelay }
        let progress = Double(slowdownSteps + 1 - remaining) / Double(slowdownSteps)
        return fastDelay + (slowestDelay - fastDelay) * progress * progress
    }

    private func run() async {
        withAnimation(.easeOut(duration: 1.0)) { grown = true }
        let path = Self.slotPath(busiest, count: periods.count)
        await ReviewSchedule.run(at: Self.slotTimes(path)) { step in
            if step == path.count {
                highlighted = busiest
                withAnimation(.spring(duration: Self.landDuration, bounce: 0.4)) { landed = true }
            } else {
                withAnimation(.easeOut(duration: 0.12)) { highlighted = path[step] }
            }
        }
    }
}

extension ReviewPeriodUnit {
    var caption: LocalizedStringKey {
        switch self {
        case .month: "yearReviewBusiestMonth"
        case .week: "yearReviewBusiestWeek"
        }
    }
}

extension ReviewPeriod {
    /// A month name, or a week like "Nov 3 – 9".
    func name(_ unit: ReviewPeriodUnit) -> String {
        switch unit {
        case .month:
            return YearReviewFormat.monthName(month)
        case .week:
            var style = Date.IntervalFormatStyle.interval.month(.abbreviated).day()
            style.timeZone = .gmt
            return (start..<lastDay).formatted(style)
        }
    }

    func shortName(_ unit: ReviewPeriodUnit) -> String {
        switch unit {
        case .month: YearReviewFormat.shortMonthName(month)
        case .week: start.formatted(YearReviewFormat.gmt(.dateTime.day()))
        }
    }

    private var month: Int {
        YearReviewVM.calendar.component(.month, from: start) - 1
    }
}
