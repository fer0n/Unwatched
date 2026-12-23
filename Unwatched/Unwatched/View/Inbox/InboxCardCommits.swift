//
//  InboxCardCommits.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

/// What the swipes of the inbox card stack meant, written once their cards have landed
///
/// Filing a video renumbers the queue and saves, and the save makes the inbox query refetch — done
/// in the frame a card is let go, that work lands on exactly the frames its flight needs.
@Observable
@MainActor
final class InboxCardCommits {
    /// Videos that were skipped rather than filed, in the order they were: they stay in the
    /// inbox and come back at the end of the stack
    private(set) var skippedIds = [String]()

    private var pending = [Commit]()

    /// Swiped but not written yet, holds back their duplicate rows too
    var filingIds: Set<String> {
        Set(pending.lazy.filter { $0.action != .skip }.map(\.video.youtubeId))
    }

    private static let maxSkipped = 50

    func append(_ action: InboxCardAction, _ video: Video, via: String) {
        pending.append(Commit(action: action, video: video, via: via))
    }

    /// Writes everything swiped so far, in the order it was swiped
    ///
    /// - Parameter queueFilter: the slice "queue next" counts in.
    /// - Returns: the inbox entries of duplicate rows the write merged away.
    @discardableResult
    func flush(
        _ modelContext: ModelContext,
        _ player: PlayerManager,
        _ undoManager: TinyUndoManager,
        queueFilter: QueueFilter = .all
    ) -> Set<PersistentIdentifier> {
        // nothing is waiting on its card any more, whatever the undo button was standing in for
        // is about to be registered for real
        undoManager.setHasPendingAction(false)
        guard !pending.isEmpty else { return [] }
        let commits = pending
        pending = []

        var wrote = false
        var reloadsPlayer = false
        var mergedEntryIds = Set<PersistentIdentifier>()
        for commit in commits {
            let result = apply(commit, modelContext, player, undoManager, queueFilter)
            wrote = wrote || result.wrote
            reloadsPlayer = reloadsPlayer || result.reloadsPlayer
            mergedEntryIds.formUnion(result.mergedEntryIds)
        }

        if wrote {
            try? modelContext.save()
        }
        if reloadsPlayer {
            player.loadTopmostVideoFromQueue()
        }
        return mergedEntryIds
    }

    private func apply(
        _ commit: Commit,
        _ modelContext: ModelContext,
        _ player: PlayerManager,
        _ undoManager: TinyUndoManager,
        _ queueFilter: QueueFilter
    ) -> (wrote: Bool, reloadsPlayer: Bool, mergedEntryIds: [PersistentIdentifier]) {
        let (action, video) = (commit.action, commit.video)
        Signal.videoAction(action.analyticsAction, .inboxCards, via: commit.via)
        skippedIds.removeAll { $0 == video.youtubeId }

        // an empty queue makes an added video the new top one, whichever index it goes in at
        let addsToQueue = action == .queueNext || action == .queueLast
        let requiresQueueChange = player.isTopOfQueue(order: video.queueEntry?.order, modelContext)
            || (addsToQueue && player.isQueueEmpty(modelContext))
        if let placement = action.placement {
            PlacementSuggestion.shared.willFile(video, to: placement, modelContext)
        }

        switch action {
        case .skip:
            skip(video.youtubeId)
            return (wrote: false, reloadsPlayer: false, mergedEntryIds: [])
        case .clear:
            // saved once for the whole batch in `flush`, a few quick swipes land together
            VideoService.clearEntries(from: video, modelContext: modelContext, save: false)
            if video.isYtShort == true {
                HideShortsTip.clearedShorts += 1
            }
        case .queueNext:
            VideoService.insertQueueEntries(
                at: 1,
                videos: [video],
                filter: queueFilter,
                modelContext: modelContext
            )
        case .queueLast:
            VideoService.addToBottomQueue(video: video, modelContext: modelContext)
        }

        video.isNew = false
        let mergedEntryIds = mergeInboxDuplicates(into: video, except: player.video, modelContext)
        undoManager.registerAction(.moveToInbox([video.persistentModelID]))
        return (wrote: true, reloadsPlayer: requiresQueueChange, mergedEntryIds: mergedEntryIds)
    }

    /// An unmerged copy would come straight back as the next card. The playing row is left to
    /// the refresh dedupe, the player can't lose its model.
    private func mergeInboxDuplicates(
        into video: Video,
        except playing: Video?,
        _ modelContext: ModelContext
    ) -> [PersistentIdentifier] {
        let youtubeId = video.youtubeId
        let fetch = FetchDescriptor<InboxEntry>(
            predicate: #Predicate { $0.video?.youtubeId == youtubeId }
        )
        let entries = ((try? modelContext.fetch(fetch)) ?? []).filter {
            !$0.isDeleted && $0.video != video && $0.video != playing
        }
        guard !entries.isEmpty else { return [] }

        let entryIds = entries.map(\.persistentModelID)
        let duplicates = entries.compactMap(\.video)
        var merge = VideoMerge(modelContext: modelContext)
        for duplicate in duplicates {
            merge.merge(from: duplicate, into: video)
        }
        CleanupService.deleteVideos(duplicates, save: false, modelContext)
        Log.data.info("inbox cards: merged \(duplicates.count) duplicate(s) of \(youtubeId)")
        return entryIds
    }

    private func skip(_ youtubeId: String) {
        skippedIds.append(youtubeId)
        if skippedIds.count > Self.maxSkipped {
            skippedIds.removeFirst(skippedIds.count - Self.maxSkipped)
        }
    }

    private struct Commit {
        let action: InboxCardAction
        let video: Video
        let via: String
    }
}
