//
//  WatchTimeMonth+Entries.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

public struct WatchTimeKey: Hashable, Sendable {
    public let channelId: String
    public let date: Date

    public init(channelId: String, date: Date) {
        self.channelId = channelId
        self.date = date
    }

    public init(_ entry: SendableWatchTimeEntry) {
        self.init(channelId: entry.channelId, date: entry.date)
    }
}

public extension WatchTimeMonth {
    static func start(of date: Date) -> Date {
        gmtCalendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    private static let gmtCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    /// One entry per channel and day. The larger one counts, as in the dedupe.
    static func merged(_ entries: [SendableWatchTimeEntry]) -> [SendableWatchTimeEntry] {
        var result = [WatchTimeKey: SendableWatchTimeEntry](minimumCapacity: entries.count)
        for entry in entries {
            let key = WatchTimeKey(entry)
            guard let other = result[key] else {
                result[key] = entry
                continue
            }
            result[key] = SendableWatchTimeEntry(
                date: entry.date,
                channelId: entry.channelId,
                channelName: other.channelName.isEmpty ? entry.channelName : other.channelName,
                watchTime: max(entry.watchTime, other.watchTime),
                finishedCount: max(entry.finishedCount, other.finishedCount)
            )
        }
        return result.values.sorted { $0.date < $1.date }
    }

    /// All watch time, packed or not.
    static func allEntries(in context: ModelContext) throws -> [SendableWatchTimeEntry] {
        let rows = try context.fetch(FetchDescriptor<WatchTimeEntry>()).compactMap(\.toExport)
        return merged(rows + (try packedEntries(in: context)))
    }

    static func packedEntries(in context: ModelContext) throws -> [SendableWatchTimeEntry] {
        try context.fetch(FetchDescriptor<WatchTimeMonth>()).flatMap { $0.entries ?? [] }
    }

    static func packedEntry(_ key: WatchTimeKey, in context: ModelContext) -> SendableWatchTimeEntry? {
        let start = start(of: key.date)
        let fetch = FetchDescriptor<WatchTimeMonth>(predicate: #Predicate { $0.month == start })
        let months = (try? context.fetch(fetch)) ?? []
        return merged(months.flatMap { $0.entries ?? [] }.filter { WatchTimeKey($0) == key }).first
    }

    /// Removes or changes packed entries. A month with nothing left is deleted.
    static func editEntries(
        in context: ModelContext,
        months fetch: FetchDescriptor<WatchTimeMonth> = FetchDescriptor<WatchTimeMonth>(),
        _ transform: (SendableWatchTimeEntry) -> SendableWatchTimeEntry?
    ) throws {
        for month in try context.fetch(fetch) {
            guard let entries = month.entries else { continue }
            let edited = entries.compactMap(transform)
            if edited == entries {
                continue
            } else if edited.isEmpty {
                context.delete(month)
            } else {
                month.setEntries(edited)
            }
        }
    }
}
