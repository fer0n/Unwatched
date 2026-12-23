//
//  TinyUndoManager.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

@Observable
class TinyUndoManager {

    @MainActor
    static let shared = TinyUndoManager()

    var actions: [UndoAction] = []

    /// Set by a view that registers its actions late, e.g. the inbox card stack, which holds a
    /// swipe back until its card has landed rather than writing it mid-flight
    @ObservationIgnored
    var willUndo: (@MainActor () -> Void)?

    /// A swipe whose write is still waiting for its card to land
    private(set) var hasPendingAction = false

    /// Pending swipes count: `undo` registers them through `willUndo` before it pops anything,
    /// so there is something to take back well before the write itself has happened
    var canUndo: Bool {
        hasPendingAction || !actions.isEmpty
    }

    /// `@Observable` invalidates on any write, even one that changes nothing
    func setHasPendingAction(_ pending: Bool) {
        guard hasPendingAction != pending else { return }
        hasPendingAction = pending
    }

    func registerAction(_ undoAction: UndoAction?) {
        guard let undoAction else {
            Log.info("No reason provided to undo action")
            return
        }
        actions.append(undoAction)
        if actions.count > 10 {
            actions.removeFirst(actions.count - 10)
        }
    }

    func handleInboxClearDirection(
        _ youtubeId: String,
        _ date: Date?,
        _ inboxEntries: [InboxEntry],
        _ direction: ClearDirection
    ) {
        guard let date else {
            Log.warning("handleClearDirection: Video \(youtubeId) has no inbox date")
            return
        }
        let past = Date.distantPast
        let clearsNewer = direction.clearsNewerInbox
        let ids = inboxEntries.compactMap { entry -> PersistentIdentifier? in
            let entryDate = entry.date ?? past
            let cleared = clearsNewer ? entryDate > date : entryDate < date
            return cleared ? entry.video?.persistentModelID : nil
        }
        registerAction(.moveToInbox(ids))
    }

    func handleQueueClearDirection(
        _ youtubeId: String,
        _ queueEntries: [QueueEntry],
        _ order: Int,
        _ direction: ClearDirection) {
        var ids = [PersistentIdentifier]()
        // a position for the undo to re-insert at, not an order: everything above the kept entry is
        // going away, so it lands back on top, and everything below it lands back at the bottom
        var position = 0
        if direction == .above {
            ids = queueEntries.compactMap { $0.order < order ? $0.video?.persistentModelID : nil }
            position = 0
        } else if direction == .below {
            ids = queueEntries.compactMap { $0.order > order ? $0.video?.persistentModelID : nil }
            position = -1
        } else {
            Log.warning("Invalid clear direction: \(direction)")
            return
        }
        registerAction(.moveToQueue(ids, position: position))
    }

    @MainActor
    func undo() {
        willUndo?()
        guard let undoAction = actions.popLast() else {
            Log.info("No actions to undo")
            return
        }
        let context = DataProvider.mainContext
        var hasNowPlayingVideo = false

        switch undoAction {
        case .moveToInbox(let ids):
            hasNowPlayingVideo = moveToInbox(ids, context)
        case .moveToQueue(let ids, let position):
            if position == 0 {
                hasNowPlayingVideo = true
            }
            var videos = [Video]()
            for id in ids {
                if let video: Video = context.existingModel(for: id) {
                    videos.append(video)
                }
            }
            withAnimation {
                VideoService.insertQueueEntries(
                    at: position,
                    videos: videos,
                    autoStacking: .joinInPlace,
                    modelContext: context
                )
            }
        case .restoreToQueue(let id, let order):
            hasNowPlayingVideo = restoreToQueue(id, order: order, context) == 0
        case .restoreStack(let snapshot):
            withAnimation {
                hasNowPlayingVideo = QueueStackService.restore(snapshot, modelContext: context) == 0
                try? context.save()
            }
        }

        if hasNowPlayingVideo {
            PlayerManager.shared.loadTopmostVideoFromQueue()
        }
    }

    @MainActor
    private func moveToInbox(_ ids: [PersistentIdentifier], _ context: ModelContext) -> Bool {
        var hasNowPlayingVideo = false
        var videos = [Video]()
        for id in ids {
            guard let video: Video = context.existingModel(for: id) else { continue }
            if !hasNowPlayingVideo {
                hasNowPlayingVideo = PlayerManager.shared.isTopOfQueue(videoId: id, context)
            }
            withAnimation {
                VideoService.moveVideoToInbox(video, modelContext: context)
            }
            videos.append(video)
        }
        PlacementSuggestion.shared.handleUndo(videos)
        return hasNowPlayingVideo
    }

    @MainActor
    private func restoreToQueue(_ id: PersistentIdentifier, order: Int, _ context: ModelContext) -> Int? {
        guard let video: Video = context.existingModel(for: id) else { return nil }
        let position = VideoService.queuePosition(before: order, excluding: video, context)
        withAnimation {
            VideoService.insertQueueEntries(at: position, videos: [video], autoStacking: .joinInPlace, modelContext: context)
        }
        return position
    }
}

public enum UndoAction: Sendable {
    case moveToInbox(_ videoIds: [PersistentIdentifier]),
         moveToQueue(_ videoIds: [PersistentIdentifier], position: Int),
         restoreToQueue(_ videoId: PersistentIdentifier, order: Int),
         restoreStack(QueueStackSnapshot)
}
