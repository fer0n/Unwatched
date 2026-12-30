//
//  QueueInsertionService+Move.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

/// Where a queue row goes, named by a neighbour rather than an index: the watch and the phone can
/// each hold a different part of the queue.
@frozen public enum QueuePosition: Codable, Sendable, Hashable {
    case before(youtubeId: String)
    case after(youtubeId: String)
}

public extension QueueInsertionService {
    /// Moves a video, and the stack it stands for. Does nothing if it or its new neighbour has left the queue.
    static func moveQueueEntry(
        _ youtubeId: String,
        to position: QueuePosition,
        modelContext: ModelContext
    ) {
        let queue = QueueFilter.all.entries(modelContext)
        var runs = QueueStackRun.collapse(queue)

        func index(of youtubeId: String) -> Int? {
            runs.firstIndex { run in
                run.entries.contains { $0.video?.youtubeId == youtubeId }
            }
        }

        guard let source = index(of: youtubeId) else { return }
        let moved = runs.remove(at: source).entries

        let target: Int?
        switch position {
        case .before(let neighbour): target = index(of: neighbour)
        case .after(let neighbour): target = index(of: neighbour).map { $0 + 1 }
        }
        guard let target else { return }

        let entryIndex = runs[..<target].reduce(0) { $0 + $1.entries.count }
        QueueStackService.place(moved, at: entryIndex, in: queue, modelContext: modelContext)
        try? modelContext.save()
    }
}
