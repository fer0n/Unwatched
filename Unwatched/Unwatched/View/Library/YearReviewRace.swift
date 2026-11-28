//
//  YearReviewRace.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewRace<Leading: View>: View {
    let caption: Text
    let entries: [RaceEntry]
    let steps: [RaceStep]
    let isActive: Bool
    var skipped = false
    @ViewBuilder let leading: (RaceEntry, CGFloat) -> Leading

    @State private var step = -1
    @State private var finished = false

    var body: some View {
        let ranked = entries.sorted {
            (value($0), $0.total, $1.id) > (value($1), $1.total, $0.id)
        }
        let longest = max(ranked.first.map(value) ?? 0, 1)
        let hourDigits = YearReviewFormat.digits((entries.map(\.total).max() ?? 0) / 3600)

        let current = steps.indices.contains(step) ? steps[step] : nil

        VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 4) {
                ReviewCaption(text: caption)
                Text(current.map { YearReviewFormat.monthName($0.month) } ?? " ")
                    .font(.headline)
                    .opacity(finished ? 0 : 0.75)
                    .contentTransition(.numericText())
                YearProgressStrip(monthsElapsed: current?.monthsElapsed ?? 0)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)

            ForEach(Array(ranked.enumerated()), id: \.element.id) { rank, entry in
                row(
                    entry,
                    rank: rank,
                    fraction: value(entry) / longest,
                    hourDigits: hourDigits,
                    isWinner: finished && rank == 0
                )
            }
        }
        .sensoryFeedback(.selection, trigger: ranked.map(\.id)) { _, _ in isActive && !finished && !skipped }
        .sensoryFeedback(.impact(weight: .heavy), trigger: finished) { $1 && !skipped }
        .reviewAnimation(isActive: isActive, skipped: skipped) {
            step = -1
            finished = false
        } finish: {
            step = (entries.first?.cumulative.count ?? 0) - 1
            finished = true
        } animate: {
            await run()
        }
    }

    private func value(_ entry: RaceEntry) -> TimeInterval {
        step >= 0 && step < entry.cumulative.count ? entry.cumulative[step] : 0
    }

    private func row(
        _ entry: RaceEntry, rank: Int, fraction: Double, hourDigits: Int, isWinner: Bool
    ) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: "\(rank + 1)")
                .font(isWinner ? .largeTitle.bold() : .title2.bold())
                .monospacedDigit()
                .frame(width: 30)
                .contentTransition(.numericText())
            leading(entry, isWinner ? 84 : 44)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.name)
                    .font(isWinner ? .title2.bold() : .headline)
                    .lineLimit(1)
                DurationBar(fraction: fraction)
                Text(YearReviewFormat.timestamp(value(entry), hourDigits: hourDigits))
                    .font(.subheadline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .opacity(0.75)
            }
        }
        .padding(.vertical, isWinner ? 8 : 0)
    }

    private func run() async {
        let count = entries.first?.cumulative.count ?? 0
        guard count > 0 else { return }
        let duration = RaceTiming.stepDuration(count)
        await ReviewSchedule.run(count: count, delay: RaceTiming.startDelay, step: duration) { reached in
            withAnimation(.linear(duration: duration)) { step = reached - 1 }
        }
        try? await Task.sleep(for: .seconds(duration + RaceTiming.settleDelay))
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.8, bounce: 0.3)) { finished = true }
    }
}

private struct YearProgressStrip: View {
    var monthsElapsed: Double

    // tiles fill one after another instead of animating independently
    var animatableData: Double {
        get { monthsElapsed }
        set { monthsElapsed = newValue }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<12, id: \.self) { month in
                let fill = min(max(monthsElapsed - Double(month), 0), 1)
                VStack(spacing: 4) {
                    Rectangle()
                        .fill(.white.opacity(0.2))
                        .overlay {
                            Rectangle()
                                .fill(.white)
                                .scaleEffect(x: fill, anchor: .leading)
                        }
                        .frame(width: 14, height: 10)
                        .clipShape(.rect(cornerRadius: 3))
                    Text(verbatim: YearReviewFormat.shortMonthName(month))
                        .font(.caption2.weight(.semibold))
                        .opacity(fill > 0 ? 0.75 : 0.35)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension [RaceEntry] {
    /// Who leads at the last step, ranked like the race's rows.
    var winner: RaceEntry? {
        self.min { ($0.total, $1.id) > ($1.total, $0.id) }
    }
}

enum RaceTiming {
    static let startDelay = 0.5
    static let settleDelay = 0.9

    static func settled(stepCount: Int) -> Double {
        startDelay + Double(stepCount) * stepDuration(stepCount) + settleDelay
    }

    static func duration(stepCount: Int) -> Double {
        settled(stepCount: stepCount) + 0.8
    }

    static func stepDuration(_ count: Int) -> Double {
        min(0.8, 15.0 / Double(max(count, 1)))
    }
}
