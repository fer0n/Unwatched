//
//  QueueStackService+AutoStack.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

/// What queueing a video of a channel with `Subscription.autoStack` does with the channel's stack.
public enum AutoStacking: Sendable {
    /// Leaves stacks alone, for undoing and for stacks made on purpose.
    case off
    /// The video joins the stack, and the stack goes where the video was put.
    case moveStack
    /// The video joins the stack where it is. Without a stack yet, one starts where the video was put.
    case joinInPlace
}

/// Entries joining a channel's stack during one insertion.
struct AutoStackJoin {
    let stack: QueueStack
    var entries: [QueueEntry]
    let staysPut: Bool
}

extension QueueStackService {
    /// The stack the channel's queued videos join: its topmost one.
    public static func autoStack(of subscription: Subscription) -> QueueStack? {
        let stacks = (subscription.queueStacks ?? []).filter { !$0.isGone }
        let tops = stacks.compactMap { stack in members(of: stack).first.map { (stack, $0.order) } }
        return tops.min { $0.1 < $1.1 }?.0 ?? stacks.first
    }

    /// Turning it on gathers the channel's queued videos that aren't in a stack into its stack,
    /// `preferred` if given.
    public static func setAutoStack(
        _ isOn: Bool,
        for subscription: Subscription,
        preferring preferred: QueueStack? = nil,
        modelContext: ModelContext
    ) {
        subscription.autoStack = isOn
        guard isOn else {
            for stack in subscription.queueStacks ?? [] where !stack.isGone && !stack.isAutoFilling {
                stack.subscription = nil
                deleteIfEmpty(stack, modelContext: modelContext)
            }
            return
        }
        preferred?.subscription = subscription
        let loose = fullQueue(modelContext).filter { $0.stack == nil && $0.video?.subscription === subscription }
        if let stack = preferred ?? autoStack(of: subscription) {
            gather(loose, into: stack, modelContext: modelContext)
        } else if !loose.isEmpty {
            createStack(with: loose, modelContext: modelContext)?.subscription = subscription
        }
    }

    /// Puts entries of auto-stacked channels into their channel's stack, before they're placed. A
    /// stack holding the queue's top, the playing video, stays put.
    static func joinAutoStacks(
        _ entries: [QueueEntry],
        inPlace: Bool,
        modelContext: ModelContext
    ) -> (toPlace: [QueueEntry], joins: [AutoStackJoin]) {
        var toPlace = [QueueEntry]()
        var joins = [AutoStackJoin]()
        var queueTop: QueueEntry??
        for entry in entries {
            guard entry.stack == nil,
                  let subscription = entry.video?.subscription,
                  subscription.autoStack,
                  !subscription.isWatchLater else {
                toPlace.append(entry)
                continue
            }
            if !joins.contains(where: { $0.stack.subscription === subscription }) {
                let existing = autoStack(of: subscription)
                let members = existing.map(members(of:)) ?? []
                let top = queueTop ?? fullQueue(modelContext).first
                queueTop = top
                joins.append(AutoStackJoin(
                    stack: existing ?? newAutoStack(for: subscription, modelContext: modelContext),
                    entries: [],
                    staysPut: !members.isEmpty && (inPlace || members.contains { $0 === top })
                ))
            }
            guard let index = joins.firstIndex(where: { $0.stack.subscription === subscription }) else { continue }
            joins[index].entries.append(entry)
            entry.stack = joins[index].stack
            if !joins[index].staysPut {
                toPlace.append(entry)
            }
        }
        return (toPlace, joins)
    }

    private static func newAutoStack(for subscription: Subscription, modelContext: ModelContext) -> QueueStack {
        let stack = QueueStack(subscription: subscription)
        modelContext.insert(stack)
        return stack
    }

    /// Moves `entries`, members of `stack`, to where their dates put them among the others, touching
    /// only their own orders.
    public static func settle(_ entries: [QueueEntry], in stack: QueueStack, modelContext: ModelContext) {
        let settling = Set(entries.map(ObjectIdentifier.init))
        let base = members(of: stack).filter { !settling.contains(ObjectIdentifier($0)) }
        guard let bottom = base.last else { return }
        let newestFirst = switch stack.order {
        case .oldestFirst: false
        case .newestFirst: true
        case .manual: listsNewestFirst(base)
        }
        var result = base
        for entry in entries {
            result.insert(entry, at: dateSlot(of: entry, among: result, newestFirst: newestFirst, keepsUndatedLast: stack.order != .manual))
        }
        var below: QueueEntry?
        for entry in result.reversed() {
            if settling.contains(ObjectIdentifier(entry)) {
                let queue = fullQueue(modelContext)
                let position = below.map { position(of: $0, in: queue, excluding: [entry]) }
                    ?? position(of: bottom, in: queue, excluding: [entry]) + 1
                place([entry], at: position, in: queue, modelContext: modelContext)
            }
            below = entry
        }
    }

    private static func dateSlot(
        of entry: QueueEntry,
        among others: [QueueEntry],
        newestFirst: Bool,
        keepsUndatedLast: Bool
    ) -> Int {
        guard let date = entry.video?.publishedDate else { return others.count }
        return others.firstIndex { member in
            guard let memberDate = member.video?.publishedDate else { return keepsUndatedLast }
            return newestFirst ? memberDate < date : memberDate > date
        } ?? others.count
    }

    /// Sync can make two stacks for one channel, one on each device. Auto-filling ones stay.
    static func mergeAutoStacks(_ stacks: [QueueStack], modelContext: ModelContext) -> Bool {
        var seen = Set<PersistentIdentifier>()
        var changed = false
        for stack in stacks where !stack.isGone && stack.isAutoStack {
            guard let subscription = stack.subscription,
                  seen.insert(subscription.persistentModelID).inserted,
                  let target = autoStack(of: subscription) else {
                continue
            }
            changed = gather([], into: target, modelContext: modelContext) || changed
        }
        return changed
    }

    /// Adds `loose` and the members of the channel's other stacks that don't auto-fill to `target`.
    @discardableResult
    private static func gather(_ loose: [QueueEntry], into target: QueueStack, modelContext: ModelContext) -> Bool {
        let others = (target.subscription?.queueStacks ?? [])
            .filter { $0 !== target && !$0.isGone && !$0.isAutoFilling }
        let moving = loose + others.flatMap(members(of:))
        if !moving.isEmpty {
            add(moving, to: target, modelContext: modelContext)
            settle(moving, in: target, modelContext: modelContext)
        }
        for other in others where !other.isGone {
            modelContext.delete(other)
        }
        return !moving.isEmpty || !others.isEmpty
    }
}
