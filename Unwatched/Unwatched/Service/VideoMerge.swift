//
//  VideoMerge.swift
//  Unwatched
//

import SwiftData
import UnwatchedShared

/// Folds a duplicate row's state into the copy that stays, before the duplicate is deleted.
/// Children are recreated, not moved: an iCloud import cascades them away with the duplicate.
struct VideoMerge {
    let modelContext: ModelContext
    private(set) var removedInboxEntries = 0
    private(set) var removedQueueEntries = 0

    mutating func merge(from duplicate: Video, into keeper: Video) {
        if keeper.subscription == nil, let subscription = duplicate.subscription {
            keeper.subscription = subscription
        }
        if keeper.youtubeChannelId == nil, let youtubeChannelId = duplicate.youtubeChannelId {
            keeper.youtubeChannelId = youtubeChannelId
        }
        if keeper.channelTitle == nil, let channelTitle = duplicate.channelTitle {
            keeper.channelTitle = channelTitle
        }
        if let duplicateWatchedDate = duplicate.watchedDate,
           duplicateWatchedDate > (keeper.watchedDate ?? .distantPast) {
            keeper.watchedDate = duplicateWatchedDate
        }
        if (duplicate.elapsedSeconds ?? 0) > (keeper.elapsedSeconds ?? 0) {
            keeper.elapsedSeconds = duplicate.elapsedSeconds
        }
        if keeper.bookmarkedDate == nil, let bookmarkedDate = duplicate.bookmarkedDate {
            keeper.bookmarkedDate = bookmarkedDate
        }
        if keeper.deferDate == nil, let deferDate = duplicate.deferDate {
            keeper.deferDate = deferDate
        }
        // the later clear wins
        if let clearedDate = duplicate.clearedDate,
           clearedDate > (keeper.clearedDate ?? .distantPast) {
            keeper.clearedDate = clearedDate
        }
        // a chapter edit like the rows below, it just has no row of its own
        if keeper.keepIntro == nil, let keepIntro = duplicate.keepIntro {
            keeper.keepIntro = keepIntro
        }
        if keeper.keepOutro == nil, let keepOutro = duplicate.keepOutro {
            keeper.keepOutro = keepOutro
        }
        moveEntries(from: duplicate, to: keeper)
        moveChapters(from: duplicate, to: keeper)
        Self.moveTags(from: duplicate, to: keeper, \.tags)
        Self.moveTags(from: duplicate, to: keeper, \.excludedFromTags)
    }

    /// A device's tags arrive on its own copy of the row, which the dedupe deletes.
    static func moveTags<T: PersistentModel>(
        from duplicate: T,
        to keeper: T,
        _ tags: ReferenceWritableKeyPath<T, [Tag]?>
    ) {
        let existing = Set((keeper[keyPath: tags] ?? []).map(\.persistentModelID))
        let missing = (duplicate[keyPath: tags] ?? []).filter { !existing.contains($0.persistentModelID) }
        guard !missing.isEmpty else { return }
        keeper[keyPath: tags] = (keeper[keyPath: tags] ?? []) + missing
    }

    /// Stored chapters are edits, and a device's edits arrive attached to its own copy of the video —
    /// which `deleteVideo` would take them down with. The keeper's own win unless only the duplicate's were edited.
    private func moveChapters(from duplicate: Video, to keeper: Video) {
        let chapters = duplicate.storedChapters
        let isEdit = duplicate.chapterSet?.isEdited ?? false
        let hasOnlyEdit = isEdit && keeper.chapterSet?.isEdited != true
        guard !chapters.isEmpty, hasOnlyEdit || keeper.storedChapters.isEmpty else { return }

        keeper.storeChapters(own: chapters, isEdit: isEdit)
        CleanupService.deleteMergedChapters(from: keeper)
        ChapterService.invalidateDerivedChapters(youtubeId: keeper.youtubeId)
    }

    /// A clear on either copy (merged into `keeper.clearedDate`) drops every entry;
    /// otherwise the queue wins over the inbox, whichever copy holds it.
    private mutating func moveEntries(from duplicate: Video, to keeper: Video) {
        if keeper.clearedDate != nil {
            if let queueEntry = keeper.queueEntry {
                VideoService.deleteQueueEntry(queueEntry, markCleared: false, modelContext: modelContext)
                removedQueueEntries += 1
            }
            if let inboxEntry = keeper.inboxEntry {
                VideoService.deleteInboxEntry(inboxEntry, markCleared: false, modelContext: modelContext)
                removedInboxEntries += 1
            }
            return
        }
        if let queueEntry = duplicate.queueEntry {
            if let keeperQueueEntry = keeper.queueEntry {
                if queueEntry.order < keeperQueueEntry.order {
                    keeperQueueEntry.order = queueEntry.order
                }
            } else {
                if let inboxEntry = keeper.inboxEntry {
                    VideoService.deleteInboxEntry(inboxEntry, markCleared: false, modelContext: modelContext)
                    removedInboxEntries += 1
                }
                let copy = QueueEntry(video: keeper, order: queueEntry.order)
                modelContext.insert(copy)
                keeper.queueEntry = copy
            }
        }
        if duplicate.inboxEntry != nil,
           keeper.inboxEntry == nil,
           keeper.queueEntry == nil {
            let copy = InboxEntry(keeper)
            modelContext.insert(copy)
            keeper.inboxEntry = copy
        }
    }
}
