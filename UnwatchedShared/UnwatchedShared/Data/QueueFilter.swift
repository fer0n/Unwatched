//
//  QueueFilter.swift
//  UnwatchedShared
//

import Foundation
import SwiftData
import SwiftUI

/// Which slice of the queue a read or a write applies to. Every queue read goes through here.
public struct QueueFilter: Hashable, Sendable {
    /// `nil` is the whole queue.
    public let subscriptionIds: [PersistentIdentifier]?

    public let videoIds: [String]

    /// Videos whose channel match doesn't count.
    public let channelExceptionIds: [String]

    public let isExcluding: Bool

    public let podcasts: TagPodcasts

    public static let all = QueueFilter(subscriptionIds: nil)

    public init(
        subscriptionIds: [PersistentIdentifier]?,
        videoIds: [String] = [],
        channelExceptionIds: [String] = [],
        isExcluding: Bool = false,
        podcasts: TagPodcasts = .listed
    ) {
        self.subscriptionIds = subscriptionIds
        self.videoIds = videoIds
        self.channelExceptionIds = channelExceptionIds
        self.isExcluding = isExcluding
        self.podcasts = podcasts
    }

    /// - Parameter tags: every tag, for what an `untagged` tag measures against.
    public init(tag: Tag?, in tags: [Tag]) {
        guard let tag else {
            self = .all
            return
        }
        let podcasts = tag.effectivePodcasts(in: tags)
        switch tag.mode {
        case .include:
            self.init(tag.subscriptions, tag.videos, exceptions: tag.excludedVideos, podcasts: podcasts)
        case .exclude:
            self.init(tag.subscriptions, tag.videos, isExcluding: true, podcasts: podcasts)
        case .untagged:
            self.init(
                Tag.coveredSubscriptions(tags),
                Tag.coveredVideos(tags),
                exceptions: Tag.releasedVideos(tags),
                isExcluding: true,
                podcasts: podcasts
            )
        }
    }

    private init(
        _ subscriptions: [Subscription]?,
        _ videos: [Video]?,
        exceptions: [Video]? = nil,
        isExcluding: Bool = false,
        podcasts: TagPodcasts
    ) {
        self.init(
            subscriptionIds: (subscriptions ?? []).map(\.persistentModelID),
            videoIds: (videos ?? []).map(\.youtubeId),
            channelExceptionIds: (exceptions ?? []).map(\.youtubeId),
            isExcluding: isExcluding,
            podcasts: podcasts
        )
    }

    public init(_ selection: QueueTagSelection, _ tags: [Tag]) {
        switch selection {
        case .all:
            self = .all
        case .tag:
            self.init(tag: selection.tag(in: tags), in: tags)
        }
    }

    /// Resolves a selection without a `Tag` query at hand.
    public init(_ selection: QueueTagSelection, _ context: ModelContext) {
        guard let id = selection.tagId,
              let tag: Tag = context.existingModel(for: id) else {
            self = .all
            return
        }
        let tags = tag.mode == .untagged ? (try? context.fetch(FetchDescriptor<Tag>())) ?? [] : []
        self.init(tag: tag, in: tags)
    }

    public var isActive: Bool {
        subscriptionIds != nil
    }

    public func descriptor(limit: Int? = nil) -> FetchDescriptor<QueueEntry> {
        var descriptor = FetchDescriptor<QueueEntry>(
            predicate: predicate,
            sortBy: [SortDescriptor(\QueueEntry.order)]
        )
        descriptor.fetchLimit = limit
        descriptor.relationshipKeyPathsForPrefetching = [\.stack]
        return descriptor
    }

    private var predicate: Predicate<QueueEntry>? {
        guard let slice = slicePredicate else { return nil }
        switch podcasts {
        case .listed:
            return slice
        case .all:
            return #Predicate<QueueEntry> { entry in
                (entry.video.flatMap { video in video.mediaUrl != nil } ?? false) || slice.evaluate(entry)
            }
        case .hidden:
            return #Predicate<QueueEntry> { entry in
                (entry.video.flatMap { video in video.mediaUrl == nil } ?? true) && slice.evaluate(entry)
            }
        }
    }

    /// `flatMap`, not optional chaining: only that shape translates to a plain `IN`.
    private var slicePredicate: Predicate<QueueEntry>? {
        guard let subscriptionIds else { return nil }
        let isExcluding = isExcluding
        let videoIds = videoIds
        let exceptionIds = channelExceptionIds
        guard exceptionIds.isEmpty else {
            return #Predicate<QueueEntry> { entry in
                (entry.video.flatMap { video in
                    ((video.subscription.flatMap { subscription in
                        subscriptionIds.contains(subscription.persistentModelID)
                    } ?? false) && !exceptionIds.contains(video.youtubeId))
                        || videoIds.contains(video.youtubeId)
                } ?? false) != isExcluding
            }
        }
        guard !videoIds.isEmpty else {
            return #Predicate<QueueEntry> { entry in
                (entry.video.flatMap { video in
                    video.subscription.flatMap { subscription in
                        subscriptionIds.contains(subscription.persistentModelID)
                    } ?? false
                } ?? false) != isExcluding
            }
        }
        return #Predicate<QueueEntry> { entry in
            (entry.video.flatMap { video in
                (video.subscription.flatMap { subscription in
                    subscriptionIds.contains(subscription.persistentModelID)
                } ?? false) || videoIds.contains(video.youtubeId)
            } ?? false) != isExcluding
        }
    }

    public func entries(_ context: ModelContext, limit: Int? = nil) -> [QueueEntry] {
        (try? context.fetch(descriptor(limit: limit))) ?? []
    }

    public func videos(_ context: ModelContext, limit: Int? = nil) -> [Video] {
        entries(context, limit: limit).compactMap(\.video)
    }

    /// The single definition of "next up", so the prefetch and the switch can't disagree.
    ///
    /// - Parameter entries: already filtered, and no shorter than two rows unless the slice is.
    public func nextVideo(skipping currentYoutubeId: String?, in entries: [QueueEntry]) -> Video? {
        let first = entries.first?.video
        let second = entries.count > 1 ? entries[1].video : nil
        if first?.youtubeId == currentYoutubeId && second?.youtubeId == currentYoutubeId {
            return nil
        }
        return first?.youtubeId != currentYoutubeId ? first : second
    }

    public func nextVideo(skipping currentYoutubeId: String?, _ context: ModelContext) -> Video? {
        nextVideo(skipping: currentYoutubeId, in: entries(context, limit: 2))
    }

    public func randomVideo(skipping currentYoutubeId: String?, _ context: ModelContext) -> Video? {
        videos(context)
            .filter { $0.youtubeId != currentYoutubeId }
            .randomElement()
    }

    public func isEmpty(_ context: ModelContext) -> Bool {
        entries(context, limit: 1).isEmpty
    }

    /// Ask *before* changing the queue: once the entry is gone there is nothing to compare.
    public func isTopOfQueue(order: Int?, _ context: ModelContext) -> Bool {
        guard let order, let top = entries(context, limit: 1).first else { return false }
        return top.order == order
    }
}

private struct QueueFilterKey: EnvironmentKey {
    static let defaultValue: QueueFilter = .all
}

public extension EnvironmentValues {
    /// Set by the queue screen so its actions operate on the rows the user can see.
    var queueFilter: QueueFilter {
        get { self[QueueFilterKey.self] }
        set { self[QueueFilterKey.self] = newValue }
    }
}
