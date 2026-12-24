//
//  BackupRestorer+Stacks.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

extension BackupRestorer {
    func restoreStacks(
        _ backup: UnwatchedBackup,
        _ subscriptions: [Subscription],
        restoredToQueue: Set<PersistentIdentifier>
    ) throws {
        // missing in backups from before stacks were included
        guard let backupStacks = backup.stacks else { return }

        var remaining = try context.fetch(FetchDescriptor<QueueStack>()).filter { !$0.isGone }
        let matches = Self.matches(backupStacks, in: &remaining)
        if mode == .replaceAll {
            for stack in remaining {
                QueueStackService.dissolve(stack, modelContext: context)
            }
        }
        let sources = Dictionary(
            subscriptions.map { ($0.duplicateKey, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var placed = Set<PersistentIdentifier>()

        for (index, backupStack) in backupStacks.enumerated() {
            let source = backupStack.subscriptionDuplicateKey.flatMap { sources[$0] }
            let entries = backupStack.videoIds
                .compactMap { videosByYoutubeId[$0] }
                .filter { restoredToQueue.contains($0.persistentModelID) }
                .compactMap(\.queueEntry)
                .filter { !$0.isDeleted }
                .filter { placed.insert($0.persistentModelID).inserted }
            let existing = matches[index]
            let canFill = source != nil && backupStack.keepReady != nil
            guard existing != nil || !entries.isEmpty || canFill else { continue }

            let stack = existing ?? QueueStack()
            if existing == nil {
                context.insert(stack)
            }
            if existing == nil || mode == .replaceAll {
                update(stack, from: backupStack, source)
            }
            if mode == .replaceAll {
                let wanted = Set(entries.map(\.persistentModelID))
                for entry in QueueStackService.members(of: stack) where !wanted.contains(entry.persistentModelID) {
                    entry.stack = nil
                }
            }
            for entry in entries {
                set(entry, \.stack, stack)
            }
        }
    }

    /// Stacks have no id of their own, so the surest sign of being the same one goes first.
    private static func matches(
        _ backupStacks: [SendableQueueStack],
        in remaining: inout [QueueStack]
    ) -> [Int: QueueStack] {
        let isSame: [(SendableQueueStack, QueueStack) -> Bool] = [
            { $0.createdDate != nil && $0.createdDate == $1.createdDate },
            { $0.keepReady != nil && $1.isAutoFilling && $0.subscriptionDuplicateKey == $1.subscription?.duplicateKey },
            { !Set($0.videoIds).isDisjoint(with: $1.videoIds) }
        ]
        var matches = [Int: QueueStack]()
        for isSame in isSame {
            for (index, backupStack) in backupStacks.enumerated() where matches[index] == nil {
                if let match = remaining.firstIndex(where: { isSame(backupStack, $0) }) {
                    matches[index] = remaining.remove(at: match)
                }
            }
        }
        return matches
    }

    private func update(_ stack: QueueStack, from backup: SendableQueueStack, _ source: Subscription?) {
        set(stack, \.name, backup.name)
        set(stack, \.hasFixedName, backup.hasFixedName)
        set(stack, \.createdDate, backup.createdDate)
        set(stack, \.subscription, source)
        set(stack, \._order, backup.order)
        set(stack, \.keepReady, backup.keepReady)
        set(stack, \.skipWatched, backup.skipWatched)
        set(stack, \.fillsNewestFirst, backup.fillsNewestFirst)
        set(stack, \.fillCursorDate, backup.fillCursorDate)
        set(stack, \.fillCursorId, backup.fillCursorId)
        set(stack, \.remainingCount, backup.remainingCount)
    }
}
