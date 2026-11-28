//
//  SendableVideo.swift
//  Unwatched
//

import Foundation
import SwiftData

public struct SendableVideo: VideoData, Sendable, Codable, Hashable, Equatable {
    public var persistentId: PersistentIdentifier?
    public var videoId: Int?
    public var youtubeId: String
    public var title: String
    public var url: URL?
    public var thumbnailUrl: URL?
    public var thumbnailData: Data?
    public var youtubeChannelId: String?
    public var feedTitle: String?
    public var channelTitle: String? { feedTitle }
    public var duration: Double?
    public var noDuration: Bool?
    /// Not backed up
    public var scheduledStartDate: Date?
    public var elapsedSeconds: Double?
    public var chapters = [SendableChapter]()

    public var sortedChapterData: [SendableChapter] {
        Video.getSortedChapters(nil, chapters)
    }

    public var publishedDate: Date?
    public var updatedDate: Date?
    public var watchedDate: Date?
    public var deferDate: Date?
    public var isYtShort: Bool?

    public var videoDescription: String?
    public var bookmarkedDate: Date?
    public var mediaUrl: URL?
    public var isAudioOnly: Bool?
    public var chaptersUrl: URL?
    /// A podcast episode's `itunes:episode`.
    public var episodeNumber: Int?
    public var hlsUrl: URL?
    public var createdDate: Date?
    public var isNew: Bool
    /// From search and recommendations; not encoded, so never backed up
    public var viewCount: Int?

    // relationship related values
    public var hasInboxEntry: Bool?
    public var queueEntry: SendableQueueEntry?

    public var subscription: SendableSubscription?
    public var subscriptionData: (any SubscriptionData)? {
        subscription
    }

    public var queueEntryData: QueueEntryData? {
        queueEntry
    }

    /// The new video carries no `Chapter` rows: chapters are parsed from `videoDescription` on
    /// demand and cached locally, so a video only gets rows once something edits them. See
    /// `ChapterService.derivedChapters`.
    public func createVideo(
        title: String? = nil,
        url: URL? = nil,
        youtubeId: String? = nil,
        thumbnailUrl: URL? = nil,
        publishedDate: Date? = nil,
        youtubeChannelId: String? = nil,
        feedTitle: String? = nil,
        duration: TimeInterval? = nil,
        videoDescription: String? = nil
    ) -> Video {
        let title = title ?? self.title
        let description = videoDescription ?? self.videoDescription

        return Video(
            title: title,
            url: url ?? self.url,
            youtubeId: youtubeId ?? self.youtubeId,
            thumbnailUrl: thumbnailUrl ?? self.thumbnailUrl,
            publishedDate: publishedDate ?? self.publishedDate,
            updatedDate: self.updatedDate,
            youtubeChannelId: youtubeChannelId ?? self.youtubeChannelId,
            channelTitle: feedTitle ?? self.feedTitle,
            duration: duration ?? self.duration,
            noDuration: self.noDuration,
            scheduledStartDate: self.scheduledStartDate,
            elapsedSeconds: self.elapsedSeconds,
            videoDescription: description,
            watchedDate: self.watchedDate,
            deferDate: self.deferDate,
            isYtShort: self.isYtShort,
            bookmarkedDate: self.bookmarkedDate,
            mediaUrl: self.mediaUrl,
            isAudioOnly: self.isAudioOnly,
            chaptersUrl: self.chaptersUrl,
            episodeNumber: self.episodeNumber,
            hlsUrl: self.hlsUrl,
            createdDate: self.createdDate,
            isNew: self.isNew,
            )
    }

    public init(
        persistentId: PersistentIdentifier? = nil,
        youtubeId: String,
        title: String,
        url: URL?,
        thumbnailUrl: URL? = nil,
        youtubeChannelId: String? = nil,
        feedTitle: String? = nil,
        duration: Double? = nil,
        noDuration: Bool? = nil,
        scheduledStartDate: Date? = nil,
        elapsedSeconds: Double? = nil,
        chapters: [SendableChapter] = [SendableChapter](),
        publishedDate: Date? = nil,
        updatedDate: Date? = nil,
        watchedDate: Date? = nil,
        deferDate: Date? = nil,
        isYtShort: Bool? = nil,
        videoDescription: String? = nil,
        bookmarkedDate: Date? = nil,
        mediaUrl: URL? = nil,
        isAudioOnly: Bool? = nil,
        chaptersUrl: URL? = nil,
        episodeNumber: Int? = nil,
        hlsUrl: URL? = nil,
        createdDate: Date? = .now,
        hasInboxEntry: Bool? = nil,
        queueEntry: SendableQueueEntry? = nil,
        subscription: SendableSubscription? = nil,
        isNew: Bool = false,
        viewCount: Int? = nil,
        ) {
        self.persistentId = persistentId
        self.youtubeId = youtubeId
        self.title = title
        self.url = url
        self.thumbnailUrl = thumbnailUrl
        self.youtubeChannelId = youtubeChannelId
        self.feedTitle = feedTitle
        self.duration = duration
        self.noDuration = noDuration
        self.scheduledStartDate = scheduledStartDate
        self.elapsedSeconds = elapsedSeconds
        self.chapters = chapters
        self.publishedDate = publishedDate
        self.updatedDate = updatedDate
        self.watchedDate = watchedDate
        self.deferDate = deferDate
        self.isYtShort = isYtShort
        self.videoDescription = videoDescription
        self.bookmarkedDate = bookmarkedDate
        self.mediaUrl = mediaUrl
        self.isAudioOnly = isAudioOnly
        self.chaptersUrl = chaptersUrl
        self.episodeNumber = episodeNumber
        self.hlsUrl = hlsUrl
        self.createdDate = createdDate
        self.hasInboxEntry = hasInboxEntry
        self.queueEntry = queueEntry
        self.subscription = subscription
        self.isNew = isNew
        self.viewCount = viewCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: SendableVideoCodingKeys.self)

        videoId = try container.decodeIfPresent(Int.self, forKey: .persistendId)
        youtubeId = try container.decode(String.self, forKey: .youtubeId)
        title = try container.decode(String.self, forKey: .title)
        url = try container.decodeIfPresent(URL.self, forKey: .url)
        thumbnailUrl = try container.decodeIfPresent(URL.self, forKey: .thumbnailUrl)
        youtubeChannelId = try container.decodeIfPresent(String.self, forKey: .youtubeChannelId)
        feedTitle = try container.decodeIfPresent(String.self, forKey: .feedTitle)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        noDuration = try container.decodeIfPresent(Bool.self, forKey: .noDuration)
        elapsedSeconds = try container.decodeIfPresent(Double.self, forKey: .elapsedSeconds)
        publishedDate = try container.decodeIfPresent(Date.self, forKey: .publishedDate)
        updatedDate = try container.decodeIfPresent(Date.self, forKey: .updatedDate)
        watchedDate = try container.decodeIfPresent(Date.self, forKey: .watchedDate)
        deferDate = try container.decodeIfPresent(Date.self, forKey: .deferDate)
        isYtShort = try container.decodeIfPresent(Bool.self, forKey: .isYtShort) ?? false
        videoDescription = try container.decodeIfPresent(String.self, forKey: .videoDescription)
        bookmarkedDate = try container.decodeIfPresent(Date.self, forKey: .bookmarkedDate)
        mediaUrl = try container.decodeIfPresent(URL.self, forKey: .mediaUrl)
        if url == nil && mediaUrl == nil {
            url = YoutubeUrlParser.watchUrl(youtubeId: youtubeId)
        }
        isAudioOnly = try container.decodeIfPresent(Bool.self, forKey: .isAudioOnly)
        chaptersUrl = try container.decodeIfPresent(URL.self, forKey: .chaptersUrl)
        episodeNumber = try container.decodeIfPresent(Int.self, forKey: .episodeNumber)
        hlsUrl = try container.decodeIfPresent(URL.self, forKey: .hlsUrl)
        createdDate = try container.decodeIfPresent(Date.self, forKey: .createdDate)
        isNew = try container.decodeIfPresent(Bool.self, forKey: .isNew) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: SendableVideoCodingKeys.self)

        try container.encodeIfPresent(persistentId?.hashValue, forKey: .persistendId)
        try container.encode(youtubeId, forKey: .youtubeId)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(thumbnailUrl, forKey: .thumbnailUrl)
        try container.encodeIfPresent(youtubeChannelId, forKey: .youtubeChannelId)
        try container.encodeIfPresent(feedTitle, forKey: .feedTitle)
        try container.encodeIfPresent(duration, forKey: .duration)
        try container.encodeIfPresent(noDuration, forKey: .noDuration)
        try container.encodeIfPresent(elapsedSeconds, forKey: .elapsedSeconds)
        try container.encodeIfPresent(publishedDate, forKey: .publishedDate)
        try container.encodeIfPresent(updatedDate, forKey: .updatedDate)
        try container.encodeIfPresent(watchedDate, forKey: .watchedDate)
        try container.encodeIfPresent(deferDate, forKey: .deferDate)
        try container.encodeIfPresent(isYtShort, forKey: .isYtShort)
        try container.encodeIfPresent(videoDescription, forKey: .videoDescription)
        try container.encodeIfPresent(bookmarkedDate, forKey: .bookmarkedDate)
        try container.encodeIfPresent(mediaUrl, forKey: .mediaUrl)
        try container.encodeIfPresent(isAudioOnly, forKey: .isAudioOnly)
        try container.encodeIfPresent(chaptersUrl, forKey: .chaptersUrl)
        try container.encodeIfPresent(episodeNumber, forKey: .episodeNumber)
        try container.encodeIfPresent(hlsUrl, forKey: .hlsUrl)
        try container.encodeIfPresent(createdDate, forKey: .createdDate)
        try container.encode(isNew, forKey: .isNew)
    }
}

// MARK: - SendableVideoCodingKeys
enum SendableVideoCodingKeys: String, CodingKey {
    case persistendId,
         youtubeId,
         title,
         url,
         thumbnailUrl,
         youtubeChannelId,
         feedTitle,
         duration,
         noDuration,
         elapsedSeconds,
         publishedDate,
         updatedDate,
         watchedDate,
         deferDate,
         isYtShort,
         videoDescription,
         bookmarkedDate,
         mediaUrl,
         isAudioOnly,
         chaptersUrl,
         episodeNumber,
         hlsUrl,
         createdDate,
         isNew
}
