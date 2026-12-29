//
//  CleanupService.swift
//  Unwatched
//

import SwiftData
import SwiftUI
import OSLog
import UnwatchedShared

struct CleanupService {
    static func clearOldInboxEntries(keep: Int, _ modelContext: ModelContext) -> Int? {
        Log.data.info("removeOldInboxEntries")
        let fetch = FetchDescriptor<InboxEntry>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        guard let entries = try? modelContext.fetch(fetch) else {
            Log.data.warning("No inbox entries to cleanup")
            return nil
        }

        if entries.count <= keep {
            Log.data.warning("No inbox entries to remove, only \(entries.count) found")
            return nil
        }

        let removableEntries = Array(entries.dropFirst(keep))
        let removedEntryCount = removableEntries.count
        VideoService.deleteInboxEntries(removableEntries, updateVideos: false, modelContext: modelContext)
        Log.data.info("removeOldInboxEntries: \(removedEntryCount)")

        try? modelContext.save()
        return removedEntryCount
    }

    static func cleanupDuplicatesAndInboxDate(
        quickCheck: Bool = false,
        videoOnly: Bool = true
    ) -> Task<
        RemovedDuplicatesInfo,
        Never
    > {
        Log.data.info("cleanupDuplicatesAndInboxDate")
        return Task.detached {
            let repo = CleanupActor()
            let info = await repo.removeDuplicates(
                quickCheck: quickCheck,
                videoOnly: videoOnly
            )
            await repo.cleanupInboxEntryDates()
            await repo.repairQueueOrder()
            return info
        }
    }

    /// Deletes all inbox and queue entries for the given video ID (in rare case of duplicate entries that both link
    /// the same video, happens sometimes with deferred videos).
    static func cleanupAllEntries(_ videoId: String, _ modelContext: ModelContext) {
        let fetchInbox = FetchDescriptor<InboxEntry>(
            predicate: #Predicate { $0.video?.youtubeId == videoId }
        )
        if let inboxEntries = try? modelContext.fetch(fetchInbox) {
            for entry in inboxEntries {
                modelContext.delete(entry)
            }
        }
        let fetchQueue = FetchDescriptor<QueueEntry>(
            predicate: #Predicate { $0.video?.youtubeId == videoId }
        )
        if let queueEntries = try? modelContext.fetch(fetchQueue) {
            for entry in queueEntries {
                modelContext.delete(entry)
            }
        }
    }

    /// Deletes video and all relationships (workaround; can be removed if .cascade delete rule works properly)
    static func deleteVideo(_ video: Video, deleteAll: Bool = false, _ modelContext: ModelContext) {
        deleteVideos([video], deleteAll: deleteAll, modelContext)
    }

    static func deleteVideos(
        _ videos: [Video],
        deleteAll: Bool = false,
        save: Bool = true,
        _ modelContext: ModelContext
    ) {
        let outdated = videosListingDeletedRows(videos, modelContext)
        if !outdated.isEmpty {
            deleteInNewContext(outdated, deleteAll: deleteAll, savingFirst: modelContext)
        }
        let videos = outdated.isEmpty ? videos : videos.filter { !outdated.contains($0) }
        guard !videos.isEmpty else { return }
        let youtubeIds = Set(videos.map { stageDelete($0, deleteAll: deleteAll, modelContext) })
        if save {
            do {
                try modelContext.save()
            } catch {
                Log.data.error("deleteVideos: save failed for \(videos.count) videos: \(error)")
                return
            }
        }
        cancelNotifications(for: youtubeIds)
    }

    /// Another device can have deleted chapter rows this context still lists. Deleting such a video here traps.
    private static func videosListingDeletedRows(_ videos: [Video], _ modelContext: ModelContext) -> [Video] {
        let withRows = videos.filter(\.hasChapterRows)
        guard !withRows.isEmpty,
              let ids = try? modelContext.fetchIdentifiers(FetchDescriptor<Chapter>()) else { return [] }
        let existing = Set(ids)
        return withRows.filter { video in
            ((video.chapters ?? []) + (video.mergedChapters ?? [])).contains {
                // a row that was never saved has no store yet
                $0.persistentModelID.storeIdentifier != nil && !$0.isDeleted && !existing.contains($0.persistentModelID)
            }
        }
    }

    private static func deleteInNewContext(_ videos: [Video], deleteAll: Bool, savingFirst modelContext: ModelContext) {
        let context = DataProvider.newContext()
        do {
            // what was merged from these videos must not be lost if deleting them is all that gets saved
            try modelContext.save()
            let models: [Video] = videos.compactMap { context.existingModel(for: $0.persistentModelID) }
            let youtubeIds = Set(models.map { stageDelete($0, deleteAll: deleteAll, context) })
            try context.save()
            cancelNotifications(for: youtubeIds)
        } catch {
            Log.data.error("deleteInNewContext: failed for \(videos.count) videos: \(error)")
        }
    }

    private static func stageDelete(
        _ video: Video,
        deleteAll: Bool,
        _ modelContext: ModelContext
    ) -> String {
        if let entry = video.inboxEntry {
            modelContext.delete(entry)
        }
        if let entry = video.queueEntry {
            modelContext.delete(entry)
        }
        if deleteAll {
            cleanupAllEntries(video.youtubeId, modelContext)
        }

        let chaptersToDelete = (video.chapters ?? []) + (video.mergedChapters ?? [])
        for chapterSet in video.chapterSets ?? [] {
            modelContext.delete(chapterSet)
        }
        video.chapters = []
        video.mergedChapters = []
        for chapter in chaptersToDelete {
            modelContext.delete(chapter)
        }

        let youtubeId = video.youtubeId
        modelContext.delete(video)
        return youtubeId
    }

    private static func cancelNotifications(for youtubeIds: Set<String>) {
        #if os(iOS) || os(visionOS)
        Task {
            await NotificationManager.cancelNotifications(forVideos: youtubeIds)
        }
        #endif
    }

    /// Drops the SponsorBlock merge, which is derived from the video's own chapters and stops describing
    /// the video as soon as those change.
    static func deleteMergedChapters(from video: Video) {
        video.storeChapters(merged: [])
        video.sponserBlockUpdateDate = nil
    }

    /// Runs the due auto-delete jobs one after another, so they don't fetch the same videos at once
    /// for no benefit.
    static func runScheduledCleanup(
        deleteWatchedOlderThan watchedDays: Int?,
        deleteOrphanedOlderThan orphanedDays: Int?,
        inboxLimit: Int?,
        deleteStatelessPodcastEpisodes: Bool = false,
        protecting protectedId: PersistentIdentifier? = nil
    ) {
        if watchedDays == nil && orphanedDays == nil && inboxLimit == nil
            && !deleteStatelessPodcastEpisodes {
            return
        }
        Task.detached {
            let hold = SuspensionGuard("cleanup")
            defer { hold.end() }
            let actor = CleanupActor()
            if let watchedDays {
                await actor.deleteOldWatchedVideos(olderThan: watchedDays)
            }
            if let orphanedDays {
                await actor.deleteOrphanedVideos(olderThan: orphanedDays)
            }
            if let inboxLimit {
                _ = await actor.clearOldInboxEntries(keep: inboxLimit)
            }
            if deleteStatelessPodcastEpisodes {
                await actor.deleteStatelessPodcastEpisodes(protecting: protectedId)
            }
        }
    }

    static func deleteEverything(except model: (any PersistentModel.Type)? = nil) async {
        let context = DataProvider.newContext()
        do {
            if model != QueueEntry.self {
                try context.delete(model: QueueEntry.self)
                try context.delete(model: QueueStack.self)
            }
            if model != InboxEntry.self {
                try context.delete(model: InboxEntry.self)
            }
            if model != Subscription.self {
                try context.delete(model: Subscription.self)
            }
            if model != Video.self {
                try context.delete(model: Chapter.self)
                try context.delete(model: ChapterSet.self)
            }
            if model != Video.self {
                try context.delete(model: Video.self)
            }
            if model != WatchTimeEntry.self {
                try context.delete(model: WatchTimeEntry.self)
                try context.delete(model: WatchTimeMonth.self)
            }
            if model != Tag.self {
                try context.delete(model: Tag.self)
            }
            try context.save()
        } catch {
            Log.data.error("Failed to delete everything")
        }

        await PodcastDownloadManager.shared.deleteAllDownloads()
        PodcastEpisodeCache.deleteAll()
        await SubscriptionVideoCache.shared.deleteAll()
        _ = ImageService.deleteAllImages()
        _ = TranscriptService.deleteCache()
        _ = ChapterService.deleteAllDerivedChapters()
    }
}

actor CleanupActor: SharedContextActor {
    var duplicateInfo = RemovedDuplicatesInfo()

    func cleanupInboxEntryDates() {
        let fetch = FetchDescriptor<InboxEntry>(predicate: #Predicate { $0.date == nil })
        guard let entries = try? modelContext.fetch(fetch) else {
            Log.data.info("No inbox entries to cleanup dates")
            return
        }
        for entry in entries {
            if let publishedDate = entry.video?.publishedDate {
                entry.date = publishedDate
            }
        }
        try? modelContext.save()
    }

    func removeDuplicates(
        quickCheck: Bool = false,
        videoOnly: Bool = true
    ) -> RemovedDuplicatesInfo {
        duplicateInfo = RemovedDuplicatesInfo()

        removeSubscriptionDuplicates()
        if quickCheck && duplicateInfo.countSubscriptions == 0 && !hasDuplicateRecentVideosOrEntries() {
            Log.data.info("No recent duplicates, skipping cleanup")
            return duplicateInfo
        }
        Log.data.info("removing duplicates now, \(videoOnly ? "only videos" : "all")")

        if !videoOnly {
            removeEmptySubscriptions()
            removeEmptyChapters()
            removeDuplicateChapterSets()
            removeEmptyInboxEntries()
            removeEmptyQueueEntries()
            removeDuplicateQueueEntries()
            removeDuplicateWatchTimeEntries()
        }
        removeVideoDuplicatesAndEntries()
        try? modelContext.save()

        return duplicateInfo
    }

    private func hasDuplicateRecentVideosOrEntries() -> Bool {
        let sort = SortDescriptor<Video>(\.publishedDate, order: .reverse)
        var fetch = FetchDescriptor<Video>(sortBy: [sort])
        fetch.fetchLimit = Const.recentVideoDedupeCheck
        guard let videos = try? modelContext.fetch(fetch) else {
            return false
        }
        var seenIds = Set<String>()
        for video in videos {
            if seenIds.contains(video.youtubeId)
                || (video.inboxEntry != nil && video.queueEntry != nil) {
                return true
            }
            seenIds.insert(video.youtubeId)
        }
        return false
    }

    func getDuplicates<T: Equatable>(from items: [T],
                                     keySelector: (T) -> AnyHashable,
                                     sort: (([T]) -> [T])? = nil) -> [T] {
        var removableDuplicates: [T] = []
        let grouped = Dictionary(grouping: items, by: keySelector)
        for (_, group) in grouped where group.count > 1 {
            var sortedGroup = group
            if let sort = sort {
                sortedGroup = sort(group)
            }
            let keeper = sortedGroup.first
            let removableItems = sortedGroup.filter { $0 != keeper }
            removableDuplicates.append(contentsOf: removableItems)
        }
        return removableDuplicates
    }

    // MARK: Entries
    func removeEmptyQueueEntries() {
        let fetch = FetchDescriptor<QueueEntry>(predicate: #Predicate { $0.video == nil })
        if let entries = try? modelContext.fetch(fetch) {
            duplicateInfo.countQueueEntries = entries.count
            for entry in entries {
                modelContext.delete(entry)
            }
        }
    }

    func removeDuplicateQueueEntries() {
        let fetch = FetchDescriptor<QueueEntry>()
        guard let entries = try? modelContext.fetch(fetch) else {
            return
        }

        let duplicates = getDuplicates(from: entries, keySelector: {
            $0.video?.youtubeId ?? UUID().uuidString
        }, sort: sortQueueEntries)

        duplicateInfo.countQueueEntries += duplicates.count
        for duplicate in duplicates {
            modelContext.delete(duplicate)
        }
    }

    func sortQueueEntries(_ entries: [QueueEntry]) -> [QueueEntry] {
        let video = entries.first?.video
        let trueEntry = video?.queueEntry
        if let trueEntry {
            return entries.sorted { entry0, _ in
                if entry0 == trueEntry {
                    return true
                }
                return false
            }
        } else {
            return entries.sorted { $0.order < $1.order }
        }
    }

    func removeEmptyInboxEntries() {
        let fetch = FetchDescriptor<InboxEntry>(predicate: #Predicate { $0.video == nil })
        if let entries = try? modelContext.fetch(fetch) {
            duplicateInfo.countInboxEntries = entries.count
            for entry in entries {
                modelContext.delete(entry)
            }
        }
    }

    /// Spaces the queue back out if two entries ended up sharing an `order`, which leaves their
    /// relative position down to whatever the sort does with a tie. Merging duplicates can do it,
    /// and so can two devices inserting into the same gap before syncing.
    func repairQueueOrder() {
        let fetch = FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)])
        if let queue = try? modelContext.fetch(fetch), !QueueOrder.isValid(queue.map(\.order)) {
            Log.data.info("repairQueueOrder: \(queue.count) entries")
            QueueInsertionService.renumber(queue, modelContext: modelContext)
        }
        QueueStackService.repair(modelContext: modelContext)
        if modelContext.hasChanges {
            try? modelContext.save()
        }
    }

    func removeEmptyChapters() {
        let fetch = FetchDescriptor<Chapter>()
        if var chapters = try? modelContext.fetch(fetch) {
            chapters = chapters.filter({ $0.video == nil && $0.mergedChapterVideo == nil })
            for chapter in chapters {
                modelContext.delete(chapter)
            }
            duplicateInfo.countChapters += chapters.count
        }
    }

    // MARK: Subscription
    func removeSubscriptionDuplicates() {
        let fetch = FetchDescriptor<Subscription>()
        guard let subs = try? modelContext.fetch(fetch) else {
            return
        }
        // grouped, not `getDuplicates`, so each duplicate is paired with its keeper
        let grouped = Dictionary(grouping: subs) {
            $0.duplicateKey ?? "id:\($0.persistentModelID.hashValue)"
        }
        var removedCount = 0
        for (_, group) in grouped where group.count > 1 {
            let sortedGroup = sortSubscriptions(group)
            guard let keeper = sortedGroup.first else {
                continue
            }
            for duplicate in sortedGroup.dropFirst() {
                VideoMerge.moveTags(from: duplicate, to: keeper, \.tags)
                for video in duplicate.videos ?? [] {
                    video.subscription = keeper
                }
                for stack in duplicate.queueStacks ?? [] {
                    stack.subscription = keeper
                }
                modelContext.delete(duplicate)
                removedCount += 1
            }
        }
        duplicateInfo.countSubscriptions = removedCount
    }

    func removeEmptySubscriptions() {
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { $0.isArchived })
        if var subs = try? modelContext.fetch(fetch) {
            subs = subs.filter({ $0.videos?.isEmpty ?? true && !$0.isFillingStack })
            for sub in subs {
                modelContext.delete(sub)
            }
            duplicateInfo.countSubscriptions += subs.count
        }
    }

    func sortSubscriptions(_ subs: [Subscription]) -> [Subscription] {
        let now = Date.now
        return subs
            .map { (videoCount: $0.videos?.count ?? 0,
                    subscribedDate: $0.subscribedDate ?? now,
                    isArchived: $0.isArchived,
                    sub: $0) }
            .sorted { key0, key1 in
                if key0.videoCount != key1.videoCount {
                    return key0.videoCount > key1.videoCount
                }
                if key0.subscribedDate != key1.subscribedDate {
                    return key0.subscribedDate > key1.subscribedDate
                }
                return key1.isArchived && !key0.isArchived
            }
            .map(\.sub)
    }

    // MARK: Videos
    func removeVideoDuplicatesAndEntries() {
        let fetch = FetchDescriptor<Video>()
        guard let videos = try? modelContext.fetch(fetch) else {
            return
        }
        removeMultipleEntries(from: videos)

        // keyed by youtubeId: the same video can be stored under different urls
        let grouped = Dictionary(grouping: videos, by: \.youtubeId)
        var removedCount = 0
        for (_, group) in grouped where group.count > 1 {
            let sortedGroup = sortVideos(group)
            guard let keeper = sortedGroup.first else {
                continue
            }
            for duplicate in sortedGroup.dropFirst() {
                mergeVideoState(from: duplicate, into: keeper)
                CleanupService.deleteVideo(duplicate, modelContext)
                removedCount += 1
            }
        }
        duplicateInfo.countVideos = removedCount
    }

    /// Removes inbox entry for videos that have both an inbox and queue entry, which should never be the case.
    func removeMultipleEntries(from videos: [Video]) {
        var count = 0
        for video in videos where video.inboxEntry != nil && video.queueEntry != nil {
            if let inboxEntry = video.inboxEntry {
                VideoService.deleteInboxEntry(
                    inboxEntry, markCleared: false, modelContext: modelContext
                )
                count += 1
            }
        }
        duplicateInfo.countInboxEntries += count
    }

    func sortVideos(_ videos: [Video]) -> [Video] {
        videos
            .map(VideoSortKey.init)
            .sorted(by: VideoSortKey.precedes)
            .map(\.video)
    }

    func clearOldInboxEntries(keep: Int) -> Int? {
        CleanupService.clearOldInboxEntries(keep: keep, modelContext)
    }

    func deleteOldWatchedVideos(olderThan days: Int) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let fetch = FetchDescriptor<Video>(predicate: #Predicate { $0.watchedDate != nil })
        guard let videos = try? modelContext.fetch(fetch) else { return }
        let protectedIds = recentActiveSubscriptionVideoIds()
        let toDelete = videos.filter {
            ($0.watchedDate ?? .distantFuture) < cutoff
                && $0.bookmarkedDate == nil
                && $0.inboxEntry == nil
                && $0.queueEntry == nil
                && !protectedIds.contains($0.persistentModelID)
        }
        CleanupService.deleteVideos(toDelete, modelContext)
        Log.data.info("deleteOldWatchedVideos: deleted \(toDelete.count) videos older than \(days) days")
    }

    func deleteOrphanedVideos(olderThan days: Int) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let fetch = FetchDescriptor<Video>(predicate: #Predicate {
            $0.watchedDate == nil && $0.bookmarkedDate == nil
        })
        guard let videos = try? modelContext.fetch(fetch) else { return }
        let protectedIds = recentActiveSubscriptionVideoIds()
        let toDelete = videos.filter {
            $0.inboxEntry == nil
                && $0.queueEntry == nil
                && $0.deferDate == nil
                && ($0.createdDate ?? .distantFuture) < cutoff
                && !protectedIds.contains($0.persistentModelID)
        }
        CleanupService.deleteVideos(toDelete, modelContext)
        Log.data.info("deleteOrphanedVideos: deleted \(toDelete.count) videos older than \(days) days")
    }

    /// Returns the persistent IDs of the N most recent videos per active subscription.
    /// Those videos should not be deleted since they'd just reappear on the next sync.
    private func recentActiveSubscriptionVideoIds(keep count: Int = 15) -> Set<PersistentIdentifier> {
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { !$0.isArchived })
        guard let subs = try? modelContext.fetch(fetch) else { return [] }
        var ids = Set<PersistentIdentifier>()
        for sub in subs {
            let subId = sub.persistentModelID
            var recentFetch = FetchDescriptor<Video>(
                predicate: #Predicate { $0.subscription?.persistentModelID == subId },
                sortBy: [SortDescriptor(\.publishedDate, order: .reverse)]
            )
            recentFetch.fetchLimit = count
            guard let recent = try? modelContext.fetch(recentFetch) else { continue }
            for video in recent {
                ids.insert(video.persistentModelID)
            }
        }
        return ids
    }

    // MARK: WatchTime
    func removeDuplicateWatchTimeEntries() {
        let fetch = FetchDescriptor<WatchTimeEntry>()
        guard let entries = try? modelContext.fetch(fetch) else {
            return
        }

        let key: (WatchTimeEntry) -> String = { $0.channelId + "|" + String($0.date.timeIntervalSinceReferenceDate) }
        for group in Dictionary(grouping: entries, by: key).values where group.count > 1 {
            let finished = group.map(\.finishedCount).max() ?? 0
            for entry in group where entry.finishedCount != finished {
                entry.finishedCount = finished
            }
        }
        let duplicates = getDuplicates(from: entries, keySelector: key, sort: sortWatchTimeEntries)

        duplicateInfo.countWatchTimeEntries = duplicates.count
        for duplicate in duplicates {
            modelContext.delete(duplicate)
        }
    }

    func sortWatchTimeEntries(_ entries: [WatchTimeEntry]) -> [WatchTimeEntry] {
        entries.sorted { $0.watchTime > $1.watchTime }
    }
}

// MARK: Podcasts
extension CleanupActor {
    /// Drops podcast episode rows the user no longer has any state on; the episode itself stays in
    /// `PodcastEpisodeCache`. Unlike `deleteOrphanedVideos` nothing is protected per subscription,
    /// only the age gate: recreating a row costs a delete and an insert on every device.
    func deleteStatelessPodcastEpisodes(
        olderThan days: Int = Const.podcastStatelessRowGraceDays,
        protecting protectedId: PersistentIdentifier? = nil
    ) {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        // typed nil: three bare `== nil` clauses time out the type-checker on visionOS
        let noDate: Date? = nil
        let fetch = FetchDescriptor<Video>(predicate: #Predicate {
            $0.mediaUrl != nil && $0.watchedDate == noDate && $0.bookmarkedDate == noDate
        })
        guard let videos = try? modelContext.fetch(fetch) else { return }
        let downloaded = PodcastDownloadStore.downloadedIds()
        let toDelete = videos.filter {
            ($0.createdDate ?? .distantFuture) < cutoff
                && isStateless($0, downloaded: downloaded)
                && $0.persistentModelID != protectedId
        }
        guard !toDelete.isEmpty else { return }
        CleanupService.deleteVideos(toDelete, modelContext)
        Log.data.info("deleteStatelessPodcastEpisodes: deleted \(toDelete.count) rows")
    }

    private func isStateless(_ video: Video, downloaded: Set<String>) -> Bool {
        guard video.inboxEntry == nil, video.queueEntry == nil else { return false }
        guard video.deferDate == nil, !downloaded.contains(video.youtubeId) else { return false }
        guard video.keepIntro == nil, video.keepOutro == nil else { return false }
        guard (video.elapsedSeconds ?? 0) <= 0 else { return false }
        guard !video.hasStoredChapters else { return false }
        return video.tags?.isEmpty ?? true
    }
}

extension CleanupActor {
    func mergeVideoState(from duplicate: Video, into keeper: Video) {
        var merge = VideoMerge(modelContext: modelContext)
        merge.merge(from: duplicate, into: keeper)
        duplicateInfo.countInboxEntries += merge.removedInboxEntries
        duplicateInfo.countQueueEntries += merge.removedQueueEntries
    }
}

/// Every property `sortVideos` orders by, read once up front so the comparator never touches the
/// models — a row can be deleted partway through the sort.
private struct VideoSortKey {
    let video: Video
    let hasSubscription: Bool
    let isWatched: Bool
    let elapsedSeconds: Double
    let isNew: Bool
    let queueOrder: Int
    let hasInboxEntry: Bool

    init(_ video: Video) {
        self.video = video
        hasSubscription = video.subscription != nil
        isWatched = video.watchedDate != nil
        elapsedSeconds = video.elapsedSeconds ?? 0
        isNew = video.isNew
        queueOrder = video.queueEntry?.order ?? Int.max
        hasInboxEntry = video.inboxEntry != nil
    }

    /// Ranks the video most worth keeping first, so `removeVideoDuplicatesAndEntries` can drop the rest.
    static func precedes(_ key0: VideoSortKey, _ key1: VideoSortKey) -> Bool {
        if key0.hasSubscription != key1.hasSubscription {
            return key0.hasSubscription
        }
        if key0.isWatched != key1.isWatched {
            return key0.isWatched
        }
        if key0.elapsedSeconds != key1.elapsedSeconds {
            return key0.elapsedSeconds > key1.elapsedSeconds
        }
        if key0.isNew != key1.isNew {
            return key1.isNew
        }
        if key0.queueOrder != key1.queueOrder {
            return key0.queueOrder < key1.queueOrder
        }
        if key0.hasInboxEntry != key1.hasInboxEntry {
            return key0.hasInboxEntry
        }
        return false
    }
}

struct RemovedDuplicatesInfo {
    var countVideos: Int = 0
    var countQueueEntries: Int = 0
    var countInboxEntries: Int = 0
    var countSubscriptions: Int = 0
    var countChapters: Int = 0
    var countWatchTimeEntries: Int = 0
}
