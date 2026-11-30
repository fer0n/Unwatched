//
//  YearReviewBusiestMonth.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewBusiestMonth: View {
    let months: [WatchTimePoint]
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
                ReviewCaption(text: Text("yearReviewBusiestMonth"))
                Text(YearReviewFormat.monthName(shown))
                    .font(.system(size: Self.nameSize * sharedNameScale, weight: .black))
                    .lineLimit(1)
                    .fixedSize()
                    // minWidth 0: a name rounding wider would feed back into the scale
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .frame(height: 80)
                    .background { widestMonthName }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
                    .transaction { $0.animation = nil }
                    .scaleEffect(landed ? 1 : 0.85)
                    .opacity(highlighted == nil ? 0 : 1)
                Text(YearReviewFormat.hours(months[shown].time))
                    .font(.title3)
                    .monospacedDigit()
                    .frame(height: 28)
                    .transaction { $0.animation = nil }
                    .opacity(landed ? 0.8 : 0)
            }
            monthBars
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

    private var widestMonthName: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { month in
                Text(YearReviewFormat.monthName(month))
                    .font(.system(size: Self.nameSize, weight: .black))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .hidden()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { widestName = $0 }
    }

    private var monthBars: some View {
        let longest = max(months.map(\.time).max() ?? 1, 1)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(months.indices, id: \.self) { monthIndex in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(monthIndex == highlighted ? 1 : 0.35))
                        .frame(height: barHeight(monthIndex, longest: longest))
                    Text(YearReviewFormat.shortMonthName(monthIndex))
                        .font(.caption2)
                        .opacity(0.7)
                }
            }
        }
        .frame(height: 140, alignment: .bottom)
    }

    /// Bars stay level while the highlight cycles, so the winner only shows once it lands.
    private func barHeight(_ monthIndex: Int, longest: TimeInterval) -> CGFloat {
        if landed { return max(2, 120 * months[monthIndex].time / longest) }
        return grown ? 60 : 2
    }

    static func duration(busiest: Int) -> Double {
        (slotTimes(slotPath(busiest)).last ?? growDelay) + landDuration
    }

    private static let growDelay = 0.8
    private static let landDuration = 0.7
    private static let fastDelay = 0.11
    private static let slowestDelay = 0.6
    private static let slowdownSteps = 6

    private static func slotPath(_ busiest: Int) -> [Int] {
        Array(0..<12) + Array(0...busiest)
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
        let path = Self.slotPath(busiest)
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
