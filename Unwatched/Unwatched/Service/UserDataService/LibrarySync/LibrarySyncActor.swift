//
//  LibrarySyncActor.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

actor LibrarySyncActor: SharedContextActor {
    func export(
        kind: SubscriptionExportKind,
        contents: Set<LibraryContent>,
        watchedSince: Date?
    ) throws -> Data {
        try LibraryExporter(
            context: DataProvider.newContext(),
            kind: kind,
            contents: contents,
            watchedSince: watchedSince
        ).export().encoded()
    }

    func merge(
        _ media: [LibraryFile.Media],
        fileDate: Date,
        loadedVideoId: String?
    ) throws -> LibraryImporter.Result {
        try SuspensionGuard.run("libraryImport") {
            var importer = LibraryImporter(
                context: DataProvider.newContext(),
                fileDate: fileDate,
                loadedVideoId: loadedVideoId
            )
            return try importer.merge(media)
        }
    }

    struct SubscriptionChanges {
        var toAdd = [SendableSubscription]()
        var toRemove = [PersistentIdentifier]()
        var skipped = [String]()
    }

    func subscriptionChanges(_ feeds: [LibraryFile.Feed], fileDate: Date) throws -> SubscriptionChanges {
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { !$0.isArchived })
        let active = Dictionary(grouping: try DataProvider.newContext().fetch(fetch), by: \.duplicateKey)
        var changes = SubscriptionChanges()
        var seen = Set<String>()
        for feed in feeds {
            guard let key = feed.key else {
                changes.skipped.append(feed.sendable.title)
                continue
            }
            guard seen.insert(key).inserted else { continue }
            let existing = active[key] ?? []
            if feed.subscribed == false {
                changes.toRemove += existing
                    .filter { ($0.subscribedDate ?? .distantPast) <= fileDate }
                    .map(\.persistentModelID)
            } else if existing.isEmpty, feed.exported?.subscribed != true || active.isEmpty {
                changes.toAdd.append(feed.sendable)
            }
        }
        return changes
    }

    func youtubeIdsWithoutTitle(_ media: [LibraryFile.Media]) throws -> [String] {
        let ids = media.filter { $0.title == nil && !$0.isPodcast && $0.isYoutubeId && $0.hasState }.map(\.id)
        guard !ids.isEmpty else { return [] }
        let known = try DataProvider.newContext()
            .fetch(FetchDescriptor<Video>(predicate: #Predicate { ids.contains($0.youtubeId) }))
            .map(\.youtubeId)
        return Array(Set(ids).subtracting(known))
    }
}
