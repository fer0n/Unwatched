//
//  VideoActor+Subscriptions.swift
//  Unwatched
//

import SwiftData
import Synchronization
import SwiftUI
import Observation
import OSLog
import UnwatchedShared

// Subscriptions
extension VideoActor {
    private static let avatarLookups = Mutex<Set<String>>([])

    /// Fetch the existing Subscription via SendableSubscription's persistentId
    func getSubscription(via sub: SendableSubscription) -> Subscription? {
        if let subId = sub.persistentId, let modelSub: Subscription = modelContext.resolvedModel(withID: subId) {
            return modelSub
        }
        Log.refresh.info("subscription does not exist: \(sub.title)")
        return nil
    }

    func subscriptionExists(_ channelId: String) throws -> Subscription? {
        var fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
            $0.youtubePlaylistId == nil && $0.youtubeChannelId == channelId
        })
        fetch.fetchLimit = 1
        if let subs = try? modelContext.fetch(fetch) {
            if let sub = subs.first {
                return sub
            }
        }
        return nil
    }

    func getAllActiveSubscriptions() throws -> [Subscription] {
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { $0.isArchived == false })
        return try modelContext.fetch(fetch)
    }

    func fetchSubscriptions(_ subscriptionIds: [PersistentIdentifier]?) throws -> [Subscription] {
        var subs = [Subscription]()
        if let ids = subscriptionIds {
            for id in ids {
                if let loadedSub: Subscription = modelContext.resolvedModel(withID: id) {
                    subs.append(loadedSub)
                } else {
                    Log.refresh.warning("Subscription not found for id: \(id.hashValue)")
                }
            }
        } else {
            let fetchDescriptor = FetchDescriptor<Subscription>()
            subs = try modelContext.fetch(fetchDescriptor)
        }
        return subs
    }

    func addToCorrectSubscription(_ video: Video, channelId: String) {
        var fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
            $0.youtubePlaylistId == nil && $0.youtubeChannelId == channelId
        })
        fetch.fetchLimit = 1
        let subscriptions = try? modelContext.fetch(fetch)
        if let sub = subscriptions?.first {
            sub.videos?.append(video)
            for video in sub.videos ?? [] {
                video.youtubeChannelId = sub.youtubeChannelId
            }
        }
    }

    func addSubscriptionsForForeignVideos(_ video: Video, feedTitle: String?) async throws {
        Log.refresh.info("addSubscriptionsForVideos")
        guard let channelId = video.youtubeChannelId else {
            Log.refresh.info("no channel Id/title found in video")
            return
        }

        // video already added, done here
        guard video.subscription == nil else {
            Log.refresh.info("video already has a subscription")
            return
        }

        // check if subs exists (in video or in db)
        if let existingSub = try subscriptionExists(channelId) {
            existingSub.videos?.append(video)
            return
        }

        // create subs where missing
        let channelLink = try UrlService.getFeedUrlFromChannelId(channelId)
        let sub = Subscription(
            link: channelLink,
            title: feedTitle ?? "",
            isArchived: true,
            youtubeChannelId: channelId)
        Log.refresh.info("new sub: \(sub.isArchived)")

        modelContext.insert(sub)
        sub.videos?.append(video)
    }

    /// Fetches all videos for the specified subscription.
    func fetchVideos(_ sub: SendableSubscription) async throws -> FetchResult {
        if sub.isWatchLater {
            return await fetchWatchLater(sub)
        }
        guard let url = sub.link else {
            Log.refresh.info("sub has no url: \(sub.title)")
            return FetchResult(sub: sub, videos: [], errorMessage: nil)
        }
        do {
            let feed = try await VideoCrawler.loadFeedFromRSS(url: url, ignoreCache: ignoreCache)
            var showImageUrl = feed.showImageUrl
            var ownerChannelId: String?
            if showImageUrl == nil, let owner = await missingOwnerAvatar(sub) {
                showImageUrl = owner.avatar
                ownerChannelId = owner.channelId
            }
            return FetchResult(
                sub: sub,
                videos: feed.videos,
                errorMessage: nil,
                showImageUrl: showImageUrl,
                ownerChannelId: ownerChannelId,
                subscriptionTitle: feed.subscriptionTitle
            )
        } catch {
            if Task.isCancelled {
                throw error
            }
            Log.refresh.error(
                "Failed to fetch videos for subscription: \(sub.title), error: \(error.localizedDescription)"
            )
            let feedUnavailable = (error as? URLError)?.code == .badServerResponse
            // YouTube's feeds are often down for hours: InnerTube still has the owner
            let owner = feedUnavailable ? await missingOwnerAvatar(sub) : nil
            return FetchResult(
                sub: sub,
                videos: [],
                errorMessage: error.localizedDescription,
                feedUnavailable: feedUnavailable,
                showImageUrl: owner?.avatar,
                ownerChannelId: owner?.channelId
            )
        }
    }

    /// Once per launch: some channels never return one
    private func missingOwnerAvatar(_ sub: SendableSubscription) async -> (channelId: String?, avatar: URL?)? {
        guard sub.thumbnailUrl == nil, !sub.isPodcast,
              let key = sub.youtubePlaylistId ?? sub.youtubeChannelId,
              VideoActor.avatarLookups.withLock({ $0.insert(key).inserted }) else { return nil }
        return await SubscriptionActor.ownerAvatar(channelId: sub.youtubeChannelId, playlistId: sub.youtubePlaylistId)
    }

    func isYoutubeOutage(_ outcomes: [FetchOutcome]) -> Bool {
        let youtubeOutcomes = outcomes.filter { !$0.isPodcast }
        let total = youtubeOutcomes.count
        return total > 1 && Const.isRefreshOutage(failed: youtubeOutcomes.count(where: \.didFail), total: total)
    }

    /// Writes the run's per-feed outcomes onto the subscriptions, so a feed that keeps failing can be told apart from
    /// one that failed once.
    func recordFetchOutcomes(_ outcomes: [FetchOutcome], recovered: Set<PersistentIdentifier> = []) {
        let youtubeOutcomes = outcomes.filter { !$0.isPodcast }
        newVideos.failedYoutubeFeedsCount = youtubeOutcomes.count { $0.didFail && !recovered.contains($0.subscriptionId) }
        newVideos.totalYoutubeFeedsCount = youtubeOutcomes.count
        let podcastOutcomes = outcomes.filter(\.isPodcast)
        newVideos.failedPodcastFeedsCount = podcastOutcomes.count(where: \.didFail)
        newVideos.totalPodcastFeedsCount = podcastOutcomes.count

        let youtubeOutage = isYoutubeOutage(outcomes)
        if youtubeOutage {
            Log.refresh.info("recordFetchOutcomes: \(youtubeOutcomes.count(where: \.didFail))/\(youtubeOutcomes.count) "
                                + "YouTube feeds failed, treating as an outage")
        }

        let skipped = youtubeOutage ? Set(outcomes.map(\.subscriptionId)) : recovered
        for outcome in outcomes where outcome.isPodcast || !skipped.contains(outcome.subscriptionId) {
            guard let sub: Subscription = modelContext.resolvedModel(withID: outcome.subscriptionId) else { continue }
            if let errorMessage = outcome.errorMessage {
                sub.failedFetchCount += 1
                sub.lastFetchFailedDate = .now
                sub.lastFetchErrorMessage = errorMessage
            } else if sub.failedFetchCount != 0 || sub.lastFetchErrorMessage != nil {
                sub.failedFetchCount = 0
                sub.lastFetchFailedDate = nil
                sub.lastFetchErrorMessage = nil
            }
        }
    }

    /// Returns specified Subscriptions and returns them as Sendable.
    /// If none are specified, returns all active subscriptions.
    func getSubscriptions(_ subscriptionIds: [PersistentIdentifier]?) throws -> [SendableSubscription] {
        var subs = [Subscription]()
        if subscriptionIds == nil {
            subs = try getAllActiveSubscriptions()
            Log.refresh.info("all subs \(subs)")
        } else {
            Log.refresh.info("found some, fetching")
            subs = try fetchSubscriptions(subscriptionIds)
        }
        let sendableSubs: [SendableSubscription] = subs.compactMap { $0.toExport }
        return sendableSubs
    }
}
