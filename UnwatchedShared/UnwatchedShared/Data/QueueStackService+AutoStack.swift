//
//  QueueStackService+AutoStack.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

/// What queueing a video of a channel with `Subscription.autoStack` does with the stack it belongs in.
public enum AutoStacking: Sendable {
    /// Leaves stacks alone, for undoing and for stacks made on purpose.
    case off
    /// The video joins the stack, and the stack goes where the video was put.
    case moveStack
    /// The video joins the stack where it is. Without a stack yet, one starts where the video was put.
    case joinInPlace
}

/// Entries joining one of a channel's stacks during one insertion.
struct AutoStackJoin {
    let stack: QueueStack
    let entries: [QueueEntry]
    let staysPut: Bool
}

extension QueueStackService {
    static func channelStacks(of subscription: Subscription) -> [QueueStack] {
        (subscription.queueStacks ?? []).filter { !$0.isGone }
    }

    static func topmost(_ stacks: [QueueStack]) -> QueueStack? {
        let tops = stacks.compactMap { stack in members(of: stack).first.map { (stack, $0.order) } }
        return tops.min { $0.1 < $1.1 }?.0 ?? stacks.first
    }

    /// Turning it on gathers the channel's queued videos that aren't in a stack: the parts of a series
    /// into its stack, the others into the channel's, `preferred` if given.
    public static func setAutoStack(
        _ isOn: Bool,
        for subscription: Subscription,
        preferring preferred: QueueStack? = nil,
        modelContext: ModelContext
    ) {
        subscription.autoStack = isOn
        guard isOn else {
            for stack in channelStacks(of: subscription) where !stack.isAutoFilling {
                stack.subscription = nil
                deleteIfEmpty(stack, modelContext: modelContext)
            }
            return
        }
        preferred?.subscription = subscription
        let queue = fullQueue(modelContext)
        let stacks = ChannelStacks(of: subscription, in: queue, modelContext: modelContext)
        if let preferred, !preferred.hasFixedName, !stacks.isSeriesStack(preferred) {
            preferred.name = nil
        }
        stacks.splitOffSeries(in: queue)

        let loose = queue.filter { $0.stack == nil && $0.video?.subscription === subscription }
        for (series, entries) in Dictionary(grouping: loose, by: stacks.series(of:)) {
            if let stack = stacks.stack(for: series) {
                gather(entries.filter { $0 !== queue.first }, into: stack, modelContext: modelContext)
            } else if let stack = createStack(with: entries, modelContext: modelContext) {
                stacks.claim(stack, for: series)
            }
        }
        mergeDuplicates(of: subscription, modelContext: modelContext)
    }

    /// Gives a series stack its series' name back, as an unnamed one counts as the channel's.
    public static func nameSeriesStack(_ stack: QueueStack, modelContext: ModelContext) {
        guard !stack.isGone, stack.name == nil, stack.isAutoStack, let subscription = stack.subscription else { return }
        _ = ChannelStacks(of: subscription, in: members(of: stack), modelContext: modelContext)
    }

    /// Puts entries of auto-stacked channels into their series' or channel's stack, before they're
    /// placed. A stack holding `playing` stays put.
    static func joinAutoStacks(
        _ entries: [QueueEntry],
        in queue: [QueueEntry],
        inPlace: Bool,
        modelContext: ModelContext
    ) -> (toPlace: [QueueEntry], joins: [AutoStackJoin]) {
        let joining = entries.filter { entry in
            guard entry.stack == nil, let subscription = entry.video?.subscription else { return false }
            return subscription.autoStack && !subscription.isWatchLater
        }
        var joins = [AutoStackJoin]()
        for (subscription, entries) in Dictionary(grouping: joining, by: \.video?.subscription) {
            guard let subscription else { continue }
            let stacks = ChannelStacks(of: subscription, in: queue + entries, modelContext: modelContext)
            let groups = Dictionary(grouping: entries, by: stacks.series(of:))
            stacks.splitOffSeries(groups.keys.compactMap { $0 }, in: queue)

            for (series, entries) in groups {
                let stack = stacks.stack(for: series) ?? stacks.newStack(for: series)
                let members = members(of: stack)
                joins.append(AutoStackJoin(
                    stack: stack,
                    entries: entries,
                    staysPut: !members.isEmpty && (inPlace || members.first === queue.first)
                ))
            }
        }
        for join in joins {
            for entry in join.entries { entry.stack = join.stack }
        }
        let staying = Set(joins.filter(\.staysPut).flatMap(\.entries).map(ObjectIdentifier.init))
        return (entries.filter { !staying.contains(ObjectIdentifier($0)) }, joins)
    }
}
