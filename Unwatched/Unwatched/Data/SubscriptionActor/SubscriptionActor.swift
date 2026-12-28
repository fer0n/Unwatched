//
//  SubscriptionManager.swift
//  Unwatched
//

import Foundation
import SwiftData
import OSLog
import UnwatchedShared

actor SubscriptionActor: SharedContextActor {
    var imageUrlsToBeDeleted = [URL]()

    func getActiveSubscriptions(
        _ searchText: String,
        _ sort: [SortDescriptor<Subscription>]
    ) -> [SendableSubscription] {
        let fetch = FetchDescriptor<Subscription>(
            predicate: #Predicate {
                $0.isArchived == false && (searchText.isEmpty || $0.title.localizedStandardContains(searchText))
            },
            sortBy: sort
        )
        let subs = try? modelContext.fetch(fetch)
        return subs?.compactMap { $0.toExport } ?? []
    }

    func getActiveSubscriptionCount() -> Int? {
        let fetch = FetchDescriptor<Subscription>(
            predicate: #Predicate {
                $0.isArchived == false
            }
        )
        return try? modelContext.fetchCount(fetch)
    }

    func getActivePodcastSubscriptionCount() -> Int? {
        let fetch = FetchDescriptor<Subscription>(
            predicate: #Predicate {
                $0.isArchived == false && $0.isPodcast == true
            }
        )
        return try? modelContext.fetchCount(fetch)
    }

    /// Keys mirror `SUBSCRIPTION_SETTINGS` in cloudflare-worker/src/dashboard/settings.js.
    func getSubscriptionSettingCounts() -> [String: Int]? {
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { $0.isArchived == false })
        guard let subs = try? modelContext.fetch(fetch) else { return nil }
        var counts = [String: Int]()
        for sub in subs {
            let changed: [(String, Bool)] = [
                ("speed", sub.customSpeedSetting != nil),
                ("placement", sub.videoPlacement != .defaultPlacement),
                ("episodeLimit", sub.episodeLimit != nil),
                ("shorts", sub.shortsSetting != .defaultSetting),
                ("liveStreams", sub.liveStreamSetting != .defaultSetting),
                ("skipIntro", (sub.skipIntroSeconds ?? 0) > 0),
                ("skipOutro", (sub.skipOutroSeconds ?? 0) > 0),
                ("autoSkip", !(sub.autoSkipChapterTitles ?? []).isEmpty),
                ("sponsor", sub.sponsorSegmentSetting != nil),
                ("selfPromo", sub.selfPromoSegmentSetting != nil),
                ("chapterGeneration", sub.chapterGeneration != nil),
                ("titleFilter", !sub.filterText.isEmpty)
            ]
            for (key, isChanged) in changed where isChanged {
                counts[key, default: 0] += 1
            }
        }
        return counts
    }

    func unarchive(_ sub: Subscription) {
        sub.isArchived = false
        sub.subscribedDate = .now
    }

    func subscribeTo(_ info: SubscriptionInfo?, _ subsciptionId: PersistentIdentifier?) async throws {
        // check if it already exists, if it does, subscribe
        if let id = subsciptionId, let sub = self[id, as: Subscription.self] {
            unarchive(sub)
            Log.refresh.info("successfully subscribed via subId")
            try modelContext.save()
            return
        }

        guard var info, info.playlistId != nil || info.channelId != nil || info.userName != nil else {
            throw SubscriptionError.noInfoFoundToSubscribeTo
        }

        if unarchiveIfAlreadySubscribed(info) {
            try modelContext.save()
            return
        }

        if info.playlistId == YoutubeUrlParser.watchLaterPlaylistId {
            info.title = String(localized: "watchLater")
            try await addSubscriptionWithoutRSS(info)
            return
        }

        // if it doesn't exist get url and run the regular subscription flow
        info.rssFeedUrl = await info.getRssFeedUrl()
        if info.rssFeedUrl == nil {
            throw SubscriptionError.notSupported
        }

        let subStates = try await addSubscriptions(subscriptionInfo: [info])
        if let first = subStates.first, !(first.success || first.alreadyAdded) {
            guard info.title != nil, info.channelId != nil || info.playlistId != nil else {
                throw SubscriptionError.couldNotSubscribe(first.error ?? "unknown")
            }
            Log.refresh.info("subscribeTo: feed failed (\(first.error ?? "unknown")), subscribing without it")
            try await addSubscriptionWithoutRSS(info)
            return
        }
        try modelContext.save()
    }

    func subscribeToWatchLater(placement: VideoPlacement) async throws {
        let playlistId = YoutubeUrlParser.watchLaterPlaylistId
        try await subscribeTo(SubscriptionInfo(playlistId: playlistId), nil)
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { $0.youtubePlaylistId == playlistId })
        try modelContext.fetch(fetch).forEach { $0.videoPlacement = placement }
        try modelContext.save()
    }

    /// Returns true if a match was found, meaning the caller shouldn't insert a new row.
    private func unarchiveIfAlreadySubscribed(_ info: SubscriptionInfo) -> Bool {
        var fetch: FetchDescriptor<Subscription>
        if let playlistId = info.playlistId {
            fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                $0.youtubePlaylistId == playlistId
            })
        } else if let channelId = info.channelId {
            fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                $0.youtubePlaylistId == nil && $0.youtubeChannelId == channelId
            })
        } else if let userName = info.userName {
            fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                $0.youtubePlaylistId == nil && $0.youtubeUserName == userName
            })
        } else {
            return false
        }
        fetch.fetchLimit = 1
        guard let existing = try? modelContext.fetch(fetch).first else {
            return false
        }
        unarchive(existing)
        return true
    }

    func addSubscriptions(
        subscriptionInfo: [SubscriptionInfo] = [],
        sendableSubs: [SendableSubscription] = []
    ) async throws -> [SubscriptionState] {
        var results = [(state: SubscriptionState, inserted: Subscription?)]()
        Log.refresh.info("addSubscriptions")
        let hadNoPodcasts = hasNoPodcasts()
        try await withThrowingTaskGroup(of: (SubscriptionState, SendableSubscription?).self) { group in
            if !subscriptionInfo.isEmpty {
                for info in subscriptionInfo {
                    if let url = await info.getRssFeedUrl() ?? info.url {
                        group.addTask {
                            var (subState, sendableSub) = await self.loadSubscriptionInfo(
                                from: url,
                                unarchiveSubIfAvailable: true
                            )
                            if let sub = sendableSub {
                                sendableSub = SubscriptionActor.mergeSubscriptionInfoAndSendableSub(info, sub)
                            }
                            sendableSub = await SubscriptionActor.enrichThumbnail(sendableSub)
                            return (subState, sendableSub)
                        }
                    } else {
                        Log.refresh.warning("channel info has no url")
                        throw SubscriptionError.noInfoFoundToSubscribeTo
                    }
                }
            } else if !sendableSubs.isEmpty {
                for sub in sendableSubs {
                    group.addTask {
                        let (subState, verified) = await self.verifySubscriptionInfo(
                            sub, unarchiveSubIfAvailable: true
                        )
                        return (subState, await SubscriptionActor.enrichThumbnail(verified))
                    }
                }
            }

            for try await (subState, sendableSub) in group {
                let sub = sendableSub?.createSubscription()
                if let sub {
                    modelContext.insert(sub)
                }
                results.append((subState, sub))
            }
        }
        if hadNoPodcasts && results.contains(where: { $0.inserted?.isPodcast == true }) {
            setUpFirstPodcast()
        }
        try modelContext.save()
        return results.map { state, sub in
            var state = state
            if let sub {
                state.subscriptionId = sub.persistentModelID
            }
            return state
        }
    }

    /// Best-effort: the owner's avatar when the feed had none
    static func enrichThumbnail(_ sub: SendableSubscription?) async -> SendableSubscription? {
        guard var sub, sub.thumbnailUrl == nil, !sub.isPodcast else {
            return sub
        }
        let owner = await ownerAvatar(channelId: sub.youtubeChannelId, playlistId: sub.youtubePlaylistId)
        sub.youtubeChannelId = sub.youtubeChannelId ?? owner.channelId
        sub.thumbnailUrl = owner.avatar
        return sub
    }

    private static func mergeSubscriptionInfoAndSendableSub(
        _ info: SubscriptionInfo,
        _ sendableSub: SendableSubscription) -> SendableSubscription {
        var sub = sendableSub
        sub.link = sub.link ?? info.rssFeedUrl
        sub.youtubeChannelId = sub.youtubeChannelId ?? info.channelId
        sub.youtubeUserName = sub.youtubeUserName ?? info.userName
        sub.thumbnailUrl = sub.thumbnailUrl ?? info.imageUrl
        return sub
    }

    static func getSubscription(url: URL,
                                channelId: String? = nil,
                                userName: String? = nil,
                                playlistId: String? = nil) async throws -> SendableSubscription? {
        let feedUrl = try await SubscriptionActor.getChannelFeedFromUrl(url: url,
                                                                        channelId: channelId,
                                                                        userName: userName,
                                                                        playlistId: playlistId)
        Log.refresh.info("getSubscription, feed: \(feedUrl.absoluteString)")
        var sendableSub = try await loadFeedSubscription(feedUrl)
        sendableSub.youtubeUserName = sendableSub.youtubeUserName ?? userName
        return sendableSub
    }

    static func getChannelFeedFromUrl(
        url: URL,
        channelId: String?,
        userName: String?,
        playlistId: String?
    ) async throws -> URL {
        Log.refresh.info("getChannelFeedFromUrl: \(url.absoluteString)")
        if UrlService.isYoutubeFeedUrl(url: url) {
            return url
        }
        if let playlistId, let feedUrl = try? UrlService.getPlaylistFeedUrl(playlistId) {
            return feedUrl
        }
        if let channelId {
            return try UrlService.getFeedUrlFromChannelId(channelId)
        }
        guard let userName else {
            throw SubscriptionError.failedGettingChannelIdFromUsername("Username was empty")
        }
        let loadedChannelId = try await YoutubeDataAPI.getYtChannelId(from: userName)
        return try UrlService.getFeedUrlFromChannelId(loadedChannelId)
    }

    func addSubscriptionWithoutRSS(_ info: SubscriptionInfo) async throws {
        guard let title = info.title,
              info.channelId != nil || info.playlistId != nil else {
            throw SubscriptionError.noInfoFoundToSubscribeTo
        }
        if unarchiveIfAlreadySubscribed(info) {
            try modelContext.save()
            return
        }
        let rssFeedUrl = await info.getRssFeedUrl()
        var sendableSub = SendableSubscription(
            link: rssFeedUrl,
            title: title,
            youtubeChannelId: info.channelId,
            youtubePlaylistId: info.playlistId,
            youtubeUserName: info.userName,
            thumbnailUrl: info.imageUrl
        )
        sendableSub = await SubscriptionActor.enrichThumbnail(sendableSub) ?? sendableSub
        let sub = sendableSub.createSubscription()
        modelContext.insert(sub)
        try modelContext.save()
    }

    // MARK: - Podcasts

    /// Podcast shows are matched on their feed URL: there's no channel id to key them by.
    func getPodcast(_ feedUrl: URL) -> Subscription? {
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { $0.isPodcast == true })
        let subs = try? modelContext.fetch(fetch)
        return subs?.first { $0.link == feedUrl }
    }

    func isPodcastSubscribed(_ feedUrl: URL) -> Bool {
        getPodcast(feedUrl)?.isArchived == false
    }

    func subscribeToPodcast(_ sendableSub: SendableSubscription) throws {
        guard let feedUrl = sendableSub.link else {
            throw SubscriptionError.noInfoFoundToSubscribeTo
        }
        if let existing = getPodcast(feedUrl) {
            unarchive(existing)
        } else {
            if hasNoPodcasts() {
                setUpFirstPodcast()
            }
            var sub = sendableSub
            sub.isPodcast = true
            modelContext.insert(sub.createSubscription())
        }
        try modelContext.save()
    }

    func unsubscribeFromPodcast(_ feedUrl: URL) throws {
        guard let sub = getPodcast(feedUrl) else {
            return
        }
        try deleteSubscriptions([sub])
        try modelContext.save()
    }

    func getAllFeedUrls(_ kind: SubscriptionExportKind) throws -> [(title: String, link: URL?)] {
        let predicate = #Predicate<Subscription> { $0.isArchived == false }
        let fetchDescriptor = FetchDescriptor<Subscription>(predicate: predicate)
        let subs = try modelContext.fetch(fetchDescriptor)
        return subs
            .filter { kind.includes(isPodcast: $0.isPodcast) }
            .map { (title: $0.title, link: $0.link) }
    }

    func unsubscribe(_ channelId: String?, playlistId: String?) throws {
        if channelId == nil && playlistId == nil {
            throw SubscriptionError.noInfoFoundToUnsubscribe
        }

        var subs: [Subscription] = []
        if let playlistId {
            let fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                $0.youtubePlaylistId == playlistId
            })
            subs = try modelContext.fetch(fetch)
        } else if let channelId {
            let fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                $0.youtubePlaylistId == nil && $0.youtubeChannelId == channelId
            })
            subs = try modelContext.fetch(fetch)
        }

        try deleteSubscriptions(subs)
        try modelContext.save()
    }

    func deleteSubscriptions(_ subscriptionIds: [PersistentIdentifier]) throws {
        let subs = subscriptionIds.compactMap { self[$0, as: Subscription.self] }
        try deleteSubscriptions(subs)
        try modelContext.save()
    }

    private func deleteSubscriptions(_ subscriptions: [Subscription]) throws {
        for subscription in subscriptions {
            if subscription.isPodcast, let feedUrl = subscription.link {
                PodcastEpisodeCache.delete(feedUrl: feedUrl)
            }
            if subscription.youtubePlaylistId == nil, let channelId = subscription.youtubeChannelId {
                _ = FeedFallbackState.finish(channelId: channelId)
            }
            var isInUse = subscription.isFillingStack
            var videosToDelete: [Video] = []
            for video in subscription.videos ?? [] {
                if video.queueEntry == nil &&
                    video.watchedDate == nil &&
                    video.bookmarkedDate == nil {
                    videosToDelete.append(video)
                } else {
                    isInUse = true
                }
            }
            CleanupService.deleteVideos(videosToDelete, save: false, modelContext)
            if isInUse {
                subscription.mostRecentVideoDate = nil
                subscription.isArchived = true
            } else {
                modelContext.delete(subscription)
            }
        }
    }
}
