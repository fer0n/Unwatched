//
//  QueueStackService+Settle.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

extension QueueStackService {
    /// Moves `entries`, members of `stack`, to where their dates put them among the others, but
    /// below `playing`, touching only their own orders.
    static func settle(
        _ entries: [QueueEntry],
        in stack: QueueStack,
        below playing: QueueEntry?,
        modelContext: ModelContext
    ) {
        let settling = Set(entries.map(ObjectIdentifier.init))
        let base = members(of: stack).filter { !settling.contains(ObjectIdentifier($0)) }
        guard let bottom = base.last else { return }
        let newestFirst = switch stack.order {
        case .oldestFirst: false
        case .newestFirst: true
        case .manual: listsNewestFirst(base)
        }
        let firstSlot = base.first === playing ? 1 : 0
        var result = base
        for entry in entries {
            let slot = dateSlot(
                of: entry,
                among: result,
                newestFirst: newestFirst,
                keepsUndatedLast: stack.order != .manual
            )
            result.insert(entry, at: max(firstSlot, slot))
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

    /// Sync can make a channel's stack twice, one on each device. Goes by name, as videos may not have
    /// arrived yet. Auto-filling ones stay.
    static func mergeAutoStacks(_ stacks: [QueueStack], modelContext: ModelContext) -> Bool {
        var seen = Set<PersistentIdentifier>()
        var changed = false
        for stack in stacks where !stack.isGone && stack.isAutoStack {
            guard let subscription = stack.subscription,
                  seen.insert(subscription.persistentModelID).inserted else { continue }
            changed = mergeDuplicates(of: subscription, modelContext: modelContext) || changed
        }
        return changed
    }

    @discardableResult
    static func mergeDuplicates(of subscription: Subscription, modelContext: ModelContext) -> Bool {
        let filled = channelStacks(of: subscription).filter { !members(of: $0).isEmpty }
        var changed = false
        for stacks in Dictionary(grouping: filled, by: \.name).values {
            guard let target = topmost(stacks) else { continue }
            for other in stacks where other !== target && !other.isAutoFilling {
                gather(members(of: other), into: target, modelContext: modelContext)
                changed = true
            }
        }
        return changed
    }

    /// Deletes the stacks this empties.
    static func gather(_ entries: [QueueEntry], into stack: QueueStack, modelContext: ModelContext) {
        let playing = fullQueue(modelContext).first
        add(entries, to: stack, modelContext: modelContext)
        settle(entries, in: stack, below: playing, modelContext: modelContext)
    }
}
