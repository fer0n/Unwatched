//
//  QueueStackService+AutoFill.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

extension Subscription {
    public var isFillingStack: Bool {
        queueStacks?.contains(where: \.isAutoFilling) ?? false
    }
}

extension QueueStackService {
    /// - Parameter newestFirst: for a stack in manual order, `nil` goes by its videos' dates.
    public static func startFilling(
        _ stack: QueueStack,
        from subscription: Subscription,
        keepReady: Int,
        newestFirst: Bool? = nil
    ) {
        let datesRunNewestFirst = fillOrder(of: stack) == .newestFirst
        stack.fillsNewestFirst = stack.order == .manual ? newestFirst ?? datesRunNewestFirst : datesRunNewestFirst
        stack.subscription = subscription
        stack.keepReady = keepReady
        if !stack.hasFixedName {
            stack.name = nil
        }
        restartWalk(of: stack)
    }

    /// Which way a stack walks its show, or would: its order, or the way its dates run when that's manual.
    public static func fillOrder(of stack: QueueStack) -> QueueStackOrder {
        if stack.isAutoFilling { return stack.fillsNewestFirst ? .newestFirst : .oldestFirst }
        guard stack.order == .manual else { return stack.order }
        return listsNewestFirst(members(of: stack)) ? .newestFirst : .oldestFirst
    }

    public static func stopFilling(_ stack: QueueStack, modelContext: ModelContext) {
        stack.keepReady = nil
        if !stack.isAutoStack {
            stack.subscription = nil
        }
        stack.remainingCount = nil
        stack.fillCursorId = nil
        stack.fillCursorDate = nil
        if !isSorted(members(of: stack), by: stack.order) {
            stack.order = .manual
        }
        nameSeriesStack(stack, modelContext: modelContext)
        deleteIfEmpty(stack, modelContext: modelContext)
    }

    static func listsNewestFirst(_ members: [QueueEntry]) -> Bool {
        let dates = members.compactMap(\.video?.publishedDate)
        guard let first = dates.first, let last = dates.last else { return false }
        return first > last
    }

    /// Continues past the furthest member, also once the stack has run empty.
    private static func restartWalk(of stack: QueueStack) {
        let members = members(of: stack)
        let ownMembers = members.filter { $0.video?.subscription === stack.subscription }
        let isPlaylist = stack.subscription?.youtubePlaylistId != nil
        let isStarting = ownMembers.isEmpty && stack.fillCursorId == nil
        let walked = isPlaylist || isStarting ? members : ownMembers
        let videos = sortedByDate(walked, stack.fillsNewestFirst ? .newestFirst : .oldestFirst).compactMap(\.video)
        guard let furthest = videos.last(where: { $0.publishedDate != nil }) ?? videos.last else { return }
        stack.fillCursorId = furthest.youtubeId
        stack.fillCursorDate = furthest.publishedDate
        stack.remainingCount = nil
    }

    /// Turns an auto-filling stack's walk around, to carry on from its furthest member the other way.
    public static func setFillDirection(newestFirst: Bool, of stack: QueueStack) {
        guard stack.fillsNewestFirst != newestFirst else { return }
        stack.fillsNewestFirst = newestFirst
        if stack.isAutoFilling {
            restartWalk(of: stack)
        }
    }
}
