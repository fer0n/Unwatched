//
//  LibrarySyncTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// swiftlint:disable all
class LibrarySyncTests: XCTestCase {
    private let queued = "queued00001"
    private let inbox = "inbox000001"
    private let watched = "watched0001"
    private let unknown = "unknown0001"
    private let episode = "pod-0123456789abcdef01234567"

    private let old = Date.now.addingTimeInterval(-10 * 24 * 60 * 60)
    private let exportDate = Date.now.addingTimeInterval(-60 * 60)
    private var afterExport: Date { exportDate.addingTimeInterval(60) }

    override func setUp() async throws {
        await CleanupService.deleteEverything()
    }

    override func tearDown() async throws {
        await CleanupService.deleteEverything()
    }

    private func makeLibrary() throws {
        let context = DataProvider.newContext()
        let channel = Subscription(link: URL(string: "https://example.com/a"), title: "Channel", youtubeChannelId: "channelA")
        let show = Subscription(link: URL(string: "https://example.com/feed?a=1&b=2"), title: "Show", isPodcast: true)
        context.insert(channel)
        context.insert(show)

        func make(_ id: String, _ sub: Subscription) -> Video {
            let video = Video(title: id, url: nil, youtubeId: id, publishedDate: old, createdDate: old)
            context.insert(video)
            video.subscription = sub
            return video
        }
        let queuedVideo = make(queued, channel)
        queuedVideo.elapsedSeconds = 50
        let entry = QueueEntry(video: queuedVideo, order: 0)
        context.insert(entry)
        queuedVideo.queueEntry = entry

        let inboxVideo = make(inbox, channel)
        let inboxEntry = InboxEntry(inboxVideo)
        context.insert(inboxEntry)
        inboxVideo.inboxEntry = inboxEntry

        let watchedVideo = make(watched, channel)
        watchedVideo.watchedDate = old
        watchedVideo.bookmarkedDate = old

        let podcast = make(episode, show)
        podcast.mediaUrl = URL(string: "https://example.com/1.mp3")
        podcast.watchedDate = old
        try context.save()
    }

    private func export(
        _ kind: SubscriptionExportKind = .all,
        _ contents: Set<LibraryContent> = Set(LibraryContent.allCases),
        since: Date? = nil
    ) throws -> LibraryFile {
        let file = try LibraryExporter(
            context: DataProvider.newContext(), kind: kind, contents: contents, watchedSince: since
        ).export()
        return try LibraryFile.decoded(from: file.encoded())
    }

    @discardableResult
    private func merge(
        _ media: [LibraryFile.Media], date: Date? = nil, loaded: String? = nil
    ) throws -> (result: LibraryImporter.Result, didSave: Bool) {
        let context = DataProvider.newContext()
        var didSave = false
        let observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: context, queue: nil
        ) { _ in didSave = true }
        defer { NotificationCenter.default.removeObserver(observer) }
        var importer = LibraryImporter(context: context, fileDate: date ?? exportDate, loadedVideoId: loaded)
        return (try importer.merge(media), didSave)
    }

    private func change(_ id: String, _ change: (Video, ModelContext) -> Void) throws {
        let context = DataProvider.newContext()
        change(try XCTUnwrap(video(id, context)), context)
        try context.save()
    }

    private func video(_ id: String, _ context: ModelContext) throws -> Video? {
        try context.fetch(FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == id })).first
    }

    private func video(_ id: String) throws -> Video {
        try XCTUnwrap(video(id, DataProvider.newContext()))
    }

    private func queueIds() throws -> [String] {
        try DataProvider.newContext()
            .fetch(FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)])).compactMap { $0.video?.youtubeId }
    }

    private func inboxIds() throws -> [String] {
        try DataProvider.newContext().fetch(FetchDescriptor<InboxEntry>()).compactMap { $0.video?.youtubeId }
    }

    private func finishedCount() throws -> Int {
        try DataProvider.newContext().fetch(FetchDescriptor<WatchTimeEntry>()).reduce(0) { $0 + $1.finishedCount }
    }

    private func item(_ id: String, in file: LibraryFile) throws -> LibraryFile.Media {
        try XCTUnwrap(file.media?.first { $0.id == id })
    }

    // MARK: - Export

    func testExportFilters() throws {
        try makeLibrary()
        let all = try export()
        XCTAssertEqual(Set(all.media?.map(\.id) ?? []), [queued, inbox, watched, episode])
        XCTAssertEqual(all.media?.first?.id, queued)
        XCTAssertEqual(all.subscriptions?.count, 2)

        let podcasts = try export(.podcasts)
        XCTAssertEqual(podcasts.media?.map(\.id), [episode])
        XCTAssertEqual(podcasts.subscriptions?.map(\.title), ["Show"])

        XCTAssertNil(try export(.all, [.subscriptions]).media)
        let queue = try export(.all, [.queue])
        XCTAssertNil(queue.subscriptions)
        XCTAssertEqual(queue.media?.map(\.id), [queued])

        XCTAssertEqual(try export(.all, [.history], since: exportDate).media?.count, 0)
        XCTAssertEqual(try export(.all, [.history]).media?.count, 2)
    }

    func testImportingTheExportWritesNothing() throws {
        try makeLibrary()
        let file = try export()
        let (result, didSave) = try merge(XCTUnwrap(file.media), date: file.date)
        XCTAssertEqual(result.changed, 0)
        XCTAssertFalse(didSave)
    }

    func testImportIntoEmptyLibrary() async throws {
        try makeLibrary()
        let file = try export()
        await CleanupService.deleteEverything()

        let media = try XCTUnwrap(file.media)
        XCTAssertEqual(try merge(media, date: file.date).result.changed, 4)
        XCTAssertEqual(try queueIds(), [queued])
        XCTAssertEqual(try inboxIds(), [inbox])
        XCTAssertEqual(try video(queued).elapsedSeconds, 50)
        XCTAssertNotNil(try video(watched).bookmarkedDate)
        XCTAssertTrue(try video(episode).isPodcast)
        XCTAssertFalse(try merge(media, date: file.date).didSave)
    }

    // MARK: - Watched

    func testWatchedElsewhereLeavesTheQueueAndCountsOnce() throws {
        try makeLibrary()
        var media = try item(queued, in: export())
        media.watched = true
        media.watchedDate = afterExport
        try merge([media])
        XCTAssertEqual(try queueIds(), [])
        XCTAssertNotNil(try video(queued).watchedDate)
        XCTAssertEqual(try finishedCount(), 1)

        XCTAssertFalse(try merge([media]).didSave)
        XCTAssertEqual(try queueIds(), [])
        XCTAssertEqual(try finishedCount(), 1)
    }

    func testWatchedWithoutADateLeavesTheQueue() throws {
        try makeLibrary()
        var media = try item(queued, in: export())
        media.watched = true
        try merge([media])
        XCTAssertEqual(try queueIds(), [])
        XCTAssertFalse(try merge([media]).didSave)
    }

    func testUnwatchAndUnbookmark() throws {
        try makeLibrary()
        let media = LibraryFile.Media(id: watched, watched: false, bookmarked: false)
        try change(watched) { video, _ in
            video.watchedDate = self.afterExport
            video.bookmarkedDate = self.afterExport
        }
        XCTAssertFalse(try merge([media]).didSave, "both are newer than the file")

        try change(watched) { video, _ in
            video.watchedDate = self.old
            video.bookmarkedDate = self.old
        }
        try merge([media])
        XCTAssertNil(try video(watched).watchedDate)
        XCTAssertNil(try video(watched).bookmarkedDate)
    }

    func testWatchedThereBeforeTheExportLeavesTheQueue() throws {
        try makeLibrary()
        var media = try item(queued, in: export())
        media.watched = true
        media.watchedDate = old
        try merge([media])
        XCTAssertEqual(try queueIds(), [])
    }

    // MARK: - Position

    func testPositionMerge() throws {
        try makeLibrary()
        func merged(ours: Double?, theirs: Double, exported: Double?) throws -> Double? {
            try change(queued) { video, _ in video.elapsedSeconds = ours }
            try merge([.init(id: queued, position: theirs, exported: exported.map { .init(position: $0) })])
            return try video(queued).elapsedSeconds
        }
        XCTAssertEqual(try merged(ours: 50, theirs: 20, exported: 50), 20, "rewound there")
        XCTAssertEqual(try merged(ours: 10, theirs: 50, exported: 50), 10, "rewound here")
        XCTAssertEqual(try merged(ours: 80, theirs: 90, exported: 50), 90)
        XCTAssertEqual(try merged(ours: 80, theirs: 60, exported: 50), 80)
        XCTAssertEqual(try merged(ours: nil, theirs: 30, exported: nil), 30)
    }

    func testLoadedVideoPositionIsLeftToThePlayer() throws {
        try makeLibrary()
        let (result, didSave) = try merge([.init(id: queued, position: 70)], loaded: queued)
        XCTAssertEqual(result.loadedVideoPosition, 70)
        XCTAssertFalse(didSave)
    }

    // MARK: - Lists

    func testMovingBetweenLists() throws {
        try makeLibrary()
        try merge([
            .init(id: inbox, list: .queue, exported: .init(list: .inbox)),
            .init(id: queued, list: .cleared, exported: .init(list: .queue))
        ])
        XCTAssertEqual(try queueIds(), [inbox])
        XCTAssertEqual(try inboxIds(), [])
    }

    func testClearedOrMovedHereSinceTheExportStays() throws {
        try makeLibrary()
        let file = try export()
        try change(queued) { video, context in
            VideoService.clearEntries(from: video, modelContext: context)
        }
        try change(inbox) { video, context in
            QueueInsertionService.insertQueueEntries(at: -1, videos: [video], modelContext: context)
        }
        XCTAssertFalse(try merge(XCTUnwrap(file.media), date: file.date).didSave)
        XCTAssertEqual(try queueIds(), [inbox])
        XCTAssertEqual(try inboxIds(), [])
    }

    func testMovedOnBothSidesKeepsOurs() throws {
        try makeLibrary()
        try change(inbox) { video, context in
            QueueInsertionService.insertQueueEntries(at: -1, videos: [video], modelContext: context)
        }
        try merge([.init(id: inbox, list: .cleared, exported: .init(list: .inbox))])
        XCTAssertEqual(try queueIds(), [queued, inbox])
    }

    func testUndoneHereSinceTheExportStaysUndone() throws {
        try makeLibrary()
        let file = try export()
        try change(watched) { video, context in
            video.watchedDate = nil
            video.bookmarkedDate = nil
            video.elapsedSeconds = nil
            QueueInsertionService.insertQueueEntries(at: -1, videos: [video], modelContext: context)
        }
        XCTAssertFalse(try merge(XCTUnwrap(file.media), date: file.date).didSave)
        XCTAssertEqual(try queueIds(), [queued, watched])
        XCTAssertEqual(try finishedCount(), 0)
    }

    func testUnchangedFileFillsVideosAddedAfterTheExport() async throws {
        try makeLibrary()
        let file = try export()
        await CleanupService.deleteEverything()
        let context = DataProvider.newContext()
        for id in [queued, watched] {
            context.insert(Video(title: id, url: nil, youtubeId: id))
        }
        try context.save()
        try merge(XCTUnwrap(file.media), date: file.date)
        XCTAssertEqual(try queueIds(), [queued])
        XCTAssertNotNil(try video(watched).watchedDate)
        XCTAssertNotNil(try video(watched).bookmarkedDate)
    }

    func testInboxVideoOfARemovedSubscriptionStaysAway() async throws {
        try makeLibrary()
        let file = try export()
        let context = DataProvider.newContext()
        let channel = try XCTUnwrap(context.fetch(FetchDescriptor<Subscription>()).first { !$0.isPodcast })
        try await SubscriptionService.deleteSubscriptions([channel.persistentModelID]).value
        XCTAssertFalse(try merge(XCTUnwrap(file.media), date: file.date).didSave)
        XCTAssertEqual(try inboxIds(), [])

        let changes = try await LibrarySyncActor().subscriptionChanges(XCTUnwrap(file.subscriptions), fileDate: file.date)
        XCTAssertEqual(changes.toAdd.count, 0, "unsubscribed since the export")
    }

    func testUnknownMedia() throws {
        let result = try merge([
            .init(id: unknown, title: "New", list: .queue),
            .init(id: "not a video id", title: "Bad", list: .queue),
            .init(id: episode, type: .podcast, title: "No audio", list: .queue),
            .init(id: queued, title: "Nothing to record")
        ]).result
        XCTAssertEqual(result.changed, 1)
        XCTAssertEqual(result.skipped, ["Bad", "No audio"])
        XCTAssertEqual(try queueIds(), [unknown])
        XCTAssertEqual(try DataProvider.newContext().fetchCount(FetchDescriptor<Video>()), 1)
    }

    // MARK: - Files

    func testDecoding() throws {
        func decode(_ json: String) throws -> LibraryFile { try LibrarySyncService.parse(Data(json.utf8)) }
        let head = #""format":"unwatched-data","version":1"#
        XCTAssertNoThrow(try decode("\n{\(head),\"date\":\"2026-12-24T10:00:00Z\"}"))
        XCTAssertNoThrow(try decode("{\(head),\"date\":\"2026-12-24T10:00:00.123Z\"}"))
        XCTAssertNoThrow(try decode("{\(head),\"date\":\"2026-12-24T10:00:00+01:00\"}"))
        XCTAssertThrowsError(try decode("{\(head)}"))
        XCTAssertThrowsError(try decode(#"{"format":"unwatched-data","version":2,"date":5}"#)) {
            guard case LibraryFileError.newerVersion = $0 else { return XCTFail("\($0)") }
        }
        XCTAssertThrowsError(try decode(#"{"format":"other","version":1,"date":"2026-12-24T10:00:00Z"}"#))
        XCTAssertThrowsError(try decode("hello"))
    }

    func testOPMLRoundTrip() throws {
        let podcast = "https://example.com/feed?a=1&b=2"
        let data = OPMLWriter.data(for: [
            ("Show <\"&\">", URL(string: podcast)),
            ("Channel", try YoutubeUrlParser.getFeedUrl(fromChannelId: "channelA")),
            ("Playlist", try YoutubeUrlParser.getFeedUrl(fromPlaylistId: "PL1"))
        ])
        let feeds = try XCTUnwrap(LibrarySyncService.parse(data).subscriptions)
        XCTAssertEqual(feeds.map(\.title), ["Show <\"&\">", "Channel", "Playlist"])
        XCTAssertEqual(feeds.map(\.type), [.podcast, .youtube, .youtube])
        XCTAssertEqual(feeds[0].feedUrl?.absoluteString, podcast)
        XCTAssertEqual(feeds[1].channelId, "channelA")
        XCTAssertEqual(feeds[2].playlistId, "PL1")
    }

    func testSubscriptionChanges() async throws {
        try makeLibrary()
        let file = try export()
        var removed = try XCTUnwrap(file.subscriptions?.first { $0.type == .podcast })
        removed.subscribed = false
        let kept = try XCTUnwrap(file.subscriptions?.first { $0.type == .youtube })
        let added = LibraryFile.Feed(type: .youtube, channelId: "channelB")

        let invalid = LibraryFile.Feed(type: .podcast, title: "No url")

        let changes = try await LibrarySyncActor()
            .subscriptionChanges([removed, kept, added, invalid], fileDate: .now)
        XCTAssertEqual(changes.toAdd.map(\.youtubeChannelId), ["channelB"])
        XCTAssertEqual(changes.toRemove.count, 1)
        XCTAssertEqual(changes.skipped, ["No url"])
        XCTAssertEqual(
            LibraryFile.Feed(type: .podcast, feedUrl: URL(string: "http://example.com/feed")).key,
            LibraryFile.Feed(type: .podcast, feedUrl: URL(string: "https://example.com/feed")).key
        )
    }
}
// swiftlint:enable all
