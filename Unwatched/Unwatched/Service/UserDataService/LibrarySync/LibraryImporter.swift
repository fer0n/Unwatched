//
//  LibraryImporter.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

/// Merges a file into the library: what it leaves out stays, and what changed here since its date wins.
struct LibraryImporter {
    struct Result: Sendable {
        var changed = 0
        var skipped = [String]()
        /// For the player to apply, which would otherwise save its own time over it.
        var loadedVideoPosition: Double?
    }

    let context: ModelContext
    let fileDate: Date
    var loadedVideoId: String?

    private var result = Result()
    private var toQueue = [Video]()
    private var toInbox = [Video]()

    init(context: ModelContext, fileDate: Date, loadedVideoId: String? = nil) {
        self.context = context
        self.fileDate = fileDate
        self.loadedVideoId = loadedVideoId
    }

    mutating func merge(_ media: [LibraryFile.Media]) throws -> Result {
        let wasEmpty = try context.fetchCount(FetchDescriptor<Video>()) == 0
        let videos = try existingVideos(media)
        let subscriptions = Dictionary(
            try context.fetch(FetchDescriptor<Subscription>()).map { ($0.duplicateKey, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var seen = Set<String>()
        for item in media where seen.insert(item.id).inserted {
            if let video = BackupRestorer.preferredCopy(videos[item.id] ?? []) {
                let isNew = (video.createdDate ?? .distantPast) > fileDate
                if update(video, from: item, isNew: isNew) {
                    result.changed += 1
                }
                continue
            }
            let subscription = item.subscriptionKey.flatMap { subscriptions[$0] }
            // unsubscribing deletes what was only in the inbox
            let wasDeletedHere = !wasEmpty && item.wasOnlyInInbox && subscription?.isArchived != false
            guard item.hasState, !wasDeletedHere else { continue }
            guard let video = item.makeVideo() else {
                result.skipped.append(item.title ?? item.id)
                continue
            }
            context.insert(video)
            video.subscription = subscription
            _ = update(video, from: item, isNew: true)
            result.changed += 1
        }
        if !toQueue.isEmpty {
            QueueInsertionService.insertQueueEntries(
                at: -1,
                videos: toQueue,
                autoStacking: .joinInPlace,
                modelContext: context
            )
        }
        QueueInsertionService.addVideosToInbox(toInbox, modelContext: context)
        if context.hasChanges {
            try context.save()
        }
        return result
    }

    private func existingVideos(_ media: [LibraryFile.Media]) throws -> [String: [Video]] {
        let ids = media.map(\.id)
        let fetch = ids.count > 500
            ? FetchDescriptor<Video>()
            : FetchDescriptor<Video>(predicate: #Predicate { ids.contains($0.youtubeId) })
        return Dictionary(grouping: try context.fetch(fetch), by: \.youtubeId)
    }

    /// - Parameter isNew: the video wasn't here yet when the file was exported, so what's unchanged in it counts too.
    private mutating func update(_ video: Video, from item: LibraryFile.Media, isNew: Bool) -> Bool {
        let list = listToApply(item, to: video, isNew: isNew)
        var didChange = false
        if isNew || item.isWatchedChanged {
            didChange = updateWatched(video, from: item)
            let staysListed = item.isListed && !item.wasWatchedThere(since: fileDate)
            if didChange, video.watchedDate != nil, list == nil, !staysListed {
                VideoService.clearEntries(from: video, modelContext: context, save: false)
                video.clearedDate = .now
            }
        }
        if isNew || item.isBookmarkChanged {
            didChange = updateBookmark(video, from: item) || didChange
        }
        if let position = positionToApply(item, to: video, isNew: isNew) {
            if video.youtubeId == loadedVideoId {
                result.loadedVideoPosition = position
            } else {
                video.elapsedSeconds = position
            }
            didChange = true
        }
        if let list {
            apply(list, to: video)
            didChange = true
        }
        return didChange
    }

    private func updateWatched(_ video: Video, from item: LibraryFile.Media) -> Bool {
        let watched = item.watched ?? (item.watchedDate != nil)
        guard watched else {
            guard item.watched == false, let current = video.watchedDate, current <= fileDate else { return false }
            WatchTimeEntry.recordFinished(video, on: current, adding: -1, in: context)
            video.watchedDate = nil
            return true
        }
        let date = min(item.watchedDate ?? .now, .now)
        // the interval keeps a rewatch from being counted twice, see `VideoService.setVideoWatched`
        if let current = video.watchedDate,
           item.watchedDate == nil || date.timeIntervalSince(current) < Const.rewatchCountInterval {
            return false
        }
        WatchTimeEntry.recordFinished(video, on: date, in: context)
        video.watchedDate = date
        return true
    }

    private func updateBookmark(_ video: Video, from item: LibraryFile.Media) -> Bool {
        if item.bookmarked ?? (item.bookmarkedDate != nil) {
            guard video.bookmarkedDate == nil else { return false }
            video.bookmarkedDate = item.bookmarkedDate ?? fileDate
            return true
        }
        guard item.bookmarked == false, let current = video.bookmarkedDate, current <= fileDate else { return false }
        video.bookmarkedDate = nil
        return true
    }

    private func positionToApply(_ item: LibraryFile.Media, to video: Video, isNew: Bool) -> Double? {
        let exported = item.exported?.position
        guard let position = item.position.map({ max(0, $0) }), isNew || position != exported else { return nil }
        guard let current = video.elapsedSeconds else { return position }
        guard position != current else { return nil }
        let isUnchangedHere = !isNew && exported.map { abs($0 - current) < 1 } ?? false
        return isUnchangedHere || position > current ? position : nil
    }

    private func listToApply(_ item: LibraryFile.Media, to video: Video, isNew: Bool) -> LibraryFile.List? {
        let current: LibraryFile.List = video.queueEntry != nil ? .queue : video.inboxEntry != nil ? .inbox : .cleared
        guard let list = item.list, list != current else { return nil }
        let isChangedThere = item.exported.map { $0.list ?? .cleared != list }
        if let exported = item.exported, !isNew {
            let isUnchangedHere = exported.list ?? .cleared == current
            guard isChangedThere == true, isUnchangedHere else { return nil }
        }
        if list == .cleared { return list }
        if isChangedThere != true, item.wasWatchedThere(since: fileDate) { return nil }
        let lastCleared = [video.clearedDate, video.watchedDate].compactMap { $0 }.max() ?? .distantPast
        return lastCleared > fileDate ? nil : list
    }

    private mutating func apply(_ list: LibraryFile.List, to video: Video) {
        switch list {
        case .queue: toQueue.append(video)
        case .inbox: toInbox.append(video)
        case .cleared: VideoService.clearEntries(from: video, modelContext: context, save: false)
        }
    }
}
