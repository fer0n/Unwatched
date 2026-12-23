//
//  QueueStackFill.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

public struct QueueStackFillCandidate: Sendable, Equatable {
    public let youtubeId: String
    public let publishedDate: Date

    public init(youtubeId: String, publishedDate: Date) {
        self.youtubeId = youtubeId
        self.publishedDate = publishedDate
    }

    public init(_ video: any VideoData) {
        self.init(youtubeId: video.youtubeId, publishedDate: video.publishedDate ?? .distantPast)
    }
}

/// An auto-filling stack walks its show's list past `fillCursorId` or its furthest member, else from
/// `fillCursorDate` or the start.
public enum QueueStackFill {
    public struct Plan: Equatable {
        public var picked: [QueueStackFillCandidate]
        public var remaining: Int
    }

    public static func needed(_ stack: QueueStack) -> Int {
        guard stack.isAutoFilling, let keepReady = stack.keepReady else { return 0 }
        return max(0, keepReady - QueueStackService.members(of: stack).count)
    }

    public static func markers(of stack: QueueStack) -> Set<String> {
        Set(QueueStackService.members(of: stack).compactMap(\.video?.youtubeId) + [stack.fillCursorId].compactMap { $0 })
    }

    /// Whether a channel's list is loaded well past `fillCursorId`'s date, so it must be gone from it.
    /// List dates are rounded down to as little as half the age.
    public static func isPastCursor(_ oldestLoaded: Date?, of stack: QueueStack, now: Date = .now) -> Bool {
        guard !stack.fillsNewestFirst, let oldestLoaded, let cursorDate = stack.fillCursorDate else { return false }
        let day: TimeInterval = 24 * 60 * 60
        return now.timeIntervalSince(oldestLoaded) > 2 * now.timeIntervalSince(cursorDate) + 2 * day
    }

    /// - Parameter catalogue: oldest first. Returns walk order.
    public static func ahead(in catalogue: [QueueStackFillCandidate], of stack: QueueStack) -> [QueueStackFillCandidate] {
        let backwards = stack.fillsNewestFirst
        var seen = Set<String>()
        var walk = (backwards ? Array(catalogue.reversed()) : catalogue).filter { seen.insert($0.youtubeId).inserted }
        let markers = markers(of: stack)
        if let cursor = walk.firstIndex(where: { $0.youtubeId == stack.fillCursorId }) {
            walk.removeFirst(cursor + 1)
        } else if let last = walk.lastIndex(where: { markers.contains($0.youtubeId) }) {
            walk.removeFirst(last + 1)
        } else if let start = stack.fillCursorDate {
            walk.removeAll { backwards ? $0.publishedDate > start : $0.publishedDate < start }
        }
        return walk
    }

    public static func plan(
        _ catalogue: [QueueStackFillCandidate],
        for stack: QueueStack,
        excluding excluded: Set<String>
    ) -> Plan {
        let eligible = ahead(in: catalogue, of: stack).filter { !excluded.contains($0.youtubeId) }
        let picked = Array(eligible.prefix(needed(stack)))
        return Plan(picked: picked, remaining: eligible.count - picked.count)
    }

    /// An empty stack starts again below the top of the queue. Only a `complete` catalogue can end it.
    public static func apply(
        _ videos: [Video],
        remaining: Int,
        complete: Bool,
        to stack: QueueStack,
        modelContext: ModelContext
    ) {
        let entries = videos.map { QueueStackService.queueEntry(for: $0, modelContext: modelContext) }
        if !entries.isEmpty {
            let members = QueueStackService.members(of: stack)
            let queue = QueueStackService.fullQueue(modelContext).filter { candidate in
                !entries.contains { $0 === candidate }
            }
            let position: Int
            if let last = members.last, let index = queue.firstIndex(where: { $0 === last }) {
                position = index + 1
            } else {
                position = QueueStackService.positionOutsideStacks(min(1, queue.count), in: queue)
            }
            QueueStackService.place(entries, at: position, in: queue, modelContext: modelContext)
            for entry in entries {
                entry.stack = stack
            }
        }
        if let last = videos.last {
            stack.fillCursorId = last.youtubeId
            stack.fillCursorDate = last.publishedDate ?? stack.fillCursorDate
        }
        stack.remainingCount = complete ? remaining : max(remaining, 1)
        QueueStackService.deleteIfEmpty(stack, modelContext: modelContext)
    }
}
