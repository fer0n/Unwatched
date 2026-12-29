//
//  BackupRestorer+Library.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

extension BackupRestorer {
    // MARK: - Subscriptions

    static func isKept(_ sub: Subscription, without backup: UnwatchedBackup) -> Bool {
        backup.stacks == nil && sub.isArchived && sub.isFillingStack
    }

    func restoreSubscriptions(_ backup: UnwatchedBackup, existing: [Subscription]) -> [Subscription] {
        var all = existing
        var remaining = Dictionary(grouping: existing, by: \.duplicateKey)
        var restored = [String: Subscription]()

        for backupSub in backup.subscriptions {
            let key = backupSub.duplicateKey
            let model: Subscription
            if let key, let sameSub = restored[key] {
                model = sameSub
            } else if let key, let match = Self.withMostVideos(remaining[key]) {
                remaining[key]?.removeAll { $0.persistentModelID == match.persistentModelID }
                if mode == .replaceAll {
                    update(match, from: backupSub)
                }
                model = match
            } else {
                model = backupSub.toModel
                context.insert(model)
                all.append(model)
            }
            if let key {
                restored[key] = model
            }

            for video in backupSub.videosIds.compactMap({ videosByBackupId[$0] }) {
                let current = video.subscription?.persistentModelID
                if current != model.persistentModelID, mode == .replaceAll || current == nil {
                    video.subscription = model
                }
            }
        }

        if mode == .replaceAll {
            removeSubscriptions(remaining, restored, backup)
        }
        return all.filter { !$0.isDeleted }
    }

    private static func withMostVideos(_ subs: [Subscription]?) -> Subscription? {
        subs?.max { ($0.videos?.count ?? 0) < ($1.videos?.count ?? 0) }
    }

    private func removeSubscriptions(
        _ missing: [String?: [Subscription]],
        _ restored: [String: Subscription],
        _ backup: UnwatchedBackup
    ) {
        for (key, subs) in missing {
            let restoredCopy = key.flatMap { restored[$0] }
            for sub in subs {
                if let restoredCopy {
                    for video in sub.videos ?? [] {
                        video.subscription = restoredCopy
                    }
                    for stack in sub.queueStacks ?? [] {
                        stack.subscription = restoredCopy
                    }
                } else if Self.isKept(sub, without: backup) {
                    continue
                }
                context.delete(sub)
            }
        }
    }

    private func update(_ sub: Subscription, from backup: SendableSubscription) {
        set(sub, \.title, backup.title)
        set(sub, \.author, backup.author)
        set(sub, \.link, backup.link)
        set(sub, \.subscribedDate, backup.subscribedDate)
        set(sub, \.filterText, backup.filterText)
        // only backed up along with a filter
        if !backup.filterText.isEmpty {
            set(sub, \.allowOnMatch, backup.allowOnMatch)
        }
        set(sub, \.videoPlacement, backup.videoPlacement)
        set(sub, \.isArchived, backup.isArchived)
        set(sub, \.isPodcast, backup.isPodcast)
        set(sub, \.shortsSetting, backup.shortsSetting)
        set(sub, \.liveStreamSetting, backup.liveStreamSetting)
        set(sub, \.sponsorSegmentSetting, backup.sponsorSegmentSetting)
        set(sub, \.selfPromoSegmentSetting, backup.selfPromoSegmentSetting)
        set(sub, \.chapterGeneration, backup.chapterGeneration)
        set(sub, \.episodeLimit, backup.episodeLimit)
        set(sub, \.autoStack, backup.autoStack)
        set(sub, \.tint, backup.tint)
        set(sub, \.customSpeedSetting, backup.customSpeedSetting)
        set(sub, \.customAspectRatio, backup.customAspectRatio)
        set(sub, \.skipIntroSeconds, backup.skipIntroSeconds)
        set(sub, \.skipOutroSeconds, backup.skipOutroSeconds)
        set(sub, \.mostRecentVideoDate, backup.mostRecentVideoDate)
        set(sub, \.autoSkipChapterTitles, backup.autoSkipChapterTitles)
        fill(sub, \.youtubeChannelId, backup.youtubeChannelId)
        fill(sub, \.youtubePlaylistId, backup.youtubePlaylistId)
        fill(sub, \.youtubeUserName, backup.youtubeUserName)
        fill(sub, \.thumbnailUrl, backup.thumbnailUrl)
    }

    // MARK: - Tags

    func restoreTags(_ backup: UnwatchedBackup, _ subscriptions: [Subscription]) throws {
        var remaining = Dictionary(grouping: try context.fetch(FetchDescriptor<Tag>()), by: \.name)

        if let tags = backup.tags, !tags.isEmpty {
            let subscriptionsByKey = Dictionary(
                grouping: subscriptions.filter { $0.subscriptionKey != nil },
                by: { $0.subscriptionKey ?? "" }
            )

            for backupTag in tags {
                let model: Tag
                if let match = remaining[backupTag.name]?.first {
                    remaining[backupTag.name]?.removeFirst()
                    if mode == .replaceAll {
                        update(match, from: backupTag)
                    }
                    model = match
                } else {
                    model = backupTag.toModel
                    context.insert(model)
                }
                link(model, \.subscriptions, matching(backupTag.subscriptionKeys, subscriptionsByKey, for: model))
                // missing in backups from before videos could be tagged
                if let ids = backupTag.videoIds {
                    link(model, \.videos, ids.compactMap { videosByYoutubeId[$0] })
                }
                if let ids = backupTag.excludedVideoIds {
                    link(model, \.excludedVideos, ids.compactMap { videosByYoutubeId[$0] })
                }
            }
        }

        guard mode == .replaceAll else { return }
        for tag in remaining.values.joined() {
            context.delete(tag)
        }
    }

    /// A playlist can share its key with its channel, so the one already in the tag goes first.
    private func matching(
        _ keys: [String],
        _ subscriptionsByKey: [String: [Subscription]],
        for tag: Tag
    ) -> [Subscription] {
        let current = Set((tag.subscriptions ?? []).map(\.persistentModelID))
        var candidates = subscriptionsByKey
        return keys.compactMap { key in
            guard var subs = candidates[key], !subs.isEmpty else { return nil }
            let match = subs.remove(at: subs.firstIndex { current.contains($0.persistentModelID) } ?? 0)
            candidates[key] = subs
            return match
        }
    }

    private func update(_ tag: Tag, from backup: SendableTag) {
        let restored = backup.toModel
        set(tag, \.order, restored.order)
        set(tag, \.createdDate, restored.createdDate)
        set(tag, \.symbol, restored.symbol)
        set(tag, \.quickSwitch, restored.quickSwitch)
        set(tag, \.mode, restored.mode)
        set(tag, \.podcasts, restored.podcasts)
        set(tag, \.continuousPlay, restored.continuousPlay)
        set(tag, \.suggestVideos, restored.suggestVideos)
        set(tag, \.seekSeconds, restored.seekSeconds)
        set(tag, \.playbackSpeed, restored.playbackSpeed)
        set(tag, \.playerType, restored.playerType)
    }

    private func link<T: PersistentModel>(
        _ tag: Tag,
        _ members: ReferenceWritableKeyPath<Tag, [T]?>,
        _ wanted: [T]
    ) {
        let current = tag[keyPath: members] ?? []
        let currentIds = Set(current.map(\.persistentModelID))
        let wantedIds = Set(wanted.map(\.persistentModelID))
        switch mode {
        case .replaceAll:
            if currentIds != wantedIds {
                tag[keyPath: members] = wanted
            }
        case .addMissing:
            let missing = wanted.filter { !currentIds.contains($0.persistentModelID) }
            if !missing.isEmpty {
                tag[keyPath: members] = current + missing
            }
        }
    }

    // MARK: - Statistics

    func restoreStatistics(_ backup: UnwatchedBackup) throws {
        // can be turned off for backups
        guard let statistics = backup.channelStatistics, !statistics.isEmpty else { return }

        var remaining = Dictionary(grouping: try context.fetch(FetchDescriptor<WatchTimeEntry>())) {
            WatchTimeKey(channelId: $0.channelId, date: $0.date)
        }
        var restored = Set<WatchTimeKey>()
        let packed = mode == .replaceAll
            ? []
            : Set(try WatchTimeMonth.packedEntries(in: context).map { WatchTimeKey($0) })

        for channel in statistics {
            // the longer one counts if a day is there twice, as in the dedupe
            for day in channel.entries.sorted(by: { $0.time > $1.time }) {
                let key = WatchTimeKey(channelId: channel.channelId, date: day.date)
                guard restored.insert(key).inserted else { continue }

                if let match = remaining[key]?.max(by: { $0.watchTime < $1.watchTime }) {
                    remaining[key]?.removeAll { $0.persistentModelID == match.persistentModelID }
                    if mode == .replaceAll {
                        set(match, \.watchTime, day.time)
                        set(match, \.finishedCount, day.finished ?? 0)
                    }
                    fill(match, \.channelName, channel.channelName)
                } else if packed.contains(key) {
                    continue
                } else {
                    context.insert(WatchTimeEntry(
                        date: day.date,
                        channelId: channel.channelId,
                        watchTime: day.time,
                        channelName: channel.channelName,
                        finishedCount: day.finished ?? 0
                    ))
                }
            }
        }

        guard mode == .replaceAll else { return }
        try context.fetch(FetchDescriptor<WatchTimeMonth>()).forEach(context.delete)
        for entry in remaining.values.joined() {
            context.delete(entry)
        }
    }
}
