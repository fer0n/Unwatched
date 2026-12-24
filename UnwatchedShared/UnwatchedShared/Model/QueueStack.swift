//
//  QueueStack.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

@frozen public enum QueueStackOrder: Int, Codable, Sendable, CaseIterable, Identifiable {
    case manual = 0
    case oldestFirst = 1
    case newestFirst = 2

    public var id: Int { rawValue }
}

/// Queue entries kept next to each other in `QueueEntry.order`, shown as one row.
@Model
public final class QueueStack: CustomStringConvertible, Exportable {
    public typealias ExportType = SendableQueueStack

    public var name: String?
    /// Typed by the user or taken from a playlist, so new entries don't reset it.
    public var hasFixedName: Bool = false
    public var createdDate: Date?

    @Relationship(deleteRule: .nullify, inverse: \QueueEntry.stack)
    public var entries: [QueueEntry]? = []

    @Relationship(deleteRule: .nullify, inverse: \Subscription.queueStacks)
    public var subscription: Subscription?

    public var _order: Int = QueueStackOrder.manual.rawValue
    public var order: QueueStackOrder {
        get { QueueStackOrder(rawValue: _order) ?? .manual }
        set { _order = newValue.rawValue }
    }

    /// How many videos auto-fill keeps in the stack, `nil` when it doesn't fill.
    public var keepReady: Int?
    public var skipWatched: Bool = true
    /// The way auto-fill walks the show. Follows a sorted order, and is kept while the order is manual.
    public var fillsNewestFirst: Bool = false
    /// Where the walk starts until `fillCursorId` is found in the show's list.
    public var fillCursorDate: Date?
    /// An id, as channel lists only have rough dates.
    public var fillCursorId: String?
    /// Videos still to be filled in, as of the last fill.
    public var remainingCount: Int?

    public init(
        name: String? = nil,
        subscription: Subscription? = nil,
        order: QueueStackOrder = .manual,
        keepReady: Int? = nil,
        skipWatched: Bool = true
    ) {
        self.name = name
        self.subscription = subscription
        self._order = order.rawValue
        self.keepReady = keepReady
        self.skipWatched = skipWatched
        self.fillsNewestFirst = order == .newestFirst
        self.createdDate = .now
    }

    public var displayName: String {
        if let name, !name.isEmpty { return name }
        return automaticName
    }

    public var automaticName: String {
        if let subscription { return subscription.displayTitle }
        return Self.joined(sourceNames)
    }

    /// The channels and shows its entries come from, top first.
    public var sourceNames: [String] {
        Self.sourceNames(of: QueueStackService.members(of: self))
    }

    public static func sourceNames(of members: [QueueEntry]) -> [String] {
        var seen = Set<String>()
        return members
            .compactMap { $0.video?.sourceName ?? $0.video?.channelTitle }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public static func joined(_ sources: [String]) -> String {
        sources.prefix(2).joined(separator: ", ") + (sources.count > 2 ? "…" : "")
    }

    public func rename(to newName: String) {
        let newName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        name = newName.isEmpty ? nil : newName
        hasFixedName = !newName.isEmpty
    }

    public func resetGeneratedName() {
        if !hasFixedName && subscription == nil {
            name = nil
        }
    }

    public var isAutoFilling: Bool {
        subscription != nil && keepReady != nil
    }

    /// Videos of its subscription queued from now on join it.
    public var isAutoStack: Bool {
        subscription?.autoStack == true
    }

    /// `isDeleted` turns false again once the deletion is saved.
    public var isGone: Bool {
        isDeleted || modelContext == nil
    }

    public var pendingCount: Int {
        isAutoFilling ? remainingCount ?? 0 : 0
    }

    public var description: String {
        "QueueStack(\(displayName), \(entries?.count ?? 0) entries)"
    }

    public var videoIds: [String] {
        QueueStackService.members(of: self).compactMap { $0.youtubeId ?? $0.video?.youtubeId }
    }

    public var toExport: SendableQueueStack? {
        let videoIds = videoIds
        guard !videoIds.isEmpty || isAutoFilling else { return nil }
        return SendableQueueStack(
            name: name,
            hasFixedName: hasFixedName,
            createdDate: createdDate,
            videoIds: videoIds,
            subscriptionDuplicateKey: subscription?.duplicateKey,
            order: _order,
            keepReady: keepReady,
            skipWatched: skipWatched,
            fillsNewestFirst: fillsNewestFirst,
            fillCursorDate: fillCursorDate,
            fillCursorId: fillCursorId,
            remainingCount: remainingCount
        )
    }
}

public struct SendableQueueStack: Sendable, Codable, Hashable {
    public var name: String?
    public var hasFixedName: Bool
    public var createdDate: Date?
    public var videoIds: [String]
    public var subscriptionDuplicateKey: String?
    public var order: Int
    public var keepReady: Int?
    public var skipWatched: Bool
    public var fillsNewestFirst: Bool
    public var fillCursorDate: Date?
    public var fillCursorId: String?
    public var remainingCount: Int?
}
