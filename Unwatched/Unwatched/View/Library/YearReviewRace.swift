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
    let months: ClosedRange<Int>
    let isActive: Bool
    var skipped = false
    var onFinished: (Bool) -> Void = { _ in }
    @ViewBuilder let leading: (RaceEntry) -> Leading

    @State private var step = -1
    @State private var finished = false
    @GestureState private var scrubbing = false
    @State private var scrubbed = false
    @State private var stripWidth: CGFloat = 0

    var body: some View {
        let ranked = Array(entries.ranked(at: step).prefix(RaceRows.shown))
        let longest = max(ranked.first?.value(at: step) ?? 0, 1)
        let hourDigits = YearReviewFormat.digits((entries.map(\.total).max() ?? 0) / 3600)

        let current = steps.indices.contains(step) ? steps[step] : nil

        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 4) {
                Group {
                    ReviewCaption(text: caption)
                    Text(current.map(stepLabel) ?? " ")
                        .font(.headline)
                        .opacity(finished ? 0 : 0.75)
                        .contentTransition(.numericText())
                }
                .allowsHitTesting(false)
                YearProgressStrip(months: months, monthsElapsed: current?.monthsElapsed ?? Double(months.lowerBound))
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stripWidth = $0 }
                    .contentShape(.rect.inset(by: -16))
                    .gesture(scrub)
                    .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)

            ForEach(Array(ranked.enumerated()), id: \.element.id) { rank, entry in
                VStack(spacing: 0) {
                    gap
                    row(
                        entry,
                        rank: rank,
                        fraction: entry.value(at: step) / longest,
                        hourDigits: hourDigits
                    )
                    .reviewShine(finished && rank == 0, haptic: false)
                    .opacity(rank < RaceRows.ranked ? 1 : 0.35)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .sensoryFeedback(.selection, trigger: ranked.prefix(RaceRows.ranked).map(\.id)) { _, _ in
            isActive && !finished && !skipped && !scrubbing
        }
        .sensoryFeedback(.selection, trigger: current?.month) { _, _ in scrubbing }
        .sensoryFeedback(.impact(weight: .heavy), trigger: finished) { $1 && (!skipped || scrubbed) }
        .onChange(of: finished) { _, landed in onFinished(landed) }
        .reviewAnimation(isActive: isActive, skipped: skipped) {
            step = -1
            finished = false
            scrubbed = false
        } finish: {
            step = steps.count - 1
            finished = true
        } animate: {
            await run()
        }
    }

    /// Dragging along the months takes over from the playback; letting go at the end lands the winner.
    private var scrub: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($scrubbing) { _, state, _ in state = true }
            .onChanged { value in
                guard !steps.isEmpty else { return }
                scrubbed = true
                let monthsElapsed = Double(months.lowerBound)
                    + Double(months.count) * value.location.x / max(stripWidth, 1)
                let target = steps.lastIndex { $0.monthsElapsed <= monthsElapsed } ?? -1
                guard target != step else { return }
                withAnimation(.snappy(duration: 0.25)) {
                    step = target
                    finished = false
                }
            }
            .onEnded { _ in
                guard !steps.isEmpty, step == steps.count - 1, !finished else { return }
                land()
            }
    }

    private func stepLabel(_ step: RaceStep) -> String {
        step.isDaily
            ? step.date.formatted(YearReviewFormat.gmt(.dateTime.month(.wide).day()))
            : YearReviewFormat.monthName(step.month)
    }

    private func land() {
        withAnimation(.spring(duration: 0.8, bounce: 0.3)) { finished = true }
    }

    private var gap: some View {
        Spacer(minLength: 4).frame(maxHeight: 18)
    }

    private func row(
        _ entry: RaceEntry, rank: Int, fraction: Double, hourDigits: Int
    ) -> some View {
        HStack(spacing: 14) {
            Text(verbatim: "\(rank + 1)")
                .font(.title2.bold())
                .monospacedDigit()
                .frame(width: 30)
                .contentTransition(.numericText())
            leading(entry)
                .frame(width: RaceRows.iconSize, height: RaceRows.iconSize)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.name)
                    .font(.headline)
                    .lineLimit(1)
                DurationBar(fraction: fraction)
                Text(YearReviewFormat.timestamp(entry.value(at: step), hourDigits: hourDigits))
                    .font(.subheadline)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .opacity(0.75)
            }
        }
    }

    private func run() async {
        let count = steps.count
        guard count > 0 else { return }
        let duration = RaceTiming.stepDuration(count)
        await ReviewSchedule.run(count: count, delay: RaceTiming.startDelay, step: duration) { reached in
            guard !scrubbed else { return }
            withAnimation(.linear(duration: duration)) { step = reached - 1 }
        }
        try? await Task.sleep(for: .seconds(duration + RaceTiming.settleDelay))
        guard !Task.isCancelled, !scrubbed else { return }
        land()
    }
}

private struct YearProgressStrip: View {
    let months: ClosedRange<Int>
    var monthsElapsed: Double

    // tiles fill one after another instead of animating independently
    var animatableData: Double {
        get { monthsElapsed }
        set { monthsElapsed = newValue }
    }

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(months), id: \.self) { month in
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
