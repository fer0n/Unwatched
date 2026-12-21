//
//  QueueStackSnapshot.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

public struct QueueStackSnapshot: Sendable {
    let stackId: PersistentIdentifier
    let videoIds: [PersistentIdentifier]
    let topOrder: Int
    let name: String?
    let hasFixedName: Bool
    let createdDate: Date?
    let subscriptionId: PersistentIdentifier?
    let order: QueueStackOrder
    let keepReady: Int?
    let skipWatched: Bool
    let fillsNewestFirst: Bool
    let fillCursorDate: Date?
    let fillCursorId: String?
    let remainingCount: Int?

    public init(_ stack: QueueStack, entries: [QueueEntry]) {
        stackId = stack.persistentModelID
        videoIds = entries.compactMap { $0.video?.persistentModelID }
        topOrder = entries.map(\.order).min() ?? 0
        name = stack.name
        hasFixedName = stack.hasFixedName
        createdDate = stack.createdDate
        subscriptionId = stack.subscription?.persistentModelID
        order = stack.order
        keepReady = stack.keepReady
        skipWatched = stack.skipWatched
        fillsNewestFirst = stack.fillsNewestFirst
        fillCursorDate = stack.fillCursorDate
        fillCursorId = stack.fillCursorId
        remainingCount = stack.remainingCount
    }

    func makeStack(_ modelContext: ModelContext) -> QueueStack {
        let stack = QueueStack(
            name: name,
            subscription: subscriptionId.flatMap { modelContext.existingModel(for: $0) },
            order: order,
            keepReady: keepReady,
            skipWatched: skipWatched
        )
        stack.hasFixedName = hasFixedName
        stack.createdDate = createdDate
        stack.fillsNewestFirst = fillsNewestFirst
        stack.fillCursorDate = fillCursorDate
        stack.fillCursorId = fillCursorId
        stack.remainingCount = remainingCount
        modelContext.insert(stack)
        return stack
    }
}
