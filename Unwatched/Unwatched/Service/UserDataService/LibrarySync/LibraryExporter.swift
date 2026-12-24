//
//  LibraryExporter.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

enum LibraryContent: String, CaseIterable, Sendable {
    case subscriptions, queue, inbox, history, bookmarks
}

struct LibraryExporter {
    let context: ModelContext
    var kind = SubscriptionExportKind.all
    var contents = Set(LibraryContent.allCases)
    var watchedSince: Date?

    func export() throws -> LibraryFile {
        LibraryFile(
            date: .now,
            subscriptions: contents.contains(.subscriptions) ? try subscriptions() : nil,
            media: contents == [.subscriptions] ? nil : try media()
        )
    }

    private func subscriptions() throws -> [LibraryFile.Feed] {
        let fetch = FetchDescriptor<Subscription>(
            predicate: #Predicate { !$0.isArchived },
            sortBy: [SortDescriptor(\.title)]
        )
        return try context.fetch(fetch)
            .filter { kind.includes(isPodcast: $0.isPodcast) && !$0.isWatchLater }
            .map {
                LibraryFile.Feed(
                    type: $0.isPodcast ? .podcast : .youtube,
                    title: $0.title,
                    channelId: $0.youtubeChannelId,
                    playlistId: $0.youtubePlaylistId,
                    feedUrl: $0.link,
                    subscribed: true,
                    exported: LibraryFile.ExportedFeed(subscribed: true)
                )
            }
    }

    private func media() throws -> [LibraryFile.Media] {
        var videos = [Video]()
        if contents.contains(.queue) {
            let fetch = FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)])
            videos += try context.fetch(fetch).compactMap(\.video)
        }
        if contents.contains(.inbox) {
            let fetch = FetchDescriptor<InboxEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
            videos += try context.fetch(fetch).compactMap(\.video)
        }
        if contents.contains(.history) {
            let since = watchedSince ?? .distantPast
            videos += try context.fetch(FetchDescriptor<Video>(
                predicate: #Predicate { ($0.watchedDate ?? since) > since },
                sortBy: [SortDescriptor(\.watchedDate, order: .reverse)]
            ))
        }
        if contents.contains(.bookmarks) {
            videos += try context.fetch(FetchDescriptor<Video>(
                predicate: #Predicate { $0.bookmarkedDate != nil },
                sortBy: [SortDescriptor(\.bookmarkedDate, order: .reverse)]
            ))
        }
        var seen = Set<String>()
        return videos
            .filter { kind.includes(isPodcast: $0.isPodcast) && seen.insert($0.youtubeId).inserted }
            .map(Self.item)
    }

    private static func item(_ video: Video) -> LibraryFile.Media {
        let list: LibraryFile.List? = video.queueEntry != nil ? .queue : video.inboxEntry != nil ? .inbox : nil
        let subscription = video.subscription
        return LibraryFile.Media(
            id: video.youtubeId,
            type: video.isPodcast ? .podcast : .youtube,
            title: video.title,
            url: video.url,
            mediaUrl: video.mediaUrl,
            thumbnailUrl: video.thumbnailUrl,
            channelTitle: video.channelTitle ?? subscription?.title,
            channelId: video.youtubeChannelId ?? subscription?.youtubeChannelId,
            playlistId: subscription?.youtubePlaylistId,
            feedUrl: video.isPodcast ? subscription?.link : nil,
            publishedDate: video.publishedDate,
            duration: video.duration,
            list: list,
            position: video.elapsedSeconds,
            watched: video.watchedDate != nil ? true : nil,
            watchedDate: video.watchedDate,
            bookmarked: video.bookmarkedDate != nil ? true : nil,
            bookmarkedDate: video.bookmarkedDate,
            exported: LibraryFile.Exported(
                list: list,
                position: video.elapsedSeconds,
                watchedDate: video.watchedDate,
                bookmarkedDate: video.bookmarkedDate
            )
        )
    }
}
