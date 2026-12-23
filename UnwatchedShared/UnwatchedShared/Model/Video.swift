//
//  Video.swift
//  Unwatched
//

import Foundation
import SwiftData

@Model
public final class Video: VideoData, CustomStringConvertible, Exportable {
    public typealias ExportType = SendableVideo

    @Relationship(deleteRule: .cascade, inverse: \InboxEntry.video)
    public var inboxEntry: InboxEntry?

    @Relationship(deleteRule: .cascade, inverse: \QueueEntry.video)
    public var queueEntry: QueueEntry?

    @Relationship(deleteRule: .cascade, inverse: \Chapter.video)
    public var chapters: [Chapter]? = []

    @Relationship(deleteRule: .cascade, inverse: \Chapter.mergedChapterVideo)
    public var mergedChapters: [Chapter]? = []

    public var tags: [Tag]? = []

    /// Tags this video's channel puts it in that it opted out of.
    public var excludedFromTags: [Tag]? = []

    /// This video's identity, and what queue entries, chapters, stats and the image cache are all keyed by — a
    /// YouTube id for a video, a `pod-…` hash of the RSS guid for a podcast episode (see `PodcastService.episodeId`).
    public var youtubeId: String = UUID().uuidString

    public var title: String = "-"
    public var url: URL?

    public var thumbnailUrl: URL?
    public var publishedDate: Date?
    public var deferDate: Date?
    public var updatedDate: Date?
    public var duration: Double?
    public var apiUpdatedDate: Date?
    public var noDuration: Bool?
    public var scheduledStartDate: Date?
    public var elapsedSeconds: Double?
    public var videoDescription: String?
    public var watchedDate: Date?
    public var subscription: Subscription?
    public var youtubeChannelId: String?
    public var channelTitle: String?
    public var isYtShort: Bool?
    public var bookmarkedDate: Date?

    public var mediaUrl: URL?
    public var isAudioOnly: Bool?
    /// Unused: it synced, so another device cleared it. See `PodcastDownloadManager.downloadedIds`.
    public var downloadedDate: Date?
    /// Podcasting 2.0 `podcast:chapters` JSON, fetched the first time the episode plays.
    public var chaptersUrl: URL?
    /// A podcast episode's `itunes:episode`.
    public var episodeNumber: Int?
    /// A `podcast:alternateEnclosure` video, played instead of an episode's `mediaUrl` unless it's downloaded.
    public var hlsUrl: URL?
    public var chapterGenerationDate: Date?

    public var createdDate: Date?
    public var isNew: Bool = false

    /// When the user last took it out of the inbox/queue or watched it; nil once it's listed again.
    /// Keeps a dedupe merge from re-listing it, see `VideoMerge.moveEntries`.
    public var clearedDate: Date?

    /// The user re-enabled this video's skipped intro by hand.
    public var keepIntro: Bool?

    /// The same for the skipped outro, see `Subscription.skipOutroSeconds`.
    public var keepOutro: Bool?

    public var subscriptionData: (any SubscriptionData)? {
        return subscription
    }

    public var sponserBlockUpdateDate: Date?

    // MARK: Computed Properties
    public var persistentId: PersistentIdentifier? {
        persistentModelID
    }

    /// The `Chapter` rows this video has, if any. Most videos have none — see
    /// `sortedChapterData`, which is what readers want. Rows are for the code that edits them.
    public var sortedChapters: [Chapter] {
        Video.getSortedChapters(mergedChapters, chapters)
    }

    /// Every chapter of this video, whether it's backed by a row or parsed from the description.
    public var sortedChapterData: [SendableChapter] {
        // the edits the rows themselves don't announce, see `chapterRevision`
        _ = chapterRevision
        // the row check comes first because it's the cheap one: derived chapters are re-parsed
        let computed: [SendableChapter] = {
            guard hasChapterRows else {
                return derivedChapters
            }
            let stored = Video.getSortedChapters(mergedChapters, chapters)
            return stored.isEmpty ? derivedChapters : stored.map(\.toExport)
        }()
        let settings = settingsSubscription
        let withoutAutoSkipped = ChapterService.applyAutoSkip(
            to: computed,
            titles: ChapterService.autoSkipsRecurringChapters ? settings?.autoSkipChapterTitles : nil
        )
        let withoutIntro = ChapterService.applySkipIntro(
            withoutAutoSkipped,
            skipIntroSeconds: settings?.skipIntroSeconds,
            videoDuration: duration,
            videoId: youtubeId,
            keepIntro: keepIntro == true
        )
        return ChapterService.applySkipOutro(
            withoutIntro,
            skipOutroSeconds: settings?.skipOutroSeconds,
            videoDuration: duration,
            videoId: youtubeId,
            keepOutro: keepOutro == true
        )
    }

    /// Every chapter, in the order they play — see `ChapterService.inPlaybackOrder`. Anything that
    /// reasons about the timeline (the current chapter, markers, the scrubber) wants `sortedChapterData`.
    public var orderedChapterData: [SendableChapter] {
        ChapterService.inPlaybackOrder(sortedChapterData)
    }

    public var channelName: String? {
        isFromPlaylist
            ? uploaderTitle ?? subscription?.title
            : subscription?.author ?? subscription?.displayTitle
    }

    /// A podcast's author is often its hosts, not the show
    public var sourceName: String? {
        isPodcast ? channelDisplayTitle : channelName
    }

    private var isFromPlaylist: Bool {
        subscription?.youtubePlaylistId != nil
    }

    // pre-1.18 playlist rows carry the owner's id
    private var hasOwnChannelId: Bool {
        !isFromPlaylist || channelTitle != nil
    }

    public var uploaderChannelId: String? {
        hasOwnChannelId ? youtubeChannelId : nil
    }

    public var channelSubscription: Subscription? {
        if let subscription, !isFromPlaylist {
            return subscription
        }
        guard let channelId = uploaderChannelId, let modelContext else {
            return nil
        }
        return ChannelLookup.regularChannel(channelId, in: modelContext)
    }

    public var playlistSubscription: Subscription? {
        isFromPlaylist ? subscription : nil
    }

    public var settingsSubscription: Subscription? {
        channelSubscription ?? subscription
    }

    /// Whether the user has dragged this video's chapters into an order of their own.
    public var hasCustomChapterOrder: Bool {
        Video.getSortedChapters(mergedChapters, chapters).contains { $0.order != nil }
    }

    /// Both row sets: what an edit reaches for when it has to touch every row this video owns.
    public var allChapterRows: [Chapter] {
        (chapters ?? []) + (mergedChapters ?? [])
    }

    /// This video's own chapters, excluding any SponsorBlock merge — the input the merge is built
    /// from, and what an edit materializes into rows.
    public var ownChapterData: [SendableChapter] {
        guard !(chapters?.isEmpty ?? true) else {
            return derivedChapters
        }
        let stored = Video.getSortedChapters(nil, chapters)
        return stored.isEmpty ? derivedChapters : stored.map(\.toExport)
    }

    private var hasChapterRows: Bool {
        !(chapters?.isEmpty ?? true) || !(mergedChapters?.isEmpty ?? true)
    }

    /// Cached rather than stored as rows.
    public var derivedChapters: [SendableChapter] {
        var chapters = parsedChapters
        if chapters.isEmpty, !isPodcast {
            chapters = Video.getSortedChapters(
                nil, ChapterService.autoChapters(youtubeId: youtubeId, duration: duration)
            )
        }
        return ChapterService.applySkipFilter(to: chapters)
    }

    /// Whether all it has are the chapters YouTube generated.
    public var hasOnlyAutoChapters: Bool {
        chapters?.isEmpty ?? true && parsedChapters.isEmpty && !derivedChapters.isEmpty
    }

    private var parsedChapters: [SendableChapter] {
        let cached: [SendableChapter]? = isPodcast
            ? ChapterService.fetchedChapters(youtubeId: youtubeId, duration: duration)
            : nil
        return Video.getSortedChapters(nil, cached ?? ChapterService.derivedChapters(
            youtubeId: youtubeId,
            videoDescription: videoDescription,
            duration: duration
        ))
    }

    public var hasInboxEntry: Bool? {
        inboxEntry != nil
    }

    public static func getSortedChapters<T: ChapterData>(
        _ mergedChapters: [T]?,
        _ chapters: [T]?
    ) -> [T] {
        // the setting only gates whether the automatic SponsorBlock fetch runs; an existing merge
        // (from that fetch or the "set chapters" shortcut) always wins over the video's own chapters
        let merged = sortedByUniqueStart(mergedChapters ?? [])
        if merged.count > 1 {
            return merged
        }
        let own = sortedByUniqueStart(chapters ?? [])
        return own.count > 1 ? own : []
    }

    /// Two devices can each sync a full set.
    private static func sortedByUniqueStart<T: ChapterData>(_ chapters: [T]) -> [T] {
        // for `Chapter`, startTime is a SwiftData read that traps if the row goes away mid-sort
        let sorted = chapters
            .map { (startTime: $0.startTime, chapter: $0) }
            .sorted { $0.startTime < $1.startTime }
        var result = [(startTime: Double, chapter: T)]()
        result.reserveCapacity(sorted.count)
        for candidate in sorted {
            if let last = result.last, last.startTime == candidate.startTime {
                if candidate.chapter.supersedes(last.chapter) {
                    result[result.count - 1] = candidate
                }
            } else {
                result.append(candidate)
            }
        }
        return result.map(\.chapter)
    }

    public var remainingTime: Double? {
        guard let duration = duration else { return nil }
        return duration - (elapsedSeconds ?? 0)
    }

    public var hasFinished: Bool? {
        guard let duration = duration else {
            return nil
        }
        return duration - 10 < (elapsedSeconds ?? 0)
    }

    public var description: String {
        return "Video: \(title) (\(url?.absoluteString ?? ""))"
    }

    public var queueEntryData: QueueEntryData? {
        queueEntry
    }

    public var toExport: SendableVideo? {
        SendableVideo(
            persistentId: self.persistentModelID,
            youtubeId: youtubeId,
            title: title,
            url: url,
            thumbnailUrl: thumbnailUrl,
            youtubeChannelId: youtubeChannelId,
            feedTitle: channelTitle,
            duration: duration,
            noDuration: noDuration,
            scheduledStartDate: scheduledStartDate,
            elapsedSeconds: elapsedSeconds,
            publishedDate: publishedDate,
            updatedDate: updatedDate,
            watchedDate: watchedDate,
            deferDate: deferDate,
            isYtShort: isYtShort,
            videoDescription: videoDescription,
            bookmarkedDate: bookmarkedDate,
            mediaUrl: mediaUrl,
            isAudioOnly: isAudioOnly,
            chaptersUrl: chaptersUrl,
            episodeNumber: episodeNumber,
            hlsUrl: hlsUrl,
            createdDate: createdDate,
            hasInboxEntry: inboxEntry != nil,
            // built from self rather than `queueEntry.toExport`, which faults the entry's `video`
            // back in; that fault crashed the backup when the entry was deleted mid-export
            queueEntry: queueEntry.map {
                SendableQueueEntry(videoId: persistentModelID.hashValue, order: $0.order)
            },
            isNew: isNew,
            )
    }

    /// Bumped whenever this video's chapters change without SwiftData noticing — see `chaptersDidChange`.
    public var chapterRevision: Int {
        ChapterRevisions.shared[youtubeId].value
    }

    /// Tells everything reading `sortedChapterData` that this video's chapters changed.
    public func chaptersDidChange() {
        ChapterRevisions.shared[youtubeId].value &+= 1
    }

    public var toExportWithSubscription: SendableVideo? {
        var video = toExport
        video?.subscription = subscription?.toExport
        return video
    }

    public init(title: String,
                url: URL?,
                youtubeId: String,
                thumbnailUrl: URL? = nil,
                publishedDate: Date? = nil,
                updatedDate: Date? = nil,
                youtubeChannelId: String? = nil,
                channelTitle: String? = nil,
                duration: Double? = nil,
                noDuration: Bool? = nil,
                scheduledStartDate: Date? = nil,
                elapsedSeconds: Double? = nil,
                videoDescription: String? = nil,
                watchedDate: Date? = nil,
                deferDate: Date? = nil,
                isYtShort: Bool? = nil,
                bookmarkedDate: Date? = nil,
                mediaUrl: URL? = nil,
                isAudioOnly: Bool? = nil,
                chaptersUrl: URL? = nil,
                episodeNumber: Int? = nil,
                hlsUrl: URL? = nil,
                createdDate: Date? = .now,
                isNew: Bool = false,
                ) {
        self.title = title
        self.url = url
        self.youtubeId = youtubeId
        self.youtubeChannelId = youtubeChannelId
        self.channelTitle = channelTitle
        self.thumbnailUrl = thumbnailUrl
        self.publishedDate = publishedDate
        self.updatedDate = updatedDate
        self.duration = duration
        self.noDuration = noDuration
        self.scheduledStartDate = scheduledStartDate
        self.elapsedSeconds = elapsedSeconds
        self.videoDescription = videoDescription
        self.watchedDate = watchedDate
        self.deferDate = deferDate
        self.isYtShort = isYtShort
        self.bookmarkedDate = bookmarkedDate
        self.mediaUrl = mediaUrl
        self.isAudioOnly = isAudioOnly
        self.chaptersUrl = chaptersUrl
        self.episodeNumber = episodeNumber
        self.hlsUrl = hlsUrl
        self.createdDate = createdDate
        self.isNew = isNew
    }
}
