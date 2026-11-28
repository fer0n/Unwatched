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
    var outroBottomInset: CGFloat = 0

    var body: some View {
        if let review {
            content(review)
        } else if isLoading {
            ProgressView()
        }
    }

    @ViewBuilder
    private func content(_ review: YearReview) -> some View {
        switch card {
        case .intro: intro(review)
        case .totalTime: totalTime(review).landingHaptic(isActive && !skipped, after: card.duration(for: review))
        case .videos: videos(review).landingHaptic(isActive && !skipped, after: card.duration(for: review))
        case .topChannels, .tags: race(review)
        case .mediaSplit:
            YearReviewMediaSplit(review: review, images: images, isActive: isActive, skipped: skipped)
        case .busiestMonth:
            YearReviewBusiestMonth(
                months: review.months,
                busiest: review.busiestMonthIndex,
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
            YearReviewOutro(review: review, images: images, bottomInset: outroBottomInset)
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
                isActive: isActive,
                skipped: skipped
            ) {
                YearReviewChannelImage(channelId: $0.id, images: images, size: $1)
            }
            .id(media)
        } else {
            YearReviewRace(
                caption: Text("yearReviewTags"),
                entries: review.tagRace,
                steps: review.raceSteps,
                isActive: isActive,
                skipped: skipped
            ) { entry, size in
                Image(systemName: entry.symbol ?? "tag.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.6, height: size * 0.6)
                    .frame(width: size, height: size)
            }
        }
    }

    private func intro(_ review: YearReview) -> some View {
        VStack(spacing: 12) {
            ReviewCaption(text: Text("yearReview"))
            YearReviewYear(year: review.year)
            if review.totalTime == 0 {
                Text("yearReviewEmpty")
                    .font(.title3)
                    .opacity(0.8)
            }
        }
        .multilineTextAlignment(.center)
    }

    private func totalTime(_ review: YearReview) -> some View {
        let hours = (review.totalTime / 3600).rounded(.down)
        let minutes = ((review.totalTime - hours * 3600) / 60).rounded(.down)
        return VStack(spacing: 12) {
            ReviewCaption(text: Text("yearReviewTotalCaption"))
            CountUpText(target: review.totalTime, isOn: isActive, skipped: skipped) { value in
                let progress = review.totalTime > 0 ? value / review.totalTime : 1
                return totalTimeText(progress: progress, hours: hours, minutes: minutes)
            }
            .reviewNumber(size: 64)
            .countUp(isActive, skipped: skipped, duration: CountUpTiming.totalTimeDuration)
            .countUpHaptics(isActive, skipped: skipped, duration: CountUpTiming.totalTimeDuration, ticks: 28)
            VStack(spacing: 4) {
                Text("yearReviewTotalDays \(fullDays(review.totalTime))")
                Text("yearReviewPerDay \(YearReviewFormat.hours(review.totalTime / Double(max(review.daysInYear, 1))))")
            }
            .font(.title3)
            .opacity(0.8)
            .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
    }

    private func videos(_ review: YearReview) -> some View {
        VStack(spacing: 50) {
            if review.videosWatched > 0 {
                stat(caption: Text("yearReviewVideos"), value: count(review.videosWatched))
            }
            if review.episodesWatched > 0 {
                stat(caption: Text("yearReviewEpisodes"), value: count(review.episodesWatched))
            }
        }
        .countUpHaptics(isActive, skipped: skipped)
    }

    private func count(_ value: Int) -> some View {
        CountUpText(target: Double(value), isOn: isActive, skipped: skipped) { Int($0.rounded()).formatted() }
            .countUp(isActive, skipped: skipped)
    }

    private func stat(caption: Text, value: some View) -> some View {
        VStack(spacing: 12) {
            ReviewCaption(text: caption)
            value
                .reviewNumber(size: 64)
        }
        .multilineTextAlignment(.center)
    }

    /// Hours and minutes each count up to their final value, so the width never changes.
    private func totalTimeText(progress: Double, hours: Double, minutes: Double) -> AttributedString {
        let unitFont = Font.system(size: 32, weight: .heavy)
        let progress = min(max(progress, 0), 1)
        let shownHours = (hours * progress).rounded(.down)
        var text = AttributedString()
        if hours > 0 {
            text += YearReviewFormat.paddedNumber(
                shownHours * 3600, unit: .hours, digits: YearReviewFormat.digits(hours), unitFont: unitFont
            )
        }
        if minutes > 0 || hours == 0 {
            if hours > 0 { text += AttributedString(" ") }
            let shownMinutes = (minutes * progress).rounded(.down) * 60
            let digits = YearReviewFormat.digits(minutes)
            text += YearReviewFormat.paddedNumber(shownMinutes, unit: .minutes, digits: digits, unitFont: unitFont)
        }
        return text
    }

    private func fullDays(_ time: TimeInterval) -> String {
        (time / 86400).formatted(.number.precision(.fractionLength(1)))
    }
}

extension YearReviewCard {
    /// How long the slide's animation runs before it shows its final state.
    @MainActor
    func duration(for review: YearReview) -> Double {
        switch self {
        case .intro, .outro: 0
        case .totalTime: CountUpTiming.total(duration: CountUpTiming.totalTimeDuration)
        case .videos: CountUpTiming.total()
        case .topChannels, .tags: RaceTiming.duration(stepCount: review.raceSteps.count)
        case .mediaSplit: YearReviewMediaSplit.duration
        case .busiestMonth: YearReviewBusiestMonth.duration(busiest: review.busiestMonthIndex)
        case .topDays: YearReviewTopDays.duration(count: review.topDays.count)
        case .streak: YearReviewStreak.duration(count: review.streakDays.count)
        case .daysWatched: YearReviewActiveDays.duration(for: review)
        }
    }
}
