//
//  VideoCrawler.swift
//  UnwatchedShared
//

import Foundation
import OSLog

public struct VideoCrawler {
    /// `ignoreCache` skips the local response cache, for a refresh the user asked for by hand.
    /// It does not guarantee fresh data: YouTube serves feeds from an edge pool whose copies are
    /// up to `max-age=900` old, so this trades a copy that is certainly unchanged for one that
    /// might not be.
    ///
    /// `stopAfterEpisodes` returns the document cut off after that many podcast episodes.
    public static func fetchFeedData(
        _ url: URL,
        ignoreCache: Bool = false,
        stopAfterEpisodes: Int? = nil
    ) async throws -> Data {
        var request = URLRequest(url: url)
        if ignoreCache {
            request.cachePolicy = .reloadIgnoringLocalCacheData
        }
        guard let stopAfterEpisodes else {
            let (data, response) = try await URLSession.app.data(for: request)
            try requireSuccess(response)
            return data
        }
        let (bytes, response) = try await URLSession.app.bytes(for: request)
        try requireSuccess(response)
        var data = Data()
        var episodes = PodcastEpisodeEndCounter()
        for try await byte in bytes {
            data.append(byte)
            if episodes.consume(byte) >= stopAfterEpisodes {
                // leaving the loop cancels the transfer
                break
            }
        }
        return data
    }

    private static func requireSuccess(_ response: URLResponse) throws {
        guard response.isSuccessfulHttp else {
            throw URLError(.badServerResponse)
        }
    }

    /// A broken feed otherwise looks like an empty one and counts as a successful refresh.
    public static func hasUsableResult(_ delegate: RSSParserDelegate) -> Bool {
        delegate.parsingSucceeded
            || delegate.didStopAfterLimit
            || !delegate.videos.isEmpty
    }

    public static func parseFeedData(data: Data, limitVideos: Int?) -> RSSParserDelegate {
        let parser = XMLParser(data: data)
        let rssParserDelegate = RSSParserDelegate(limitVideos: limitVideos)
        parser.delegate = rssParserDelegate
        rssParserDelegate.parsingSucceeded = parser.parse()
        return rssParserDelegate
    }

    public static func loadVideosFromRSS(url: URL, ignoreCache: Bool = false) async throws -> [SendableVideo] {
        try await loadFeedFromRSS(url: url, ignoreCache: ignoreCache).videos
    }

    public static func loadFeedFromRSS(
        url: URL,
        ignoreCache: Bool = false
    ) async throws -> (videos: [SendableVideo], showImageUrl: URL?, subscriptionTitle: String?) {
        let episodeLimit = Const.podcastRefreshEpisodeLimit
        let knownPrivacy = PodcastFeedPrivacy.isPrivate(url)
        let data = try await fetchFeedData(
            url,
            ignoreCache: ignoreCache,
            stopAfterEpisodes: knownPrivacy == nil ? nil : episodeLimit
        )
        if PodcastFeedParser.isPodcastFeed(data) {
            let feed = try PodcastService.parseFeed(
                data,
                feedUrl: url,
                limitEpisodes: episodeLimit,
                isPrivateFeed: knownPrivacy
            )
            if knownPrivacy == nil {
                PodcastFeedPrivacy.remember(feed.isPrivateFeed, for: url)
            }
            PodcastEpisodeCache.store(feed.episodes, feedUrl: url)
            return (feed.episodes, feed.subscription.thumbnailUrl, nil)
        }
        let rssParserDelegate = parseFeedData(data: data, limitVideos: nil)
        guard hasUsableResult(rssParserDelegate) else {
            throw VideoCrawlerError.failedToParse
        }
        let videos = rssParserDelegate.videos.map {
            var video = $0
            if let url = $0.url {
                // RSS feeds apparently include "/shorts/" urls now
                video.isYtShort = YoutubeUrlParser.isShort(url)
            }
            return video
        }
        let title = rssParserDelegate.subscriptionInfo?.title ?? ""
        return (videos, nil, title.isEmpty ? nil : title)
    }

    /// Parses a podcast feed in full into the local episode cache, for the show's list to page through.
    @discardableResult
    public static func backfillPodcastEpisodes(feedUrl: URL) async throws -> Int {
        let data = try await fetchFeedData(feedUrl)
        guard PodcastFeedParser.isPodcastFeed(data) else { return 0 }
        let feed = try PodcastService.parseFeed(
            data,
            feedUrl: feedUrl,
            limitEpisodes: Const.podcastEpisodeCacheLimit
        )
        PodcastFeedPrivacy.remember(feed.isPrivateFeed, for: feedUrl)
        PodcastEpisodeCache.store(feed.episodes, feedUrl: feedUrl, replaceExisting: true)
        return feed.episodes.count
    }

    public static func loadSubscriptionFromRSS(feedUrl: URL) async throws -> SendableSubscription {
        Log.refresh.info("loadSubscriptionFromRSS \(feedUrl)")
        let data = try await fetchFeedData(feedUrl)
        if PodcastFeedParser.isPodcastFeed(data) {
            return try PodcastService.parseFeed(data, feedUrl: feedUrl, limitEpisodes: 1).subscription
        }
        let rssParserDelegate = parseFeedData(data: data, limitVideos: 0)
        guard hasUsableResult(rssParserDelegate) else {
            throw VideoCrawlerError.failedToParse
        }
        if var subscriptionInfo = rssParserDelegate.subscriptionInfo {
            subscriptionInfo.link = feedUrl
            if let playlistId = YoutubeUrlParser.getPlaylistId(from: feedUrl.absoluteString) {
                subscriptionInfo.youtubePlaylistId = playlistId
            }
            if let author = subscriptionInfo.author, author == subscriptionInfo.title {
                subscriptionInfo.author = nil
            }
            return subscriptionInfo
        }
        Log.refresh.info("rssParserDelegate.subscriptionInfo \(rssParserDelegate.subscriptionInfo.debugDescription)")
        throw VideoCrawlerError.subscriptionInfoNotFound
    }

    public static func isYtShort(_ title: String, description: String?) -> Bool? {
        // search title and desc for #short -> definitly short
        let regexYtShort = #"#[sS]horts"#
        if title.matching(regex: regexYtShort) != nil {
            return true
        }
        if description?.matching(regex: regexYtShort) != nil {
            return true
        }
        return nil
    }
}
