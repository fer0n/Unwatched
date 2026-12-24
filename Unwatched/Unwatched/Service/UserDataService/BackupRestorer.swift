//
//  BackupRestorer.swift
//  Unwatched
//

import Foundation
import SwiftData
import OSLog
import UnwatchedShared

/// Updates rows in place, as recreating them makes iCloud sync everything again.
struct BackupRestorer {
    enum Mode {
        case replaceAll
        /// Existing rows win.
        case addMissing
    }

    let context: ModelContext
    let mode: Mode

    private(set) var videosByBackupId = [Int: Video]()
    private(set) var videosByYoutubeId = [String: Video]()
    private var matchedVideos = [(video: Video, backup: SendableVideo)]()

    init(context: ModelContext, mode: Mode) {
        self.context = context
        self.mode = mode
    }

    mutating func restore(_ backup: UnwatchedBackup) throws {
        let queueEntries = try context.fetch(FetchDescriptor<QueueEntry>())
        let inboxEntries = try context.fetch(FetchDescriptor<InboxEntry>())
        let subscriptions = try context.fetch(FetchDescriptor<Subscription>())

        let unmatchedVideos = try matchOrInsertVideos(backup)
        let settledVideos = mode == .addMissing ? videosWithPlacement() : []
        if mode == .replaceAll {
            try removeVideos(unmatchedVideos, backup, queueEntries, inboxEntries, subscriptions)
        }
        for video in unmatchedVideos where !video.isDeleted && videosByYoutubeId[video.youtubeId] == nil {
            videosByYoutubeId[video.youtubeId] = video
        }

        let queuedVideos = restoreQueue(backup, existing: queueEntries, skipping: settledVideos)
        restoreInbox(backup, existing: inboxEntries, skipping: settledVideos.union(queuedVideos))
        // after the entries: removing one resets `isNew`
        for (video, backupVideo) in matchedVideos {
            update(video, from: backupVideo)
        }

        let restoredSubscriptions = restoreSubscriptions(backup, existing: subscriptions)
        try restoreStacks(backup, restoredSubscriptions, restoredToQueue: queuedVideos)
        try restoreTags(backup, restoredSubscriptions)
        try restoreStatistics(backup)
        try repairQueue()

        if context.hasChanges {
            try context.save()
        }
    }

    // MARK: - Videos

    private mutating func matchOrInsertVideos(_ backup: UnwatchedBackup) throws -> [Video] {
        let existing = Dictionary(grouping: try context.fetch(FetchDescriptor<Video>()), by: \.youtubeId)
        var matched = Set<PersistentIdentifier>()

        for (backupVideo, backupIds) in Self.mergedDuplicateVideos(backup) {
            let model: Video
            if let match = Self.preferredCopy(existing[backupVideo.youtubeId] ?? []) {
                model = match
                matched.insert(match.persistentModelID)
                matchedVideos.append((match, backupVideo))
            } else {
                model = backupVideo.createVideo()
                context.insert(model)
            }
            videosByYoutubeId[backupVideo.youtubeId] = model
            for id in backupIds {
                videosByBackupId[id] = model
            }
        }
        return existing.values.joined().filter { !matched.contains($0.persistentModelID) }
    }

    private static func mergedDuplicateVideos(_ backup: UnwatchedBackup) -> [(video: SendableVideo, ids: [Int])] {
        let legacyWatchDates = Dictionary(grouping: backup.watchEntries, by: \.videoId)
            .compactMapValues { $0.compactMap(\.date).max() }

        var result = [(video: SendableVideo, ids: [Int])]()
        var indices = [String: Int]()
        for var video in backup.videos {
            if let id = video.videoId, let watchedDate = legacyWatchDates[id] {
                video.watchedDate = watchedDate
            }
            let ids = video.videoId.map { [$0] } ?? []
            guard let index = indices[video.youtubeId] else {
                indices[video.youtubeId] = result.count
                result.append((video, ids))
                continue
            }
            result[index].ids += ids
            let first = result[index].video
            result[index].video.watchedDate = [first.watchedDate, video.watchedDate].compactMap { $0 }.max()
            result[index].video.elapsedSeconds = [first.elapsedSeconds, video.elapsedSeconds].compactMap { $0 }.max()
            result[index].video.bookmarkedDate = first.bookmarkedDate ?? video.bookmarkedDate
            result[index].video.deferDate = first.deferDate ?? video.deferDate
        }
        return result
    }

    static func preferredCopy(_ videos: [Video]) -> Video? {
        guard videos.count > 1 else { return videos.first }
        return videos.first { $0.queueEntry != nil }
            ?? videos.first { $0.inboxEntry != nil }
            ?? videos.first { $0.subscription != nil }
            ?? videos.first
    }

    private func videosWithPlacement() -> Set<PersistentIdentifier> {
        Set(matchedVideos.map(\.video).filter {
            $0.queueEntry != nil || $0.inboxEntry != nil || $0.watchedDate != nil
        }.map(\.persistentModelID))
    }

    /// Feed details are refreshed anyway, so they only fill gaps.
    private func update(_ video: Video, from backup: SendableVideo) {
        fill(video, \.url, backup.url)
        fill(video, \.thumbnailUrl, backup.thumbnailUrl)
        fill(video, \.publishedDate, backup.publishedDate)
        fill(video, \.youtubeChannelId, backup.youtubeChannelId)
        fill(video, \.channelTitle, backup.feedTitle)
        fill(video, \.duration, backup.duration)
        fill(video, \.videoDescription, backup.videoDescription)
        fill(video, \.mediaUrl, backup.mediaUrl)
        fill(video, \.isAudioOnly, backup.isAudioOnly)
        fill(video, \.chaptersUrl, backup.chaptersUrl)
        fill(video, \.episodeNumber, backup.episodeNumber)
        fill(video, \.hlsUrl, backup.hlsUrl)
        // decodes to false when it's missing
        if backup.isYtShort == true {
            fill(video, \.isYtShort, true)
        }

        guard mode == .replaceAll else { return }
        set(video, \.watchedDate, backup.watchedDate)
        set(video, \.bookmarkedDate, backup.bookmarkedDate)
        set(video, \.deferDate, backup.deferDate)
        set(video, \.isNew, backup.isNew)
        if (video.elapsedSeconds ?? 0) != (backup.elapsedSeconds ?? 0) {
            video.elapsedSeconds = backup.elapsedSeconds
        }
    }

    /// Stateless videos stay: backups leave out older ones, and iCloud would have to sync all the deletions.
    private func removeVideos(
        _ videos: [Video],
        _ backup: UnwatchedBackup,
        _ queueEntries: [QueueEntry],
        _ inboxEntries: [InboxEntry],
        _ subscriptions: [Subscription]
    ) throws {
        let backupIds = Set(backup.videos.map(\.youtubeId))
        // a backup can name a video in a tag without including the video itself
        let taggedInBackup = Set((backup.tags ?? []).flatMap { ($0.videoIds ?? []) + ($0.excludedVideoIds ?? []) })
        let backupSubKeys = Set(backup.subscriptions.compactMap(\.duplicateKey))
        let removedSubs = Set(subscriptions.filter { sub in
            !Self.isKept(sub, without: backup) && !(sub.duplicateKey.map(backupSubKeys.contains) ?? false)
        }.map(\.persistentModelID))

        var withState = Set(queueEntries.compactMap { $0.video?.persistentModelID })
        withState.formUnion(inboxEntries.compactMap { $0.video?.persistentModelID })
        for tag in try context.fetch(FetchDescriptor<Tag>()) {
            withState.formUnion((tag.videos ?? []).map(\.persistentModelID))
            withState.formUnion((tag.excludedVideos ?? []).map(\.persistentModelID))
        }

        let toDelete = videos.filter { video in
            if backupIds.contains(video.youtubeId) { return true }
            if taggedInBackup.contains(video.youtubeId) { return false }
            return withState.contains(video.persistentModelID)
                || video.watchedDate != nil
                || video.bookmarkedDate != nil
                || video.deferDate != nil
                || (video.elapsedSeconds ?? 0) > 0
                || video.subscription.map { removedSubs.contains($0.persistentModelID) } ?? false
        }
        Log.data.info("restore: removing \(toDelete.count) of \(videos.count) videos missing from the backup")
        CleanupService.deleteVideos(toDelete, save: false, context)
    }

    // MARK: - Queue and inbox

    private func restoreQueue(
        _ backup: UnwatchedBackup,
        existing: [QueueEntry],
        skipping skipped: Set<PersistentIdentifier>
    ) -> Set<PersistentIdentifier> {
        var remaining = Self.entriesByVideo(existing)
        var queued = Set<PersistentIdentifier>()

        for backupEntry in backup.queueEntries {
            guard let video = videosByBackupId[backupEntry.videoId],
                  !skipped.contains(video.persistentModelID),
                  queued.insert(video.persistentModelID).inserted else {
                continue
            }
            if let entry = Self.takeEntry(of: video, from: &remaining, preferring: video.queueEntry) {
                set(entry, \.order, backupEntry.order)
            } else {
                let entry = QueueEntry(video: video, order: backupEntry.order)
                context.insert(entry)
                video.queueEntry = entry
            }
        }

        if mode == .replaceAll {
            for entry in remaining.values.joined() where !entry.isDeleted {
                VideoService.deleteQueueEntry(entry, markCleared: false, modelContext: context)
            }
        }
        return queued
    }

    private func restoreInbox(
        _ backup: UnwatchedBackup,
        existing: [InboxEntry],
        skipping skipped: Set<PersistentIdentifier>
    ) {
        var remaining = Self.entriesByVideo(existing)
        var handled = skipped

        for backupEntry in backup.inboxEntries {
            guard let video = videosByBackupId[backupEntry.videoId],
                  handled.insert(video.persistentModelID).inserted,
                  Self.takeEntry(of: video, from: &remaining, preferring: video.inboxEntry) == nil else {
                continue
            }
            let entry = InboxEntry(video)
            context.insert(entry)
            video.inboxEntry = entry
        }

        guard mode == .replaceAll else { return }
        for entry in remaining.values.joined() where !entry.isDeleted {
            VideoService.deleteInboxEntry(entry, markCleared: false, modelContext: context)
        }
    }

    private static func entriesByVideo<T: PersistentModel & HasVideo>(
        _ entries: [T]
    ) -> [PersistentIdentifier?: [T]] {
        Dictionary(grouping: entries.filter { !$0.isDeleted }) { $0.video?.persistentModelID }
    }

    private static func takeEntry<T: PersistentModel & HasVideo>(
        of video: Video,
        from remaining: inout [PersistentIdentifier?: [T]],
        preferring preferred: T?
    ) -> T? {
        guard var entries = remaining[video.persistentModelID], !entries.isEmpty else { return nil }
        let index = entries.firstIndex { $0.persistentModelID == preferred?.persistentModelID } ?? 0
        let entry = entries.remove(at: index)
        remaining[video.persistentModelID] = entries
        return entry
    }

    private func repairQueue() throws {
        let queue = try context.fetch(FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)]))
        if !QueueOrder.isValid(queue.map(\.order)) {
            QueueInsertionService.renumber(queue, modelContext: context)
        }
        QueueStackService.repair(modelContext: context)
    }

    // MARK: - Writing

    /// Assigning an equal value still marks the row as changed, and iCloud uploads it.
    func set<Model: AnyObject, Value: Equatable>(
        _ model: Model,
        _ keyPath: ReferenceWritableKeyPath<Model, Value>,
        _ value: Value
    ) {
        if model[keyPath: keyPath] != value {
            model[keyPath: keyPath] = value
        }
    }

    func fill<Model: AnyObject, Value>(
        _ model: Model,
        _ keyPath: ReferenceWritableKeyPath<Model, Value?>,
        _ value: Value?
    ) {
        if let value, model[keyPath: keyPath] == nil {
            model[keyPath: keyPath] = value
        }
    }
}
