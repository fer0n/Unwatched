//
//  YearReviewActiveDays.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewActiveDays: View {
    let review: YearReview
    let isActive: Bool
    var skipped = false

    static func duration(for review: YearReview) -> Double {
        CountUpTiming.total(duration: fillDuration(review))
    }

    private static func fillDuration(_ review: YearReview) -> Double {
        ReviewSchedule.fillDuration(days: review.watchedDays.count)
    }

    @State private var lit = 0

    var body: some View {
        VStack(spacing: 16) {
            ReviewCaption(text: Text("yearReviewActiveDays"))
            CountUpText(value: Double(review.activeDays) * progress, final: Double(review.activeDays)) {
                Int($0.rounded()).formatted()
            }
            .reviewNumber(size: 64)
            .reviewShine(lit > 0 && lit == review.watchedDays.count, haptic: !skipped)
            DurationBar(fraction: review.activeDaysShare * progress)
                .frame(maxWidth: 260)
            CountUpText(value: review.activeDaysShare * progress, final: review.activeDaysShare, format: shareText)
                .font(.title3)
                .opacity(0.8)
            YearReviewCalendar(days: review.reviewedDays, heightBudget: 300) { day in
                guard let index = review.watchedDayOrder[day] else { return 0.08 }
                return index < lit ? 1 : 0.15
            }
            .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .reviewAnimation(isActive: isActive, skipped: skipped) {
            lit = 0
        } finish: {
            lit = review.watchedDays.count
        } animate: {
            await run()
        }
    }

    private var progress: Double {
        Double(lit) / Double(max(review.watchedDays.count, 1))
    }

    private func shareText(_ share: Double) -> String {
        let share = share.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
        if review.startedLate {
            return String(localized: "yearReviewActiveDaysShareSince \(share)")
        }
        return review.isCurrentYear
            ? String(localized: "yearReviewActiveDaysShareSoFar \(share)")
            : String(localized: "yearReviewActiveDaysShare \(share)")
    }

    private func run() async {
        let count = review.watchedDays.count
        guard count > 0 else { return }
        let steps = min(count, 60)
        let step = Self.fillDuration(review) / Double(steps)
        await ReviewSchedule.run(count: steps, delay: CountUpTiming.delay, step: step, tick: .dayTick) { index in
            withAnimation(.easeOut(duration: 0.15)) { lit = count * index / steps }
        }
    }
}
