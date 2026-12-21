//
//  QueueStackService+Undo.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

extension QueueStackService {
    /// Takes `entries` off the queue, and the stack with its last one, even if it could refill.
    public static func clear(_ entries: [QueueEntry], of stack: QueueStack, modelContext: ModelContext) {
        for entry in entries {
            VideoService.deleteQueueEntry(entry, modelContext: modelContext)
        }
        if !stack.isGone, members(of: stack).isEmpty {
            modelContext.delete(stack)
        }
    }

    /// - Returns: the position the stack went back to, `nil` when its videos are gone.
    @discardableResult
    public static func restore(_ snapshot: QueueStackSnapshot, modelContext: ModelContext) -> Int? {
        let videos: [Video] = snapshot.videoIds.compactMap { modelContext.existingModel(for: $0) }
        guard !videos.isEmpty else { return nil }
        for entry in videos.compactMap(\.queueEntry) where entry.stack != nil {
            remove(entry, modelContext: modelContext)
        }
        let ids = Set(videos.map(\.persistentModelID))
        let position = fullQueue(modelContext).count { entry in
            entry.order < snapshot.topOrder && !(entry.video.map { ids.contains($0.persistentModelID) } ?? false)
        }
        QueueInsertionService.insertQueueEntries(at: position, videos: videos, autoStacking: .off, modelContext: modelContext)

        let existing: QueueStack? = modelContext.existingModel(for: snapshot.stackId)
        let stack = existing.flatMap { $0.isGone ? nil : $0 } ?? snapshot.makeStack(modelContext)
        for video in videos {
            video.queueEntry?.stack = stack
        }
        repair(modelContext: modelContext)
        return position
    }
}
