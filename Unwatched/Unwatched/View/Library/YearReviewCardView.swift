//
//  YearReviewCardView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewCardView: View {
    let card: YearReviewCard
    let review: YearReview?
    let isLoading: Bool
    let images: [String: StatsChannelImage]
    let media: YearReviewMedia
    let isActive: Bool
    let skipped: Bool
    var onRaceFinished: (Bool) -> Void = { _ in }

    var body: some View {
        raised(footer: footer) {
            if let review {
                content(review)
            } else if isLoading {
                ProgressView()
            }
        }
        .allowsHitTesting(card.isRace)
    }

    /// Places a slide a third of the way down: free space splits 1:2 above and below.
    private func raised(footer: Text?, @ViewBuilder slide: () -> some View) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            slide().layoutPriority(1)
            Spacer(minLength: 0)
            Spacer(minLength: 0)
            if let footer {
                footer
                    .font(.footnote)
                    .opacity(0.6)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var footer: Text? {
        switch card {
        case .intro: review.flatMap(statsSince)
        case .totalTime: Text("yearReviewTotalRealTime")
        default: nil
        }
    }

    private func statsSince(_ review: YearReview) -> Text? {
        review.statsSince.map { Text("yearReviewStatsSince \(dayText($0))") }
    }

    @ViewBuilder
    private func content(_ review: YearReview) -> some View {
        switch card {
        case .intro: intro(review)
        case .totalTime: totalTime(review).landingHaptic(isActive && !skipped, after: card.duration(for: review))
        case .topChannels, .tags: race(review)
        case .mediaSplit:
            YearReviewMediaSplit(review: review, images: images, isActive: isActive, skipped: skipped)
        case .finished:
            if let finished = review.finished {
                finishedCounts(finished).landingHaptic(isActive && !skipped, after: card.duration(for: review))
            }
        case .busiestMonth:
            YearReviewBusiestPeriod(
                periods: review.periods,
                unit: review.periodUnit,
                busiest: review.busiestPeriodIndex,
                isActive: isActive,
                skipped: skipped
            )
        case .topDays: YearReviewTopDays(days: review.topDays, isActive: isActive, skipped: skipped)
        case .daysWatched:
            YearReviewActiveDays(review: review, isActive: isActive, skipped: skipped)
                .landingHaptic(isActive && !skipped, after: card.duration(for: review))
        case .streak:
            YearReviewStreak(
                streakDays: review.streakDays,
                watchedDays: review.watchedDays,
                reviewedDays: review.reviewedDays,
                isActive: isActive,
                skipped: skipped
            )
        case .outro:
            YearReviewOutro(review: review, images: images)
                .landingHaptic(isActive && !skipped, after: 0.3)
        }
    }

    @ViewBuilder
    private func race(_ review: YearReview) -> some View {
        if card == .topChannels {
            YearReviewRace(
                caption: Text("yearReviewTopChannels"),
                entries: review.channelRace[media] ?? [],
                steps: review.raceSteps,
                months: review.raceMonths,
                isActive: isActive,
                skipped: skipped,
                onFinished: onRaceFinished
            ) {
                YearReviewChannelImage(channelId: $0.id, images: images, size: RaceRows.iconSize)
            }
            .id(media)
        } else {
            YearReviewRace(
                caption: Text("yearReviewTags"),
                entries: review.tagRace,
                steps: review.raceSteps,
                months: review.raceMonths,
                isActive: isActive,
                skipped: skipped
            ) { entry in
                Image(systemName: entry.symbol ?? "tag.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: RaceRows.iconSize * 0.6, height: RaceRows.iconSize * 0.6)
            }
        }
    }

    private func intro(_ review: YearReview) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 0) {
                YearReviewYear(year: review.year)
                Text("yearReview")
                    .font(.system(size: 80, weight: .heavy))
                    .textCase(.uppercase)
                    .minimumScaleFactor(0.1)
                    .lineLimit(1)
                    .opacity(0.75)
            }
            if review.totalTime == 0 {
                Text("yearReviewEmpty")
                    .font(.title3)
                    .opacity(0.8)
                    .padding(.top, 8)
            } else if review.startedLate {
                Text("yearReviewStartedOn \(dayText(review.reviewedDays.lowerBound))")
                    .font(.title3)
                    .opacity(0.8)
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func totalTime(_ review: YearReview) -> some View {
        VStack(spacing: 12) {
            ReviewCaption(text: Text("yearReviewTotalCaption"))
            VStack(spacing: -14) {
                CountUpText(target: review.totalTime, isOn: isActive, skipped: skipped) { value in
                    Int(min(value, review.totalTime) / 60).formatted(.number.grouping(.never))
                }
                .reviewNumber(size: 84)
                .countUp(isActive, skipped: skipped, duration: CountUpTiming.totalTimeDuration)
                .countUpHaptics(isActive, skipped: skipped, duration: CountUpTiming.totalTimeDuration, ticks: 28)
                Text(minutesUnit(review.totalTime))
                    .font(.system(size: 32, weight: .heavy))
                    .opacity(0.6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Duration.seconds(review.totalTime).formatted(.units(allowed: [.minutes], width: .wide))
            )
            VStack(spacing: 4) {
                if review.totalTime >= 3600 {
                    CountUpText(target: review.totalTime, isOn: isActive, skipped: skipped) {
                        AttributedString(localized: "yearReviewTotalHours \(highlighted($0, units: [.hours]))")
                    }
                }
                if review.totalTime >= 86400 {
                    CountUpText(target: review.totalTime, isOn: isActive, skipped: skipped) {
                        AttributedString(
                            localized: "yearReviewTotalDaysOr \(highlighted($0, units: [.days], fraction: .oneDecimal))"
                        )
                    }
                }
                let perDay = review.totalTime / Double(max(review.trackedDayCount, 1))
                CountUpText(target: perDay, isOn: isActive, skipped: skipped) {
                    AttributedString(
                        localized: "yearReviewPerDay \(highlighted($0, units: [.hours, .minutes], width: .abbreviated))"
                    )
                }
            }
            .countUp(isActive, skipped: skipped, duration: CountUpTiming.totalTimeDuration)
            .font(.title3)
            .foregroundStyle(.white.opacity(0.75))
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
    }

    private func finishedCounts(_ counts: FinishedCounts) -> some View {
        let total = Double(counts.total)
        return VStack(spacing: 12) {
            VStack(spacing: 12) {
                ReviewCaption(text: Text("yearReviewFinished"))
                CountUpText(target: total, isOn: isActive, skipped: skipped) {
                    Int(min($0, total)).formatted()
                }
                .reviewNumber(size: 84)
                .countUp(isActive, skipped: skipped)
                .countUpHaptics(isActive, skipped: skipped, ticks: min(counts.total, 24))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("yearReviewFinished") + Text(verbatim: ", \(counts.total.formatted())"))
            if counts.videos > 0 && counts.episodes > 0 {
                VStack(spacing: 4) {
                    Text("yearReviewFinishedVideos \(counts.videos)")
                    Text("yearReviewFinishedEpisodes \(counts.episodes)")
                }
                .font(.title3)
                .foregroundStyle(.white.opacity(0.75))
                .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
    }

    /// A duration inside a sentence; its numbers are bolder and brighter than the words around them.
    private func highlighted(
        _ time: TimeInterval,
        units: Set<Duration.UnitsFormatStyle.Unit>,
        width: Duration.UnitsFormatStyle.UnitWidth = .wide,
        fraction: Duration.UnitsFormatStyle.FractionalPartDisplayStrategy = .hide(rounded: .down)
    ) -> AttributedString {
        let style = Duration.UnitsFormatStyle(allowedUnits: units, width: width, fractionalPart: fraction)
        var text = Duration.seconds(time).formatted(style.attributed)
        for run in text.runs where run.measurement == .value {
            text[run.range].inlinePresentationIntent = .stronglyEmphasized
            text[run.range].foregroundColor = .white
        }
        return text
    }

    /// The localized abbreviated unit alone, e.g. "min".
    private func minutesUnit(_ time: TimeInterval) -> String {
        let text = Duration.seconds(time).formatted(.units(allowed: [.minutes], width: .abbreviated).attributed)
        return text.runs.filter { $0.measurement == .unit }.map { String(text[$0.range].characters) }.joined()
    }

    private func dayText(_ date: Date) -> String {
        date.formatted(YearReviewFormat.gmt(.dateTime.month(.wide).day()))
    }
}

private extension Duration.UnitsFormatStyle.FractionalPartDisplayStrategy {
    static let oneDecimal = Self.show(length: 1, rounded: .down)
}

extension YearReviewCard {
    /// How long the slide's animation runs before it shows its final state.
    @MainActor
    func duration(for review: YearReview) -> Double {
        switch self {
        case .intro, .outro: 0
        case .totalTime: CountUpTiming.total(duration: CountUpTiming.totalTimeDuration)
        case .topChannels, .tags: RaceTiming.duration(stepCount: review.raceSteps.count)
        case .mediaSplit: YearReviewMediaSplit.duration
        case .finished: CountUpTiming.total()
        case .busiestMonth:
            YearReviewBusiestPeriod.duration(busiest: review.busiestPeriodIndex, count: review.periods.count)
        case .topDays: YearReviewTopDays.duration(count: review.topDays.count)
        case .streak: YearReviewStreak.duration(count: review.streakDays.count)
        case .daysWatched: YearReviewActiveDays.duration(for: review)
        }
    }
}
