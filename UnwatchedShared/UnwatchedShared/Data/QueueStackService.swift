//
//  QueueStackService.swift
//  UnwatchedShared
//

import Foundation
import SwiftData
import OSLog

/// Keeps a stack's entries contiguous in `order`, rewriting only what moves. Doesn't save.
public enum QueueStackService {
    /// Top first. Checks the to-one side, as the inverse array can lag.
    public static func members(of stack: QueueStack) -> [QueueEntry] {
        (stack.entries ?? [])
            .filter { !$0.isDeleted && $0.stack === stack }
            .sorted { $0.order < $1.order }
    }

    // MARK: - Grouping

    /// Groups `entries` into a new stack where the topmost of them is now, keeping their order.
    @discardableResult
    public static func createStack(
        with entries: [QueueEntry],
        name: String? = nil,
        modelContext: ModelContext
    ) -> QueueStack? {
        group(entries.sorted { $0.order < $1.order }, name: name, modelContext: modelContext)
    }

    /// Dropping `entries` onto `target` joins its stack right below it, or starts one with `target` on top.
    @discardableResult
    public static func stack(
        _ entries: [QueueEntry],
        onto target: QueueEntry,
        modelContext: ModelContext
    ) -> QueueStack? {
        let entries = entries.filter { $0 !== target }.sorted { $0.order < $1.order }
        guard !entries.isEmpty else { return target.stack }
        if let stack = target.stack {
            add(entries, to: stack, after: target, modelContext: modelContext)
            return stack
        }
        return group([target] + entries, modelContext: modelContext)
    }

    /// `entries` top first.
    private static func group(_ entries: [QueueEntry], name: String? = nil, modelContext: ModelContext) -> QueueStack? {
        guard let top = entries.first else { return nil }
        let stack = QueueStack(name: name)
        modelContext.insert(stack)
        let queue = fullQueue(modelContext)
        place(entries, at: position(of: top, in: queue, excluding: entries), in: queue, modelContext: modelContext)
        regroup(entries, into: stack, modelContext: modelContext)
        return stack
    }

    /// Moves `entries` into `stack`, deleting the stacks this empties.
    private static func regroup(_ entries: [QueueEntry], into stack: QueueStack?, modelContext: ModelContext) {
        var previousStacks = Set(entries.compactMap(\.stack).map(\.persistentModelID))
        if let stack {
            previousStacks.remove(stack.persistentModelID)
        }
        for entry in entries where entry.stack !== stack {
            entry.stack = stack
        }
        deleteEmptyStacks(previousStacks, modelContext: modelContext)
    }

    /// Adds `entries` to `stack` right below `anchor`, or at its bottom.
    public static func add(
        _ entries: [QueueEntry],
        to stack: QueueStack,
        after anchor: QueueEntry? = nil,
        modelContext: ModelContext
    ) {
        let entries = entries.sorted { $0.order < $1.order }
        guard !entries.isEmpty else { return }
        let movingIds = Set(entries.map(ObjectIdentifier.init))
        let members = members(of: stack).filter { !movingIds.contains(ObjectIdentifier($0)) }
        let queue = fullQueue(modelContext)

        if let below = anchor.flatMap({ a in members.contains { $0 === a } ? a : nil }) ?? members.last {
            place(entries, at: position(of: below, in: queue, excluding: entries) + 1, in: queue, modelContext: modelContext)
        } else {
            let remaining = queue.filter { !movingIds.contains(ObjectIdentifier($0)) }
            place(entries, at: positionOutsideStacks(min(1, remaining.count), in: remaining), in: queue, modelContext: modelContext)
        }
        if entries.contains(where: { $0.stack !== stack }) {
            stack.resetGeneratedName()
        }
        regroup(entries, into: stack, modelContext: modelContext)
    }

    /// Queues `video` at the bottom of `stack`.
    public static func add(_ video: Video, to stack: QueueStack, modelContext: ModelContext) {
        add([queueEntry(for: video, modelContext: modelContext)], to: stack, modelContext: modelContext)
        VideoService.syncPodcastDownloads(for: video)
    }

    /// Queues `videos` in their order as one new stack, taking them out of any stack they were in.
    @discardableResult
    public static func queueAsStack(
        _ videos: [Video],
        name: String?,
        at position: Int,
        modelContext: ModelContext
    ) -> QueueStack? {
        var seen = Set<String>()
        let videos = videos.filter { seen.insert($0.youtubeId).inserted }
        regroup(videos.compactMap(\.queueEntry), into: nil, modelContext: modelContext)
        QueueInsertionService.insertQueueEntries(at: position, videos: videos, modelContext: modelContext)

        guard videos.count > 1 else { return nil }
        let stack = QueueStack()
        stack.rename(to: name ?? "")
        modelContext.insert(stack)
        regroup(videos.compactMap(\.queueEntry), into: stack, modelContext: modelContext)
        return stack
    }

    /// The video's entry, or a new one that still needs a place; takes it out of the inbox.
    static func queueEntry(for video: Video, modelContext: ModelContext) -> QueueEntry {
        VideoService.clearEntries(from: video, except: QueueEntry.self, modelContext: modelContext, save: false)
        if let existing = video.queueEntry, !existing.isDeleted { return existing }
        let entry = QueueEntry(video: video, order: 0)
        modelContext.insert(entry)
        video.queueEntry = entry
        return entry
    }

    /// Takes `entry` out of its stack. It moves below the stack when it was in the middle of it, so
    /// the stack stays in one piece.
    public static func remove(_ entry: QueueEntry, modelContext: ModelContext) {
        guard let stack = entry.stack else { return }
        let members = members(of: stack)
        entry.stack = nil
        let rest = members.filter { $0 !== entry }
        if let first = rest.first, let last = rest.last, entry.order > first.order, entry.order < last.order {
            let queue = fullQueue(modelContext)
            place([entry], at: position(of: last, in: queue, excluding: [entry]) + 1, in: queue, modelContext: modelContext)
        }
        deleteIfEmpty(stack, modelContext: modelContext)
    }

    // MARK: - Auto-fill

    /// `nil` unless every member comes from the same subscription.
    public static func commonSubscription(of stack: QueueStack) -> Subscription? {
        let members = members(of: stack)
        guard let subscription = members.first?.video?.subscription,
              members.allSatisfy({ $0.video?.subscription === subscription }) else {
            return nil
        }
        return subscription
    }

    public static func startFilling(_ stack: QueueStack, from subscription: Subscription, keepReady: Int) {
        stack.subscription = subscription
        stack.keepReady = keepReady
        stack.resetGeneratedName()
        stack.order = fillOrder(of: stack)
        restartWalk(of: stack)
    }

    public static func fillOrder(of stack: QueueStack) -> QueueStackOrder {
        guard stack.order == .manual else { return stack.order }
        return listsNewestFirst(members(of: stack)) ? .newestFirst : .oldestFirst
    }

    public static func stopFilling(_ stack: QueueStack, modelContext: ModelContext) {
        stack.keepReady = nil
        stack.subscription = nil
        stack.remainingCount = nil
        stack.fillCursorId = nil
        stack.fillCursorDate = nil
        if !isSorted(members(of: stack), by: stack.order) {
            stack.order = .manual
        }
        deleteIfEmpty(stack, modelContext: modelContext)
    }

    private static func listsNewestFirst(_ members: [QueueEntry]) -> Bool {
        let dates = members.compactMap(\.video?.publishedDate)
        guard let first = dates.first, let last = dates.last else { return false }
        return first > last
    }

    /// Continues past the furthest member, also once the stack has run empty.
    private static func restartWalk(of stack: QueueStack) {
        let ownMembers = members(of: stack).filter { $0.video?.subscription === stack.subscription }
        let videos = sortedByDate(ownMembers, stack.order).compactMap(\.video)
        guard let furthest = videos.last(where: { $0.publishedDate != nil }) ?? videos.last else { return }
        stack.fillCursorId = furthest.youtubeId
        stack.fillCursorDate = furthest.publishedDate
        stack.remainingCount = nil
    }

    public static func dissolve(_ stack: QueueStack, modelContext: ModelContext) {
        for entry in stack.entries ?? [] {
            entry.stack = nil
        }
        modelContext.delete(stack)
    }

    /// Moves the whole stack to `position`, an index into the queue as it is without the stack.
    public static func move(_ stack: QueueStack, to position: Int, modelContext: ModelContext) {
        let members = members(of: stack)
        place(members, at: position, in: fullQueue(modelContext), modelContext: modelContext)
    }

    public static func setOrder(_ order: QueueStackOrder, of stack: QueueStack, modelContext: ModelContext) {
        let turnsAround = stack.isCatchUp && stack.order != order
        stack.order = order
        if turnsAround {
            restartWalk(of: stack)
        }
        let members = members(of: stack)
        guard let top = members.first, !isSorted(members, by: order) else { return }
        let sorted = sortedByDate(members, order)
        let queue = fullQueue(modelContext)
        place(sorted, at: position(of: top, in: queue, excluding: sorted), in: queue, modelContext: modelContext)
    }

    private static func isSorted(_ members: [QueueEntry], by order: QueueStackOrder) -> Bool {
        sortedByDate(members, order).map(ObjectIdentifier.init) == members.map(ObjectIdentifier.init)
    }

    public static func sortedByDate(_ entries: [QueueEntry], _ order: QueueStackOrder) -> [QueueEntry] {
        switch order {
        case .manual:
            return entries
        case .oldestFirst, .newestFirst:
            let ascending = order == .oldestFirst
            return entries.enumerated().sorted { lhs, rhs in
                let left = lhs.element.video?.publishedDate
                let right = rhs.element.video?.publishedDate
                switch (left, right) {
                case let (left?, right?) where left != right:
                    return ascending ? left < right : left > right
                case (nil, _?): return false
                case (_?, nil): return true
                default: return lhs.offset < rhs.offset
                }
            }.map(\.element)
        }
    }

    // MARK: - Upkeep

    public static func deleteIfEmpty(_ stack: QueueStack, modelContext: ModelContext) {
        let isEmpty = members(of: stack).isEmpty
        let mayFill = stack.isCatchUp && (stack.remainingCount ?? 1) > 0
        if isEmpty && !mayFill {
            modelContext.delete(stack)
        }
    }

    /// Sync can bring a stack before its entries.
    private static let emptyStackGracePeriod: TimeInterval = 24 * 60 * 60

    /// Rejoins stacks that sync split and deletes empty ones.
    @discardableResult
    public static func repair(modelContext: ModelContext) -> Bool {
        guard let stacks = try? modelContext.fetch(FetchDescriptor<QueueStack>()), !stacks.isEmpty else {
            return false
        }
        var changed = false
        var queue = fullQueue(modelContext)
        for stack in stacks {
            let members = members(of: stack)
            guard let top = members.first else {
                if (stack.createdDate ?? .distantPast).distance(to: .now) > emptyStackGracePeriod {
                    deleteIfEmpty(stack, modelContext: modelContext)
                }
                changed = changed || stack.isDeleted
                continue
            }
            if !isContiguous(members, in: queue) {
                Log.data.info("repairing split queue stack: \(stack.description)")
                place(members, at: position(of: top, in: queue, excluding: members), in: queue, modelContext: modelContext)
                queue = fullQueue(modelContext)
                changed = true
            }
        }
        return changed
    }

    public static func isContiguous(_ members: [QueueEntry], in queue: [QueueEntry]) -> Bool {
        let ids = Set(members.map(ObjectIdentifier.init))
        let indices = queue.indices.filter { ids.contains(ObjectIdentifier(queue[$0])) }
        guard let first = indices.first, let last = indices.last else { return true }
        return last - first + 1 == indices.count
    }

    // MARK: - Inserting

    /// Each entry followed by the rest of its stack, so a stack moves as one.
    public static func withStackMembers(_ entries: [QueueEntry]) -> [QueueEntry] {
        guard entries.contains(where: { $0.stack != nil }) else { return entries }
        var seen = Set<ObjectIdentifier>()
        var result = [QueueEntry]()
        for entry in entries where seen.insert(ObjectIdentifier(entry)).inserted {
            result.append(entry)
            guard let stack = entry.stack else { continue }
            for member in members(of: stack) where seen.insert(ObjectIdentifier(member)).inserted {
                result.append(member)
            }
        }
        return result
    }

    public static func positionOutsideStacks(_ position: Int, in queue: [QueueEntry]) -> Int {
        var position = position
        guard position > 0, position < queue.count, let stack = queue[position - 1].stack else {
            return position
        }
        while position < queue.count, queue[position].stack === stack {
            position += 1
        }
        return position
    }

    // MARK: - Placing

    static func fullQueue(_ modelContext: ModelContext) -> [QueueEntry] {
        let fetch = FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)])
        return (try? modelContext.fetch(fetch)) ?? []
    }

    static func position(of entry: QueueEntry, in queue: [QueueEntry], excluding: [QueueEntry]) -> Int {
        let excluded = Set(excluding.map(ObjectIdentifier.init))
        return queue.prefix { $0 !== entry }.count { !excluded.contains(ObjectIdentifier($0)) }
    }

    /// `position` is an index into `queue` without `moving`.
    static func place(_ moving: [QueueEntry], at position: Int, in queue: [QueueEntry], modelContext: ModelContext) {
        let movingIds = Set(moving.map(ObjectIdentifier.init))
        let remaining = queue.filter { !movingIds.contains(ObjectIdentifier($0)) }
        let position = min(max(0, position), remaining.count)
        if let orders = QueueOrder.insert(count: moving.count, at: position, into: remaining.map(\.order)) {
            for (entry, order) in zip(moving, orders) where entry.order != order {
                entry.order = order
            }
        } else {
            var renumbered = remaining
            renumbered.insert(contentsOf: moving, at: position)
            QueueInsertionService.renumber(renumbered, modelContext: modelContext)
        }
    }

    private static func deleteEmptyStacks(_ ids: Set<PersistentIdentifier>, modelContext: ModelContext) {
        for id in ids {
            if let stack = modelContext.model(for: id) as? QueueStack, !stack.isDeleted {
                deleteIfEmpty(stack, modelContext: modelContext)
            }
        }
    }
}
