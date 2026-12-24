//
//  Subscription.swift
//  Unwatched
//

import Foundation
import SwiftData

public protocol SubscriptionData: Hashable {
    var displayTitle: String { get }
    var title: String { get }
    var author: String? { get }
    var youtubeChannelId: String? { get }
    var youtubePlaylistId: String? { get }
    var link: URL? { get }
    /// A podcast show rather than a YouTube channel/playlist. Its `link` is the RSS feed.
    var isPodcast: Bool { get }
    /// How many refreshes in a row this feed has failed, see `Subscription.hasFeedIssue`.
    var failedFetchCount: Int { get }
    var lastFetchErrorMessage: String? { get }
    /// The show's cover, which an episode without an image of its own falls back to (see
    /// `VideoData.displayThumbnailUrl`).
    var thumbnailUrl: URL? { get }
}

public extension SubscriptionData {
    /// Whether the feed has failed often enough in a row to be worth telling the user about.
    var hasFeedIssue: Bool {
        failedFetchCount >= Const.subscriptionFailureThreshold
    }

    /// Identifies the channel rather than its row, so it survives a backup round trip and dedupe.
    var subscriptionKey: String? {
        youtubeChannelId ?? youtubePlaylistId ?? link?.absoluteString
    }

    /// Unlike `subscriptionKey` it tells a playlist from its channel.
    var duplicateKey: String? {
        if !isPodcast, let youtubeKey = youtubePlaylistId ?? youtubeChannelId, !youtubeKey.isEmpty {
            return youtubeKey
        }
        return link.map { "link:" + $0.absoluteString }
    }

    var isWatchLater: Bool {
        youtubePlaylistId == YoutubeUrlParser.watchLaterPlaylistId
    }

    /// "Playlist (Channel)" for a playlist, otherwise `displayTitle`
    func videoSourceTitle(channelTitle: String?) -> String {
        guard youtubePlaylistId != nil else { return displayTitle }
        guard let channel = playlistUploader(channelTitle: channelTitle) else { return title }
        return "\(title) (\(channel))"
    }

    /// Older rows only know the playlist's owner
    func playlistUploader(channelTitle: String?) -> String? {
        guard let channel = channelTitle ?? author, !channel.isEmpty, channel != title else { return nil }
        return channel
    }
}

@Model
public final class Subscription: SubscriptionData, CustomStringConvertible, Exportable {
    public typealias ExportType = SendableSubscription

    @Relationship(deleteRule: .nullify, inverse: \Video.subscription)
    public var videos: [Video]? = []

    public var link: URL?

    public var tags: [Tag]? = []

    public var title: String = "-"
    public var author: String?
    public var subscribedDate: Date?
    public var filterText: String = ""
    public var allowOnMatch: Bool = false

    public var _videoPlacement: Int? = VideoPlacement.defaultPlacement.rawValue
    public var videoPlacement: VideoPlacement {
        get {
            if let raw = _videoPlacement {
                VideoPlacement(rawValue: raw) ?? VideoPlacement.defaultPlacement
            } else {
                VideoPlacement.defaultPlacement
            }
        }
        set {
            _videoPlacement = newValue.rawValue
        }
    }

    public var isArchived: Bool = false

    public var isPodcast: Bool = false

    // workaround: SwiftData filter don't work with enums; migration issues if non-nill
    public var _shortsSetting: Int? = ShortsSetting.defaultSetting.rawValue
    public var shortsSetting: ShortsSetting {
        get {
            if let raw = _shortsSetting {
                ShortsSetting(rawValue: raw) ?? ShortsSetting.defaultSetting
            } else {
                ShortsSetting.defaultSetting
            }
        }
        set {
            _shortsSetting = newValue.rawValue
        }
    }

    public var _liveStreamSetting: Int? = LiveStreamSetting.defaultSetting.rawValue
    public var liveStreamSetting: LiveStreamSetting {
        get { _liveStreamSetting.flatMap(LiveStreamSetting.init(rawValue:)) ?? .defaultSetting }
        set { _liveStreamSetting = newValue.rawValue }
    }

    /// This channel's override for sponsor segments; `nil` follows the global setting.
    /// Stored as `Int?` for the reason given on `_shortsSetting`.
    public var _sponsorSegmentSetting: Int?
    public var sponsorSegmentSetting: SponsorBlockSegmentSetting? {
        get { _sponsorSegmentSetting.flatMap { SponsorBlockSegmentSetting(rawValue: $0) } }
        set { _sponsorSegmentSetting = newValue?.rawValue }
    }

    /// The same for self-promotion segments.
    public var _selfPromoSegmentSetting: Int?
    public var selfPromoSegmentSetting: SponsorBlockSegmentSetting? {
        get { _selfPromoSegmentSetting.flatMap { SponsorBlockSegmentSetting(rawValue: $0) } }
        set { _selfPromoSegmentSetting = newValue?.rawValue }
    }

    public var chapterGeneration: Bool?

    public var episodeLimit: Int?

    /// Stacks auto-filling from this channel, and its auto stack.
    public var queueStacks: [QueueStack]? = []
    /// Keeps the channel's queued videos together in one stack.
    public var autoStack: Bool = false

    public var _tint: String?
    public var tint: PageColorChoice {
        get { PageColorChoice(rawValue: _tint) }
        set { _tint = newValue.rawValue }
    }

    public var customSpeedSetting: Double?
    public var customAspectRatio: Double?
    public var skipIntroSeconds: Double?
    public var skipOutroSeconds: Double?
    public var mostRecentVideoDate: Date?

    public var failedFetchCount: Int = 0
    public var lastFetchFailedDate: Date?
    public var lastFetchErrorMessage: String?

    /// Chapter titles this channel skips automatically, normalized by `ChapterService.autoSkipKey`.
    public var autoSkipChapterTitles: [String]?

    public var youtubeChannelId: String?
    public var youtubePlaylistId: String?
    public var youtubeUserName: String?

    public var thumbnailUrl: URL?

    /// A podcast's author is the hosts or the publisher, and it is shown on its own line
    /// wherever there's room — appended here it turns "Accidental Tech Podcast" into
    /// "Accidental Tech Podcast - Marco Arment, Casey Liss, John Siracusa" in every list row.
    static func getDisplayTitle(_ title: String, _ author: String?, isPodcast: Bool = false) -> String {
        guard let author, !isPodcast else {
            return title
        }
        return "\(title) - \(author)"
    }

    public var displayTitle: String {
        Subscription.getDisplayTitle(title, author, isPodcast: isPodcast)
    }

    public var description: String {
        return title
    }

    public init(videos: [Video] = [],
                link: URL?,

                title: String,
                author: String? = nil,
                subscribedDate: Date? = .now,
                filterText: String = "",
                allowOnMatch: Bool = false,
                videoPlacement: VideoPlacement = .defaultPlacement,
                isArchived: Bool = false,
                isPodcast: Bool = false,

                sponsorSegmentSetting: SponsorBlockSegmentSetting? = nil,
                selfPromoSegmentSetting: SponsorBlockSegmentSetting? = nil,
                customSpeedSetting: Double? = nil,
                customAspectRatio: Double? = nil,
                skipIntroSeconds: Double? = nil,
                skipOutroSeconds: Double? = nil,
                mostRecentVideoDate: Date? = nil,
                autoSkipChapterTitles: [String]? = nil,
                youtubeChannelId: String? = nil,
                youtubePlaylistId: String? = nil,
                youtubeUserName: String? = nil,
                thumbnailUrl: URL? = nil) {
        self.videos = videos
        self.link = link
        self.title = title
        self.author = author
        self.subscribedDate = subscribedDate
        self.filterText = filterText
        self.allowOnMatch = allowOnMatch
        self.videoPlacement = videoPlacement
        self.isArchived = isArchived
        self.isPodcast = isPodcast

        self.sponsorSegmentSetting = sponsorSegmentSetting
        self.selfPromoSegmentSetting = selfPromoSegmentSetting
        self.customSpeedSetting = customSpeedSetting
        self.customAspectRatio = customAspectRatio
        self.skipIntroSeconds = skipIntroSeconds
        self.skipOutroSeconds = skipOutroSeconds
        self.mostRecentVideoDate = mostRecentVideoDate
        self.autoSkipChapterTitles = autoSkipChapterTitles
        self.youtubeChannelId = youtubeChannelId
        self.youtubePlaylistId = youtubePlaylistId
        self.youtubeUserName = youtubeUserName
        self.thumbnailUrl = thumbnailUrl
    }

    public var toBackupExport: SendableSubscription? {
        var export = toExport
        export?.videosIds = videos?.map { $0.persistentModelID.hashValue } ?? []
        return export
    }

    /// Without `videosIds`, which fault every video; see `toBackupExport`
    public var toExport: SendableSubscription? {
        SendableSubscription(
            persistentId: self.persistentModelID,
            link: link,
            title: title,
            author: author,
            subscribedDate: subscribedDate,
            filterText: filterText,
            allowOnMatch: allowOnMatch,
            videoPlacement: videoPlacement,
            isArchived: isArchived,
            isPodcast: isPodcast,
            shortsSetting: shortsSetting,
            liveStreamSetting: liveStreamSetting,
            sponsorSegmentSetting: sponsorSegmentSetting,
            selfPromoSegmentSetting: selfPromoSegmentSetting,
            chapterGeneration: chapterGeneration,
            episodeLimit: episodeLimit,
            autoStack: autoStack,
            tint: tint,
            customSpeedSetting: customSpeedSetting,
            customAspectRatio: customAspectRatio,
            skipIntroSeconds: skipIntroSeconds,
            skipOutroSeconds: skipOutroSeconds,
            mostRecentVideoDate: mostRecentVideoDate,
            failedFetchCount: failedFetchCount,
            lastFetchFailedDate: lastFetchFailedDate,
            lastFetchErrorMessage: lastFetchErrorMessage,
            autoSkipChapterTitles: autoSkipChapterTitles,
            youtubeChannelId: youtubeChannelId,
            youtubePlaylistId: youtubePlaylistId,
            youtubeUserName: youtubeUserName,
            thumbnailUrl: thumbnailUrl
        )
    }
}

public extension Subscription {
    /// Appends the old URL to `replaced`; returns whether it changed
    @discardableResult
    func replaceThumbnail(with imageUrl: URL?, replaced: inout [URL]) -> Bool {
        guard let imageUrl, imageUrl != thumbnailUrl else { return false }
        if let oldUrl = thumbnailUrl {
            replaced.append(oldUrl)
        }
        thumbnailUrl = imageUrl
        return true
    }

    func autoSkips(_ chapterTitle: String?) -> Bool {
        guard let key = ChapterService.autoSkipKey(chapterTitle) else { return false }
        return autoSkipChapterTitles?.contains(key) == true
    }

    /// Remembers, or forgets, that this channel's chapters with this title are skipped.
    func setAutoSkip(_ chapterTitle: String?, _ skip: Bool) {
        guard let key = ChapterService.autoSkipKey(chapterTitle),
              autoSkips(chapterTitle) != skip else {
            return
        }
        var titles = autoSkipChapterTitles ?? []
        if skip {
            titles.append(key)
        } else {
            titles.removeAll { $0 == key }
        }
        autoSkipChapterTitles = titles.isEmpty ? nil : titles
    }
}
