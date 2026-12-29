//
//  WatchStat.swift
//  Unwatched
//

import Foundation
import SwiftData

@Model
public final class WatchTimeEntry: Exportable {
    public typealias ExportType = SendableWatchTimeEntry

    public var date: Date = Date()
    public var channelId: String = ""
    public var watchTime: TimeInterval = 0
    public var channelName: String?
    public var finishedCount: Int = 0

    public init(
        date: Date,
        channelId: String,
        watchTime: TimeInterval = 0,
        channelName: String? = nil,
        finishedCount: Int = 0
    ) {
        self.date = date
        self.channelId = channelId
        self.watchTime = watchTime
        self.channelName = channelName
        self.finishedCount = finishedCount
    }

    public var toExport: SendableWatchTimeEntry? {
        SendableWatchTimeEntry(
            date: date,
            channelId: channelId,
            channelName: channelName ?? "",
            watchTime: watchTime,
            finishedCount: finishedCount
        )
    }

    /// The GMT midnight of `date`'s calendar day, which is how entries are keyed.
    public static func day(for date: Date) -> Date? {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: components)
    }

    public static func recordFinished(
        _ video: Video,
        on date: Date,
        adding count: Int = 1,
        in modelContext: ModelContext
    ) {
        guard let channel = video.statsChannel, let day = day(for: date) else { return }
        let channelId = channel.id
        let fetch = FetchDescriptor<WatchTimeEntry>(
            predicate: #Predicate { $0.channelId == channelId && $0.date == day }
        )
        guard let entries = try? modelContext.fetch(fetch) else { return }
        let isPacked = changePacked(channelId, day, adding: count, in: modelContext)
        if let entry = entries.max(by: { $0.watchTime < $1.watchTime }) {
            entry.finishedCount = max(entry.finishedCount + count, 0)
        } else if !isPacked, count > 0 {
            modelContext.insert(WatchTimeEntry(
                date: day,
                channelId: channelId,
                channelName: channel.name,
                finishedCount: count
            ))
        }
    }

    /// `false` if that day isn't packed.
    private static func changePacked(
        _ channelId: String,
        _ day: Date,
        adding count: Int,
        in modelContext: ModelContext
    ) -> Bool {
        let start = WatchTimeMonth.start(of: day)
        let fetch = FetchDescriptor<WatchTimeMonth>(predicate: #Predicate { $0.month == start })
        var isPacked = false
        try? WatchTimeMonth.editEntries(in: modelContext, months: fetch) { entry in
            guard entry.channelId == channelId, entry.date == day else { return entry }
            isPacked = true
            return SendableWatchTimeEntry(
                date: day,
                channelId: channelId,
                channelName: entry.channelName,
                watchTime: entry.watchTime,
                finishedCount: max(entry.finishedCount + count, 0)
            )
        }
        return isPacked
    }
}

public struct StatsChannel: Sendable {
    public let id: String
    public let name: String?
}

public extension Video {
    /// The channel, or podcast feed, whose watch time this video counts toward.
    var statsChannel: StatsChannel? {
        if let subscription, subscription.isPodcast {
            return subscription.subscriptionKey.map { StatsChannel(id: $0, name: subscription.title) }
        }
        guard let channelId = youtubeChannelId ?? subscription?.youtubeChannelId else {
            return nil
        }
        let isFromChannel = subscription?.youtubePlaylistId == nil
            && subscription?.youtubeChannelId == channelId
        return StatsChannel(id: channelId, name: isFromChannel ? subscription?.title : channelTitle)
    }
}
