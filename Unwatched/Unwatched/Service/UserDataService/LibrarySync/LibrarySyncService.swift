//
//  LibrarySyncService.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

enum LibrarySyncService {
    struct Summary {
        var changed = 0
        var skipped = [String]()
    }

    @MainActor
    static func export(
        kind: SubscriptionExportKind,
        contents: Set<LibraryContent>,
        watchedSince: Date?
    ) async throws -> Data {
        savePlaybackPosition()
        return try await LibrarySyncActor().export(kind: kind, contents: contents, watchedSince: watchedSince)
    }

    @MainActor
    static func importFile(_ data: Data) async throws -> Summary {
        let file = try await Task.detached { try parse(data) }.value
        let feeds = file.subscriptions ?? []
        let changes = try await LibrarySyncActor().subscriptionChanges(feeds, fileDate: file.date)
        var summary = Summary(skipped: changes.skipped)
        try await subscribe(changes.toAdd, &summary)
        try await importMedia(file, &summary)
        if !changes.toRemove.isEmpty {
            try await SubscriptionService.deleteSubscriptions(changes.toRemove).value
            summary.changed += changes.toRemove.count
        }
        return summary
    }

    static func parse(_ data: Data) throws -> LibraryFile {
        let isJSON = data.first { !" \t\r\n\u{FEFF}".utf8.contains($0) } == UInt8(ascii: "{")
        if isJSON {
            return try LibraryFile.decoded(from: data)
        }
        let feeds = OPMLParser(data: data).parse().map {
            LibraryFile.Feed(
                type: $0.isPodcast ? .podcast : .youtube,
                title: $0.title,
                channelId: $0.youtubeChannelId,
                playlistId: $0.youtubePlaylistId,
                feedUrl: $0.link
            )
        }
        guard !feeds.isEmpty else {
            throw LibraryFileError.unsupportedFile
        }
        return LibraryFile(date: .now, subscriptions: feeds)
    }

    private static func subscribe(_ feeds: [SendableSubscription], _ summary: inout Summary) async throws {
        guard !feeds.isEmpty else { return }
        for state in try await SubscriptionService.addSubscriptions(from: feeds) {
            if state.success || state.alreadyAdded {
                summary.changed += 1
            } else {
                summary.skipped.append(state.title ?? "-")
            }
        }
    }

    @MainActor
    private static func importMedia(_ file: LibraryFile, _ summary: inout Summary) async throws {
        guard let media = file.media, !media.isEmpty else { return }
        await lookUpVideosWithoutTitle(media)

        savePlaybackPosition()
        let player = PlayerManager.shared
        let context = DataProvider.mainContext
        let loadedId = player.video?.youtubeId
        let playingId = player.isPlaying ? loadedId : nil
        let topBefore = player.topVideoInQueue(context)?.youtubeId

        let result = try await LibrarySyncActor().merge(
            media.filter { $0.id != playingId },
            fileDate: file.date,
            loadedVideoId: loadedId
        )
        summary.changed += result.changed
        summary.skipped += result.skipped

        guard !player.isPlaying else { return }
        if let position = result.loadedVideoPosition, let loadedId, player.video?.youtubeId == loadedId {
            player.seek(to: position)
            player.updateElapsedTime(position, videoId: loadedId, immediate: true)
        }
        if player.topVideoInQueue(context)?.youtubeId != topBefore {
            player.loadTopmostVideoFromQueue(modelContext: context)
        }
    }

    private static func lookUpVideosWithoutTitle(_ media: [LibraryFile.Media]) async {
        for youtubeId in (try? await LibrarySyncActor().youtubeIdsWithoutTitle(media)) ?? [] {
            guard let url = YoutubeUrlParser.watchUrl(youtubeId: youtubeId) else { continue }
            do {
                _ = try await VideoService.addForeignUrlsReturningIds([url], in: nil)
            } catch {
                Log.error("library import: looking up \(youtubeId) failed: \(error)")
            }
        }
    }

    @MainActor
    private static func savePlaybackPosition() {
        if PlayerManager.shared.video != nil {
            PlayerManager.shared.updateElapsedTime(immediate: true)
        }
        VideoService.commitPendingVideoUpdates()
    }
}
