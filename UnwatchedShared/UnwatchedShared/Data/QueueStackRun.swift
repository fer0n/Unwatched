//
//  QueueStackRun.swift
//  UnwatchedShared
//

import SwiftData

/// A loose entry, or a stack's adjacent entries collapsed behind its top one.
public struct QueueStackRun: Identifiable {
    public let entries: [QueueEntry]

    public init(entries: [QueueEntry]) {
        self.entries = entries
    }

    public var top: QueueEntry { entries[0] }
    public var stack: QueueStack? { top.stack }

    public var id: PersistentIdentifier { top.persistentModelID }

    /// Videos behind the top one, including those auto-fill has yet to add.
    public var hiddenCount: Int {
        guard let stack else { return 0 }
        return entries.count - 1 + stack.pendingCount
    }

    public var upcoming: [QueueStackDeckCard] {
        entries.dropFirst().prefix(2).map { QueueStackDeckCard($0.video) }
    }

    public static func collapse(_ queue: [QueueEntry]) -> [QueueStackRun] {
        var runs = [QueueStackRun]()
        var index = 0
        while index < queue.count {
            var end = index + 1
            if let stack = queue[index].stack {
                while end < queue.count, queue[end].stack === stack {
                    end += 1
                }
            }
            runs.append(QueueStackRun(entries: Array(queue[index..<end])))
            index = end
        }
        return runs
    }
}
