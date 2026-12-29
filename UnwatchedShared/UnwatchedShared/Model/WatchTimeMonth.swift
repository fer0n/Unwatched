//
//  WatchTimeMonth.swift
//  UnwatchedShared
//

import Foundation
import OSLog
import SwiftData

/// Every `WatchTimeEntry` of a month that is over in one iCloud record, with all channels and days kept.
@Model
public final class WatchTimeMonth {
    /// GMT midnight of the first, like the days in `WatchTimeEntry.date`.
    public var month: Date = Date(timeIntervalSince1970: 0)
    public var data: Data?

    public var updatedDate: Date?
    public var tieBreaker: String = ""

    public init(month: Date) {
        self.month = month
        self.tieBreaker = UUID().uuidString
    }

    /// `nil` if a newer version wrote something this one can't read; it must not be overwritten then.
    public var entries: [SendableWatchTimeEntry]? {
        guard let data else { return [] }
        guard let channels = PackedCoding.decode([Channel].self, from: data) else {
            Log.data.error("WatchTimeMonth: couldn't decode \(self.month)")
            return nil
        }
        return channels.flatMap { channel in
            channel.days.map { day in
                SendableWatchTimeEntry(
                    date: month.addingTimeInterval(day.offset),
                    channelId: channel.id,
                    channelName: channel.name ?? "",
                    watchTime: day.watchTime,
                    finishedCount: day.finished ?? 0
                )
            }
        }
    }

    /// Writes only a real change: any write exports the whole month again.
    public func setEntries(_ entries: [SendableWatchTimeEntry]) {
        let channels = Dictionary(grouping: entries, by: \.channelId)
            .map { id, entries in
                Channel(
                    id: id,
                    name: entries.lazy.map(\.channelName).first { !$0.isEmpty },
                    days: entries.sorted { $0.date < $1.date }.map {
                        Day(
                            offset: $0.date.timeIntervalSince(month),
                            watchTime: $0.watchTime,
                            finished: $0.finishedCount == 0 ? nil : $0.finishedCount
                        )
                    }
                )
            }
            .sorted { $0.id < $1.id }
        guard let encoded = PackedCoding.encode(channels), encoded != data else { return }
        data = encoded
        updatedDate = .now
    }

    private struct Channel: Codable {
        let id: String
        let name: String?
        let days: [Day]

        enum CodingKeys: String, CodingKey {
            case id = "i", name = "n", days = "d"
        }
    }

    private struct Day: Codable {
        /// Seconds since the start of the month.
        let offset: TimeInterval
        let watchTime: TimeInterval
        let finished: Int?

        enum CodingKeys: String, CodingKey {
            case offset = "o", watchTime = "w", finished = "f"
        }
    }
}
