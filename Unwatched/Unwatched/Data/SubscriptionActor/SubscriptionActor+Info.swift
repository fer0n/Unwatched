//
//  SubscriptionActor+Info.swift
//  Unwatched
//

import SwiftData
import OSLog
import UnwatchedShared

extension SubscriptionActor {

    func verifySubscriptionInfo(
        _ sub: SendableSubscription,
        unarchiveSubIfAvailable: Bool = false
    ) async -> (SubscriptionState, SendableSubscription?) {
        Log.refresh.info("verifySubscriptionInfo: \(sub.title)")
        Log.refresh.info("youtubePlaylistId: \(sub.youtubePlaylistId?.debugDescription ?? "")")
        var subState = SubscriptionState(title: sub.title)

        if sub.isPodcast, let feedUrl = sub.link {
            var (podcastState, verified) = await loadPodcastInfo(from: feedUrl, unarchiveSubIfAvailable)
            podcastState.title = podcastState.title ?? sub.title
            return (podcastState, verified)
        }

        if let existing = existingSubscription(
            channelId: sub.youtubeChannelId,
            playlistId: sub.youtubePlaylistId,
            unarchiveSubIfAvailable
        ) {
            Log.refresh.info("found existing sub via channelId")
            return alreadyAdded(subState, existing)
        }

        do {
            var url: URL
            if let playlistId = sub.youtubePlaylistId {
                url = try UrlService.getPlaylistFeedUrl(playlistId)
            } else if let channelId = sub.youtubeChannelId {
                url = try UrlService.getFeedUrlFromChannelId(channelId)
            } else {
                Log.refresh.info("no info for verify")
                subState.error = "no info found"
                return (subState, nil)
            }
            Log.refresh.info("url: \(url.absoluteString)")
            let sendableSub = try await Self.loadFeedSubscription(url)
            subState.success = true
            return (subState, sendableSub)
        } catch {
            subState.error = Self.message(for: error, isYoutube: true)
        }

        return (subState, nil)
    }

    func loadSubscriptionInfo(
        from url: URL,
        unarchiveSubIfAvailable: Bool = false
    ) async -> (SubscriptionState, SendableSubscription?) {
        var subState = SubscriptionState(url: url)
        do {
            subState.channelId = UrlService.getChannelIdFromUrl(url)
            if subState.channelId == nil, YoutubeUrlParser.isLegacyChannelUrl(url) {
                subState.channelId = try await YoutubeDataAPI.channelId(fromLegacyUrl: url)
            }
            subState.userName = UrlService.getChannelUserNameFromUrl(url)
            subState.playlistId = UrlService.getPlaylistIdFromUrl(url)

            if subState.channelId == nil, subState.userName == nil, subState.playlistId == nil,
               !UrlService.isYoutubeFeedUrl(url: url) {
                return await loadPodcastInfo(from: url, unarchiveSubIfAvailable)
            }

            if let existing = existingSubscription(
                channelId: subState.channelId,
                userName: subState.userName,
                playlistId: subState.playlistId,
                unarchiveSubIfAvailable
            ) {
                Log.refresh.info("loadSubscriptionInfo: found existing sub via userName")
                return alreadyAdded(subState, existing)
            }

            if let sendableSub = try await SubscriptionActor.getSubscription(url: url,
                                                                             channelId: subState.channelId,
                                                                             userName: subState.userName,
                                                                             playlistId: subState.playlistId) {
                let channelId = sendableSub.youtubeChannelId
                if channelId != nil || sendableSub.youtubePlaylistId != nil,
                   let existing = existingSubscription(channelId: channelId,
                                                       playlistId: subState.playlistId,
                                                       unarchiveSubIfAvailable) {
                    Log.refresh.info("loadSubscriptionInfo: found existing sub via channelId")
                    return alreadyAdded(subState, existing)
                }

                subState.title = sendableSub.title
                subState.success = true
                return (subState, sendableSub)
            }
        } catch {
            subState.error = Self.message(for: error, isYoutube: true)
        }
        return (subState, nil)
    }

    /// A feed URL that isn't YouTube's: the only thing left to try is a podcast feed.
    private func loadPodcastInfo(
        from url: URL,
        _ unarchiveSubIfAvailable: Bool
    ) async -> (SubscriptionState, SendableSubscription?) {
        var subState = SubscriptionState(url: url)
        do {
            let feedUrl = try await resolveApplePodcastsLink(url)
            if let existing = getPodcast(feedUrl) {
                if unarchiveSubIfAvailable {
                    unarchive(existing)
                }
                return alreadyAdded(subState, existing)
            }
            let feed = try await PodcastService.loadFeed(feedUrl, limitEpisodes: 1)
            subState.title = feed.subscription.title
            subState.success = true
            return (subState, feed.subscription)
        } catch {
            subState.error = Self.message(for: error, isYoutube: false)
        }
        return (subState, nil)
    }

    private func resolveApplePodcastsLink(_ url: URL) async throws -> URL {
        guard let collectionId = PodcastSearchService.collectionId(from: url) else {
            return url
        }
        guard let feedUrl = try await PodcastSearchService.lookup(collectionId: collectionId)?.link else {
            throw SubscriptionError.noInfoFoundToSubscribeTo
        }
        return feedUrl
    }

    private func alreadyAdded(
        _ state: SubscriptionState,
        _ sub: Subscription
    ) -> (SubscriptionState, SendableSubscription?) {
        var state = state
        state.title = sub.title
        state.subscriptionId = sub.persistentModelID
        state.alreadyAdded = true
        return (state, nil)
    }

    func isSubscribed(channelId: String?, playlistId: String?, updateInfo: SubscriptionInfo? = nil) -> Bool {
        Log.refresh.info("isSubscribed; channelId: \(channelId ?? ""), playlistId: \(playlistId ?? "")")
        var fetch: FetchDescriptor<Subscription>
        if let playlistId {
            fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                playlistId == $0.youtubePlaylistId
            })
            let subs = try? modelContext.fetch(fetch)
            if let first = subs?.first {
                // The playlist's title comes from its feed: YouTube navigates within the page, so a playlist
                // reached from its channel still carries the channel's og:title.
                updateSubscriptionImage(first, imageUrl: updateInfo?.imageUrl)
                return !first.isArchived
            }
        } else if let channelId {
            fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
                channelId == $0.youtubeChannelId
            })
            let subs = try? modelContext.fetch(fetch)
            if let subs {
                for sub in subs {
                    // For playlist subscriptions, only update the image
                    // playlist images are the same as the channel page
                    if sub.youtubePlaylistId != nil {
                        updateSubscriptionImage(sub, imageUrl: updateInfo?.imageUrl)
                    } else {
                        updateSubscriptionInfo(sub, info: updateInfo)
                    }
                }
                return subs.contains { !$0.isArchived && $0.youtubePlaylistId == nil }
            }
        } else {
            Log.refresh.error("isSubscribed: Neither channelId nor playlistId given")
            return false
        }
        return false
    }

    private func updateSubscriptionInfo(_ sub: Subscription, info: SubscriptionInfo?) {
        Log.refresh.info("updateSubscriptionInfo: \(sub.title), \(info.debugDescription)")
        guard let info else {
            Log.refresh.info("no info to update subscription with")
            return
        }
        sub.youtubeUserName = info.userName ?? sub.youtubeUserName
        updateSubscriptionImage(sub, imageUrl: info.imageUrl)

        if sub.title.isEmpty || info.title != sub.title,
           let title = info.title {
            sub.title = title
        }
        try? modelContext.save()
    }

    private func updateSubscriptionImage(_ sub: Subscription, imageUrl: URL?) {
        guard sub.replaceThumbnail(with: imageUrl, replaced: &imageUrlsToBeDeleted) else { return }
        Log.refresh.info("Updating thumbnail url")
        try? modelContext.save()
    }

    func existingSubscription(channelId: String? = nil,
                              userName: String? = nil,
                              playlistId: String? = nil,
                              _ unarchiveSubIfAvailable: Bool = false) -> Subscription? {
        if channelId == nil && userName == nil && playlistId == nil { return nil }
        var fetch: FetchDescriptor<Subscription>
        if let playlistId {
            fetch = FetchDescriptor(predicate: #Predicate { $0.youtubePlaylistId == playlistId })
        } else {
            fetch = FetchDescriptor(predicate: #Predicate {
                $0.youtubePlaylistId == nil && (
                    (channelId != nil && channelId == $0.youtubeChannelId) ||
                        (userName != nil && $0.youtubeUserName == userName)
                )
            })
        }
        fetch.fetchLimit = 1
        let subs = try? modelContext.fetch(fetch)
        if let sub = subs?.first {
            if unarchiveSubIfAvailable {
                unarchive(sub)
            }
            return sub
        }
        return nil
    }

    /// A feed with an error status may not exist, or YouTube's feeds are down.
    static func message(for error: Error, isYoutube: Bool) -> String {
        guard (error as? URLError)?.code == .badServerResponse else { return error.localizedDescription }
        return isYoutube ? String(localized: "youtubeFeedUnavailable") : String(localized: "feedUnavailable")
    }

    static func loadFeedSubscription(_ feedUrl: URL) async throws -> SendableSubscription {
        do {
            return try await VideoCrawler.loadSubscriptionFromRSS(feedUrl: feedUrl)
        } catch let error as URLError where error.code == .badServerResponse {
            guard let fallback = try? await playlistFromInnerTube(feedUrl: feedUrl) else { throw error }
            Log.refresh.warning("loadFeedSubscription: playlist feed unavailable, using InnerTube")
            return fallback
        }
    }

    /// Finds the owner first when only a playlist id is known
    static func ownerAvatar(
        channelId: String?,
        playlistId: String?,
        api: InnerTubeAPI = InnerTubeAPI()
    ) async -> (channelId: String?, avatar: URL?) {
        var channelId = channelId
        if channelId == nil, let playlistId, playlistId != YoutubeUrlParser.watchLaterPlaylistId {
            channelId = try? await api.fetchPlaylistInfo(playlistId: playlistId)?.ownerChannelId
        }
        guard let channelId else { return (nil, nil) }
        return (channelId, try? await api.fetchChannelAvatarURL(channelId: channelId))
    }

    /// Keeps the feed link so later refreshes use RSS.
    static func playlistFromInnerTube(feedUrl: URL) async throws -> SendableSubscription? {
        guard let playlistId = YoutubeUrlParser.getPlaylistId(from: feedUrl.absoluteString),
              let info = try await InnerTubeAPI().fetchPlaylistInfo(playlistId: playlistId) else { return nil }
        return SendableSubscription(
            link: feedUrl,
            title: info.title,
            youtubeChannelId: info.ownerChannelId,
            youtubePlaylistId: playlistId
        )
    }
}
