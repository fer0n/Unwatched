//
//  YearReview+Race.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

struct RaceStep {
    /// The step's last day.
    let date: Date
    let month: Int
    let monthsElapsed: Double
    /// Daily steps label the day, weekly ones only the month.
    let isDaily: Bool
}

enum RaceRows {
    static let ranked = 5
    static let shown = ranked + 1
    static let iconSize: CGFloat = 44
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
    /// Each channel's cumulative time per step of `stepDays`, counted from `start`.
    static func steppedTime(
        _ entries: [SendableWatchTimeEntry],
        start: Date,
        stepDays: Int,
        stepCount: Int,
        calendar: Calendar
    ) -> [String: [TimeInterval]] {
        var stepped: [String: [TimeInterval]] = [:]
        for entry in entries {
            let day = calendar.dateComponents([.day], from: start, to: entry.date).day ?? -1
            let step = day / stepDays
            guard day >= 0, step < stepCount else { continue }
            stepped[entry.channelId, default: Array(repeating: 0, count: stepCount)][step] += entry.watchTime
        }
        return stepped.mapValues(cumulative)
    }

    static func raceSteps(start: Date, stepDays: Int, stepCount: Int, dayCount: Int, calendar: Calendar) -> [RaceStep] {
        (0..<stepCount).map { step in
            let lastDay = min(step * stepDays + stepDays - 1, dayCount - 1)
            let date = calendar.date(byAdding: .day, value: lastDay, to: start) ?? start
            let month = calendar.component(.month, from: date) - 1
            let day = calendar.component(.day, from: date)
            let monthLength = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
            return RaceStep(
                date: date,
                month: month,
                monthsElapsed: Double(month) + Double(day) / Double(monthLength),
                isDaily: stepDays == 1
            )
        }
    }

    static func channelRace(
        _ channels: [ChannelStat],
        stepped: [String: [TimeInterval]],
        stepCount: Int
    ) -> [RaceEntry] {
        let empty = Array(repeating: TimeInterval(0), count: stepCount)
        return everShown(channels.map {
            RaceEntry(id: $0.channelId, name: $0.channelName, symbol: nil, cumulative: stepped[$0.channelId] ?? empty)
        }, stepCount: stepCount)
    }

    static func tagRace(
        _ tags: [TagChannels],
        stepped: [String: [TimeInterval]],
        stepCount: Int,
        images: [String: StatsChannelImage]
    ) -> [RaceEntry] {
        let entries = tags.map { tag in
            let series = stepped.filter { tag.contains($0.key, isPodcast: images.isPodcast($0.key)) }.values
            let sum = (0..<stepCount).map { step in series.reduce(0) { $0 + $1[step] } }
            return RaceEntry(id: tag.id, name: tag.name, symbol: tag.symbol, cumulative: sum)
        }
        return everShown(entries.filter { $0.total > 0 }, stepCount: stepCount)
    }

    private static func everShown(_ entries: [RaceEntry], stepCount: Int) -> [RaceEntry] {
        var ids = Set<String>()
        for step in -1..<stepCount {
            ids.formUnion(entries.ranked(at: step).prefix(RaceRows.shown).map(\.id))
        }
        return entries.filter { ids.contains($0.id) }
    }

    private static func cumulative(_ values: [TimeInterval]) -> [TimeInterval] {
        var total: TimeInterval = 0
        return values.map { total += $0; return total }
    }
}
