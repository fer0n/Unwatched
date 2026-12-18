//
//  YearReview.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

struct TagChannels: Sendable {
    let id: String
    let name: String
    let symbol: String
    let channelIds: Set<String>
    let isExcluding: Bool
    let podcasts: TagPodcasts

    func contains(_ channelId: String, isPodcast: Bool) -> Bool {
        switch podcasts {
        case .all where isPodcast: true
        case .hidden where isPodcast: false
        default: channelIds.contains(channelId) != isExcluding
        }
    }
}

enum ReviewPeriodUnit {
    case month, week
}

struct ReviewPeriod {
    let start: Date
    let lastDay: Date
    let time: TimeInterval
}

enum YearReviewMedia: CaseIterable {
    case all, videos, podcasts
}

struct YearReviewSource {
    var entries: [SendableWatchTimeEntry] = []
    var images: [String: StatsChannelImage] = [:]
    var tags: [TagChannels] = []
}

struct FinishedCounts {
    let videos: Int
    let episodes: Int

    var total: Int { videos + episodes }
}

struct YearReview {
    let year: Int
    let totalTime: TimeInterval
    let podcastTime: TimeInterval
    let videoTime: TimeInterval
    let topChannels: [ChannelStat]
    let channelCount: Int
    let topPodcasts: [ChannelStat]
    let topVideoChannels: [ChannelStat]
    let channelRace: [YearReviewMedia: [RaceEntry]]
    let tagRace: [RaceEntry]
    let raceSteps: [RaceStep]
    let periods: [ReviewPeriod]
    let periodUnit: ReviewPeriodUnit
    let topDays: [WatchTimePoint]
    let activeDays: Int
    let trackedDayCount: Int
    let isCurrentYear: Bool
    let streakDays: [Date]
    let watchedDays: Set<Date>
    /// Each watched day's position in date order.
    let watchedDayOrder: [Date: Int]
    /// Jan 1, or the first watched day for someone who started later, through Dec 31 or today.
    let reviewedDays: ClosedRange<Date>
    /// Months the race strip shows, 0-based.
    let raceMonths: ClosedRange<Int>
    /// The review starts at the first watched day instead of Jan 1.
    let startedLate: Bool
    /// When stats tracking began, if that falls in this year; days before it can't have entries.
    let statsSince: Date?
    let finished: FinishedCounts?

    var longestStreak: Int { streakDays.count }

    var hasBothMedia: Bool { podcastTime >= 60 && videoTime >= 60 }

    var cards: [YearReviewCard] {
        guard totalTime > 0 else { return [.intro] }
        var cards: [YearReviewCard] = [.intro, .totalTime]
        if channelRace[.all]?.isEmpty == false { cards.append(.topChannels) }
        if !tagRace.isEmpty { cards.append(.tags) }
        if hasBothMedia { cards.append(.mediaSplit) }
        if finished != nil { cards.append(.finished) }
        cards += [.busiestMonth, .topDays]
        if longestStreak > 1 { cards.append(.streak) }
        return cards + [.daysWatched, .outro]
    }
    var activeDaysShare: Double { Double(activeDays) / Double(max(trackedDayCount, 1)) }

    var busiestPeriodIndex: Int {
        periods.indices.max { periods[$0].time < periods[$1].time } ?? 0
    }

    var busiestPeriod: ReviewPeriod { periods[busiestPeriodIndex] }

    /// Shorter reviews race day by day.
    static let dailyRaceBelow = 70
    /// Shorter reviews show their busiest week instead of month.
    static let weeklyPeriodsBelow = 90

    static func make(
        year: Int,
        source: YearReviewSource,
        today: Date
    ) -> YearReview {
        let calendar = YearReviewVM.calendar
        let allYearEntries = source.entries.filter { calendar.component(.year, from: $0.date) == year }
        let yearEntries = allYearEntries.filter(\.hasWatchTime)
        let byDay = Dictionary(grouping: yearEntries, by: \.date)
            .mapValues { $0.reduce(0) { $0 + $1.watchTime } }
        let days = byDay.keys.sorted()
        let span = ReviewSpan(year: year, firstDay: days.first, today: today, calendar: calendar)

        let stepDays = span.dayCount < dailyRaceBelow ? 1 : 7
        let stepCount = (span.dayCount + stepDays - 1) / stepDays
        let topChannels = channelStats(yearEntries)
        let stepped = steppedTime(
            yearEntries, start: span.start, stepDays: stepDays, stepCount: stepCount, calendar: calendar
        )
        let podcasts = topChannels.filter { source.images.isPodcast($0.channelId) }
        let videoChannels = topChannels.filter { !source.images.isPodcast($0.channelId) }
        let periodUnit: ReviewPeriodUnit = span.dayCount < weeklyPeriodsBelow ? .week : .month

        return YearReview(
            year: year,
            totalTime: yearEntries.reduce(0) { $0 + $1.watchTime },
            podcastTime: podcasts.reduce(0) { $0 + $1.watchTime },
            videoTime: videoChannels.reduce(0) { $0 + $1.watchTime },
            topChannels: Array(topChannels.prefix(5)),
            channelCount: topChannels.count,
            topPodcasts: Array(podcasts.prefix(3)),
            topVideoChannels: Array(videoChannels.prefix(3)),
            channelRace: [
                .all: channelRace(topChannels, stepped: stepped, stepCount: stepCount),
                .videos: channelRace(videoChannels, stepped: stepped, stepCount: stepCount),
                .podcasts: channelRace(podcasts, stepped: stepped, stepCount: stepCount)
            ],
            tagRace: tagRace(source.tags, stepped: stepped, stepCount: stepCount, images: source.images),
            raceSteps: raceSteps(
                start: span.start, stepDays: stepDays, stepCount: stepCount, dayCount: span.dayCount, calendar: calendar
            ),
            periods: periods(periodUnit, from: span.start, to: span.end, byDay: byDay, calendar: calendar),
            periodUnit: periodUnit,
            topDays: byDay.sorted { $0.value > $1.value }
                .prefix(3)
                .map { WatchTimePoint(date: $0.key, time: $0.value) },
            activeDays: days.count,
            trackedDayCount: span.trackedDayCount,
            isCurrentYear: span.isCurrentYear,
            streakDays: longestStreak(days, calendar: calendar),
            watchedDays: Set(days),
            watchedDayOrder: Dictionary(uniqueKeysWithValues: days.enumerated().map { ($1, $0) }),
            reviewedDays: span.start...span.end,
            raceMonths: span.months(calendar),
            startedLate: span.startedLate,
            statsSince: span.startedLate ? nil : span.statsSince,
            finished: finishedCounts(allYearEntries, source: source, from: span.start, calendar: calendar)
        )
    }

    private static func finishedCounts(
        _ yearEntries: [SendableWatchTimeEntry],
        source: YearReviewSource,
        from start: Date,
        calendar: Calendar
    ) -> FinishedCounts? {
        guard let countingBegan = source.entries.lazy.filter({ $0.finishedCount > 0 }).map(\.date).min(),
              let latestStart = calendar.date(byAdding: .day, value: ReviewSpan.lateStartDays, to: start),
              countingBegan <= latestStart else { return nil }
        let episodes = yearEntries.reduce(0) { source.images.isPodcast($1.channelId) ? $0 + $1.finishedCount : $0 }
        let total = yearEntries.reduce(0) { $0 + $1.finishedCount }
        guard total > 0 else { return nil }
        return FinishedCounts(videos: total - episodes, episodes: episodes)
    }

    private static func channelStats(_ entries: [SendableWatchTimeEntry]) -> [ChannelStat] {
        Dictionary(grouping: entries, by: \.channelId)
            .map { channelId, entries in
                ChannelStat(
                    channelId: channelId,
                    channelName: entries.first?.channelName ?? channelId,
                    watchTime: entries.reduce(0) { $0 + $1.watchTime }
                )
            }
            .sorted { $0.watchTime > $1.watchTime }
    }

    /// Weeks are 7-day blocks from the first day.
    private static func periods(
        _ unit: ReviewPeriodUnit,
        from start: Date,
        to end: Date,
        byDay: [Date: TimeInterval],
        calendar: Calendar
    ) -> [ReviewPeriod] {
        var periodStart = switch unit {
        case .month: calendar.dateInterval(of: .month, for: start)?.start ?? start
        case .week: start
        }
        var periods: [ReviewPeriod] = []
        while periodStart <= end {
            let next = switch unit {
            case .month: calendar.date(byAdding: .month, value: 1, to: periodStart)
            case .week: calendar.date(byAdding: .day, value: 7, to: periodStart)
            }
            guard let next, let lastDay = calendar.date(byAdding: .day, value: -1, to: next) else { break }
            let time = byDay.reduce(0) { $1.key >= periodStart && $1.key < next ? $0 + $1.value : $0 }
            periods.append(ReviewPeriod(start: periodStart, lastDay: min(lastDay, end), time: time))
            periodStart = next
        }
        return periods
    }

    private static func longestStreak(_ days: [Date], calendar: Calendar) -> [Date] {
        var longest: [Date] = []
        var current: [Date] = []
        for day in days {
            if let previous = current.last, calendar.date(byAdding: .day, value: 1, to: previous) == day {
                current.append(day)
            } else {
                current = [day]
            }
            if current.count > longest.count {
                longest = current
            }
        }
        return longest
    }
}

/// The days a review covers: Jan 1, or a late starter's first day, through Dec 31 or today.
struct ReviewSpan {
    /// Watch time stats shipped in build 313.
    static let statsLaunch = YearReviewVM.calendar
        .date(from: DateComponents(year: 2026, month: 1, day: 18)) ?? .distantPast
    /// A first watched day this long after the year (or stats) began counts as a late start.
    static let lateStartDays = 21

    let start: Date
    let end: Date
    let isCurrentYear: Bool
    let startedLate: Bool
    /// When stats tracking began, if that falls in this year.
    let statsSince: Date?
    let dayCount: Int
    /// Days since the start or since stats tracking began, whichever is later.
    let trackedDayCount: Int

    init(year: Int, firstDay: Date?, today: Date, calendar: Calendar) {
        isCurrentYear = calendar.component(.year, from: today) == year
        let yearStart = calendar.date(from: DateComponents(year: year)) ?? today
        end = isCurrentYear
            ? today
            : calendar.date(from: DateComponents(year: year, month: 12, day: 31)) ?? today
        // Beta builds tracked before the launch.
        let trackingBegan = min(Self.statsLaunch, firstDay ?? .distantFuture)
        statsSince = calendar.component(.year, from: trackingBegan) == year ? trackingBegan : nil
        let trackedStart = max(yearStart, statsSince ?? yearStart)
        let lateStart = firstDay.flatMap {
            (calendar.dateComponents([.day], from: trackedStart, to: $0).day ?? 0) > Self.lateStartDays ? $0 : nil
        }
        startedLate = lateStart != nil
        start = min(lateStart ?? yearStart, end)
        dayCount = Self.days(from: start, to: end, calendar: calendar)
        trackedDayCount = Self.days(from: max(start, trackedStart), to: end, calendar: calendar)
    }

    /// 0-based.
    func months(_ calendar: Calendar) -> ClosedRange<Int> {
        (calendar.component(.month, from: start) - 1)...(calendar.component(.month, from: end) - 1)
    }

    /// Counting both ends.
    private static func days(from start: Date, to end: Date, calendar: Calendar) -> Int {
        (calendar.dateComponents([.day], from: start, to: end).day ?? 0) + 1
    }
}
