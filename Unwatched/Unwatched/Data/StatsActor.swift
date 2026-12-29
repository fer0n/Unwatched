//
//  StatsActor.swift
//  Unwatched
//

import SwiftData
import Foundation
import UnwatchedShared

/// Watch time accumulated for one video on one (GMT-normalized) day, before it has been
/// resolved to the channel row it will be written to.
struct PendingWatchTime: Hashable, Sendable {
    let videoId: String
    let day: Date
}

private struct WatchTimeBucket: Hashable {
    let channelId: String
    let day: Date
}

actor StatsActor: SharedContextActor {
    func getStats() throws -> [SendableWatchTimeEntry] {
        let entries = try WatchTimeMonth.allEntries(in: modelContext)

        // Fetch all subscriptions to map channel IDs to names
        let subDescriptor = FetchDescriptor<Subscription>()
        let subscriptions = try modelContext.fetch(subDescriptor)

        var channelNames: [String: String] = [:]
        for sub in subscriptions where sub.youtubePlaylistId != nil {
            if let channelId = sub.youtubeChannelId {
                channelNames[channelId] = sub.title
            }
        }
        for entry in entries where !entry.channelName.isEmpty {
            channelNames[entry.channelId] = entry.channelName
        }
        for sub in subscriptions where sub.youtubePlaylistId == nil {
            // podcasts have no channel id and are keyed by their feed instead
            if let key = sub.isPodcast ? sub.subscriptionKey : sub.youtubeChannelId {
                channelNames[key] = sub.title
            }
        }

        return entries.map { entry in
            SendableWatchTimeEntry(
                date: entry.date,
                channelId: entry.channelId,
                channelName: channelNames[entry.channelId] ?? entry.channelId,
                watchTime: entry.watchTime,
                finishedCount: entry.finishedCount
            )
        }
    }

    func getChannelImages() throws -> [String: StatsChannelImage] {
        let subscriptions = try modelContext.fetch(FetchDescriptor<Subscription>())
        var images: [String: StatsChannelImage] = [:]
        for sub in subscriptions where sub.youtubePlaylistId == nil {
            guard let key = sub.isPodcast ? sub.subscriptionKey : sub.youtubeChannelId else { continue }
            images[key] = StatsChannelImage(
                thumbnailUrl: sub.thumbnailUrl,
                isPodcast: sub.isPodcast,
                tint: sub.tint
            )
        }
        return images
    }

    func getTagChannels() throws -> [TagChannels] {
        let tags = try modelContext.fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\.order)]))
        let untaggedExceptions = channelKeys(Tag.coveredSubscriptions(tags))
        return tags.enumerated().map { index, tag in
            TagChannels(
                id: String(index),
                name: tag.name,
                symbol: tag.displaySymbol,
                channelIds: tag.mode == .untagged ? untaggedExceptions : channelKeys(tag.subscriptions ?? []),
                isExcluding: tag.mode != .include,
                podcasts: tag.effectivePodcasts(in: tags)
            )
        }
    }

    private func channelKeys(_ subscriptions: [Subscription]) -> Set<String> {
        Set(subscriptions.compactMap { $0.isPodcast ? $0.subscriptionKey : $0.youtubeChannelId })
    }

    func addWatchTime(_ pending: [PendingWatchTime: TimeInterval]) throws {
        guard !pending.isEmpty else { return }

        // Resolve to channels first: several videos, and several days' worth of them, can collapse
        // onto the same (channel, day) row, which should only be fetched and bumped once.
        var channels = [String: StatsChannel?]()
        var channelNames = [String: String]()
        var buckets = [WatchTimeBucket: TimeInterval]()

        for (key, duration) in pending {
            let channel: StatsChannel?
            if let cached = channels[key.videoId] {
                channel = cached
            } else {
                channel = try fetchChannel(videoId: key.videoId)
                channels[key.videoId] = channel
            }
            guard let channel else { continue }
            channelNames[channel.id] = channelNames[channel.id] ?? channel.name
            buckets[WatchTimeBucket(channelId: channel.id, day: key.day), default: 0] += duration
        }

        guard !buckets.isEmpty else { return }

        for (bucket, duration) in buckets {
            let channelId = bucket.channelId
            let day = bucket.day
            let entryFetch = FetchDescriptor<WatchTimeEntry>(
                predicate: #Predicate { $0.channelId == channelId && $0.date == day }
            )
            // Duplicates exist until CleanupService merges them; the largest is the accumulated one
            let channelName = channelNames[channelId]
            if let entry = try modelContext.fetch(entryFetch).max(by: { $0.watchTime < $1.watchTime }) {
                entry.watchTime += duration
                if entry.channelName == nil, let channelName {
                    entry.channelName = channelName
                }
            } else {
                let packed = WatchTimeMonth.packedEntry(WatchTimeKey(channelId: channelId, date: day), in: modelContext)
                modelContext.insert(WatchTimeEntry(
                    date: day,
                    channelId: channelId,
                    watchTime: (packed?.watchTime ?? 0) + duration,
                    channelName: channelName,
                    finishedCount: packed?.finishedCount ?? 0
                ))
            }
        }
        try modelContext.save()
    }

    private func fetchChannel(videoId: String) throws -> StatsChannel? {
        var videoFetch = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == videoId })
        videoFetch.fetchLimit = 1
        return try modelContext.fetch(videoFetch).first?.statsChannel
    }

    func deleteStats(from startDate: Date, to endDate: Date, channelId: String?) throws {
        let descriptor: FetchDescriptor<WatchTimeEntry>
        if let channelId {
            descriptor = FetchDescriptor<WatchTimeEntry>(
                predicate: #Predicate { $0.date >= startDate && $0.date < endDate && $0.channelId == channelId }
            )
        } else {
            descriptor = FetchDescriptor<WatchTimeEntry>(
                predicate: #Predicate { $0.date >= startDate && $0.date < endDate }
            )
        }

        let entries = try modelContext.fetch(descriptor)
        for entry in entries {
            modelContext.delete(entry)
        }
        try WatchTimeMonth.editEntries(in: modelContext) { entry in
            let isDeleted = entry.date >= startDate && entry.date < endDate
                && (channelId == nil || entry.channelId == channelId)
            return isDeleted ? nil : entry
        }
        try modelContext.save()
    }
}
