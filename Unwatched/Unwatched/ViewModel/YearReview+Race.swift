//
//  YearReview+Race.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

struct RaceStep {
    let month: Int
    let monthsElapsed: Double
}

enum RaceRows {
    static let ranked = 5
    static let shown = ranked + 1
}

struct RaceEntry: Identifiable {
    let id: String
    let name: String
    let symbol: String?
    let cumulative: [TimeInterval]

    var total: TimeInterval { cumulative.last ?? 0 }

    func value(at step: Int) -> TimeInterval {
        cumulative.indices.contains(step) ? cumulative[step] : 0
    }
}

extension [RaceEntry] {
    /// Ties go to the larger year total.
    func ranked(at step: Int) -> [RaceEntry] {
        sorted {
            ($0.value(at: step), $0.total, $1.id) > ($1.value(at: step), $1.total, $0.id)
        }
    }

    var winner: RaceEntry? {
        ranked(at: -1).first
    }
}

extension YearReview {
    static func weeklyTime(
        _ entries: [SendableWatchTimeEntry],
        weekCount: Int,
        calendar: Calendar
    ) -> [String: [TimeInterval]] {
        var weekly: [String: [TimeInterval]] = [:]
        for entry in entries {
            let week = ((calendar.ordinality(of: .day, in: .year, for: entry.date) ?? 1) - 1) / 7
            guard week < weekCount else { continue }
            weekly[entry.channelId, default: Array(repeating: 0, count: weekCount)][week] += entry.watchTime
        }
        return weekly.mapValues(cumulative)
    }

    /// One step per week, ending on its last day.
    static func raceSteps(year: Int, weekCount: Int, dayCount: Int, calendar: Calendar) -> [RaceStep] {
        guard let start = calendar.date(from: DateComponents(year: year)) else { return [] }
        return (0..<weekCount).map { week in
            let lastDay = min(week * 7 + 6, dayCount - 1)
            let date = calendar.date(byAdding: .day, value: lastDay, to: start) ?? start
            let month = calendar.component(.month, from: date) - 1
            let day = calendar.component(.day, from: date)
            let monthLength = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
            return RaceStep(month: month, monthsElapsed: Double(month) + Double(day) / Double(monthLength))
        }
    }

    static func channelRace(
        _ channels: [ChannelStat],
        weekly: [String: [TimeInterval]],
        weekCount: Int
    ) -> [RaceEntry] {
        let empty = Array(repeating: TimeInterval(0), count: weekCount)
        return everShown(channels.map {
            RaceEntry(id: $0.channelId, name: $0.channelName, symbol: nil, cumulative: weekly[$0.channelId] ?? empty)
        }, weekCount: weekCount)
    }

    static func tagRace(
        _ tags: [TagChannels],
        weekly: [String: [TimeInterval]],
        weekCount: Int,
        images: [String: StatsChannelImage]
    ) -> [RaceEntry] {
        let entries = tags.map { tag in
            let series = weekly.filter { tag.contains($0.key, isPodcast: images.isPodcast($0.key)) }.values
            let sum = (0..<weekCount).map { week in series.reduce(0) { $0 + $1[week] } }
            return RaceEntry(id: tag.id, name: tag.name, symbol: tag.symbol, cumulative: sum)
        }
        return everShown(entries.filter { $0.total > 0 }, weekCount: weekCount)
    }

    private static func everShown(_ entries: [RaceEntry], weekCount: Int) -> [RaceEntry] {
        var ids = Set<String>()
        for step in -1..<weekCount {
            ids.formUnion(entries.ranked(at: step).prefix(RaceRows.shown).map(\.id))
        }
        return entries.filter { ids.contains($0.id) }
    }

    private static func cumulative(_ values: [TimeInterval]) -> [TimeInterval] {
        var total: TimeInterval = 0
        return values.map { total += $0; return total }
    }
}
