//
//  WatchQueueSelection.swift
//  UnwatchedShared
//

import Foundation

/// The part of the queue a snapshot has room for: each row's top video first, then an even share of every stack.
public struct WatchQueueSelection {
    public let run: QueueStackRun
    public let sentCount: Int

    public var entries: ArraySlice<QueueEntry> { run.entries.prefix(sentCount) }

    public var unsentCount: Int { run.hiddenCount - (sentCount - 1) }

    public static func select(from queue: [QueueEntry], maxRows: Int, maxItems: Int) -> [WatchQueueSelection] {
        let runs = QueueStackRun.collapse(queue).prefix(maxRows)
        let slots = runs.enumerated()
            .flatMap { row, run in run.entries.indices.map { (depth: $0, row: row) } }
            .sorted { ($0.depth, $0.row) < ($1.depth, $1.row) }
            .prefix(maxItems)
        let sentCounts = Dictionary(slots.map { ($0.row, 1) }, uniquingKeysWith: +)
        return runs.enumerated().compactMap { row, run in
            sentCounts[row].map { WatchQueueSelection(run: run, sentCount: $0) }
        }
    }
}
