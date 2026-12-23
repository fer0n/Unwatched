//
//  QueueStackFillMemory.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

/// Lets a stack carry on where it was after auto-fill was turned off or around, and back.
public struct QueueStackFillMemory {
    private struct Cursor {
        let id: String?
        let date: Date?
    }

    private var sourceId: PersistentIdentifier?
    private var cursors = [Bool: Cursor]()
    public private(set) var keepReady: Int?

    public init() { }

    public func source(_ modelContext: ModelContext) -> Subscription? {
        sourceId.flatMap { modelContext.existingModel(for: $0) }
    }

    public mutating func change(_ stack: QueueStack, _ change: () -> Void) {
        remember(stack)
        change()
        restoreCursor(of: stack)
    }

    private mutating func remember(_ stack: QueueStack) {
        guard stack.isAutoFilling, let source = stack.subscription?.persistentModelID else { return }
        if source != sourceId {
            cursors = [:]
        }
        sourceId = source
        keepReady = stack.keepReady
        cursors[stack.fillsNewestFirst] = Cursor(id: stack.fillCursorId, date: stack.fillCursorDate)
    }

    private func restoreCursor(of stack: QueueStack) {
        guard !stack.isGone, stack.isAutoFilling, stack.subscription?.persistentModelID == sourceId,
              let cursor = cursors[stack.fillsNewestFirst] else { return }
        stack.fillCursorId = cursor.id
        stack.fillCursorDate = cursor.date
    }
}
