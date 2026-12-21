//
//  VideoService.swift
//  UnwatchedShared
//

import SwiftData
import OSLog

public struct VideoService {
    public static func setVideoWatched(_ video: Video, watched: Bool = true, modelContext: ModelContext) {
        if watched {
            // unmarking takes the count off `watchedDate`'s day, so it moves only with a count
            if video.watchedDate.map({ Date.now.timeIntervalSince($0) >= Const.rewatchCountInterval }) ?? true {
                WatchTimeEntry.recordFinished(video, on: .now, in: modelContext)
                video.watchedDate = .now
            }
            clearEntries(
                from: video,
                modelContext: modelContext
            )
            // even with no entry to clear
            video.clearedDate = .now
        } else {
            if let watchedDate = video.watchedDate {
                WatchTimeEntry.recordFinished(video, on: watchedDate, adding: -1, in: modelContext)
            }
            video.watchedDate = nil
        }
        try? modelContext.save()
        syncPodcastDownloads(for: video)
    }

    /// Nudges the download window after a change that can move an episode in or out of it.
    static func syncPodcastDownloads(for video: Video?) {
        guard video?.mediaUrl != nil else { return }
        Task { @MainActor in
            PodcastDownloadManager.shared.scheduleSync()
        }
    }

    public static func clearEntries(from video: Video,
                                    except model: (any PersistentModel.Type)? = nil,
                                    modelContext: ModelContext,
                                    save: Bool = true) {
        if model != InboxEntry.self, let inboxEntry = video.inboxEntry {
            deleteInboxEntry(inboxEntry, modelContext: modelContext)
        }
        if model != QueueEntry.self, let queueEntry = video.queueEntry {
            deleteQueueEntry(queueEntry, modelContext: modelContext)
        }
        if save {
            try? modelContext.save()
        }
    }

    /// Removing an entry leaves the others' `order` alone — see `QueueOrder`, they only have to stay
    /// in the right sequence relative to each other, not be contiguous.
    /// - Parameter markCleared: see `deleteInboxEntry`.
    public static func deleteQueueEntry(
        _ queueEntry: QueueEntry,
        markCleared: Bool = true,
        modelContext: ModelContext
    ) {
        guard let queueEntry = modelContext.resolvedModel(queueEntry) else {
            return
        }
        let video = queueEntry.video.flatMap { modelContext.resolvedModel($0) }
        if let video {
            if video.isNew {
                video.isNew = false
            }
            if markCleared {
                video.clearedDate = .now
            }
        }
        let stack = queueEntry.stack
        modelContext.delete(queueEntry)
        if let stack {
            QueueStackService.deleteIfEmpty(stack, modelContext: modelContext)
        }
        syncPodcastDownloads(for: video)
    }

    /// - Parameter markCleared: `false` when the video stays in a list, e.g. moving between lists or a dedupe merge.
    public static func deleteInboxEntry(
        _ entry: InboxEntry,
        markCleared: Bool = true,
        modelContext: ModelContext
    ) {
        guard let entry = modelContext.resolvedModel(entry) else {
            return
        }
        let videoExists = entry.video.map { modelContext.resolvedModel($0) != nil } ?? true
        removeInboxEntry(entry, videoExists: videoExists, updateVideo: true, markCleared: markCleared, modelContext)
    }

    /// `deleteInboxEntry` for many fetched entries, with one query to find their videos that still exist.
    public static func deleteInboxEntries(
        _ entries: [InboxEntry],
        updateVideos: Bool = true,
        modelContext: ModelContext
    ) {
        let existing = try? Set(modelContext.fetchIdentifiers(
            FetchDescriptor<Video>(predicate: #Predicate { $0.inboxEntry != nil })
        ))
        for entry in entries {
            let videoExists = entry.video.map { video in
                existing?.contains(video.persistentModelID) ?? (modelContext.resolvedModel(video) != nil)
            } ?? true
            removeInboxEntry(entry, videoExists: videoExists, updateVideo: updateVideos, markCleared: true, modelContext)
        }
    }

    private static func removeInboxEntry(
        _ entry: InboxEntry,
        videoExists: Bool,
        updateVideo: Bool,
        markCleared: Bool,
        _ modelContext: ModelContext
    ) {
        guard videoExists else {
            deleteDanglingInboxEntry(entry, modelContext: modelContext)
            return
        }
        if updateVideo, let video = entry.video {
            video.isNew = false
            if markCleared {
                video.clearedDate = .now
            }
        }
        modelContext.delete(entry)
    }

    /// Deleting it in-context would nil the missing video's `inboxEntry` on save, which traps.
    private static func deleteDanglingInboxEntry(_ entry: InboxEntry, modelContext: ModelContext) {
        let entryId = entry.persistentModelID
        do {
            try modelContext.delete(model: InboxEntry.self, where: #Predicate { $0.persistentModelID == entryId })
        } catch {
            Log.data.error("deleteDanglingInboxEntry: \(error)")
        }
    }

}
