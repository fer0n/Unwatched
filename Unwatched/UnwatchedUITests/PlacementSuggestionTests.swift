//
//  PlacementSuggestionTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

@MainActor
final class PlacementSuggestionTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaults: UserDefaults!
    private var channel: Subscription!
    private var suggestion: PlacementSuggestion!
    private let suiteName = "PlacementSuggestionTests"
    private let today = Calendar.current.startOfDay(for: .now).addingTimeInterval(60 * 60 * 12)
    private var yesterday: Date { day(-1) }

    override func setUp() async throws {
        let schema = DataProvider.schema
        container = try ModelContainer(
            for: schema,
            configurations: [
                ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            ]
        )
        context = ModelContext(container)
        UserDefaults().removePersistentDomain(forName: suiteName)
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        suggestion = PlacementSuggestion(defaults: defaults)
        channel = Subscription(link: nil, title: "Tech", youtubeChannelId: "tech")
        context.insert(channel)
        try context.save()
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func addVideo(_ id: String) -> Video {
        let video = Video(title: id, url: nil, youtubeId: id)
        context.insert(video)
        video.subscription = channel
        return video
    }

    @discardableResult
    private func file(
        _ id: String,
        to placement: VideoPlacement? = .queueNext,
        at date: Date,
        inInbox: Bool = true
    ) throws -> Video {
        let video = addVideo(id)
        if inInbox {
            context.insert(InboxEntry(video))
        }
        try context.save()
        suggestion.willFile(video, to: placement, at: date, context)
        return video
    }

    private func fileThree(_ prefix: String = "v", to placement: VideoPlacement = .queueNext) throws {
        for index in 1...3 {
            try file("\(prefix)\(index)", to: placement, at: yesterday)
        }
    }

    private func fileHabit(_ prefix: String = "v", to placement: VideoPlacement = .queueNext) throws {
        try fileThree(prefix, to: placement)
        try file("\(prefix)4", to: placement, at: today)
    }

    private func clear(days: Int) throws {
        for index in 0..<days {
            try file("clear\(index)", to: .nothing, at: day(index - days + 1))
        }
    }

    private func day(_ offset: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: today) ?? today
    }

    func testSuggestsOnceItIsAHabit() throws {
        try fileThree()
        XCTAssertNil(suggestion.pending)
        try file("v4", at: today)
        XCTAssertEqual(suggestion.pending?.subscriptionId, channel.persistentModelID)
        XCTAssertEqual(suggestion.pending?.placement, .queueNext)
    }

    func testSuggestsQueueLast() throws {
        try fileHabit(to: .queueLast)
        XCTAssertEqual(suggestion.pending?.placement, .queueLast)
    }

    func testClearingNeedsEightDays() throws {
        try clear(days: 7)
        XCTAssertNil(suggestion.pending)
        suggestion = PlacementSuggestion(defaults: defaults)
        try file("last", to: .nothing, at: day(1))
        XCTAssertEqual(suggestion.pending?.placement, .nothing)
    }

    func testClearingManyInADayCountsOnce() throws {
        for date in [yesterday, today] {
            for index in 1...10 {
                try file("\(date)\(index)", to: .nothing, at: date)
            }
        }
        XCTAssertNil(suggestion.pending)
    }

    func testInterestBlocksStoppingTheChannel() throws {
        let signs: [(Video) -> Void] = [
            { $0.watchedDate = self.yesterday },
            { $0.bookmarkedDate = self.yesterday },
            { $0.deferDate = self.day(1) },
            { $0.elapsedSeconds = 60; $0.clearedDate = self.yesterday },
            { self.context.insert(QueueEntry(video: $0, order: 0)) }
        ]
        for (index, sign) in signs.enumerated() {
            channel = Subscription(link: nil, title: "\(index)", youtubeChannelId: "sign\(index)")
            context.insert(channel)
            let video = addVideo("liked\(index)")
            sign(video)
            try clear(days: 8)
            XCTAssertNil(suggestion.pending, "sign \(index)")
        }
    }

    func testClearedShortsAndStartedVideosAreNotCounted() throws {
        try clear(days: 7)
        for id in ["short", "started"] {
            let video = addVideo(id)
            video.isYtShort = id == "short"
            video.elapsedSeconds = id == "started" ? 60 : nil
            context.insert(InboxEntry(video))
            suggestion.willFile(video, to: .nothing, at: day(1), context)
        }
        XCTAssertNil(suggestion.pending)
    }

    func testUndoingTheLastFilingKeepsTheHabit() throws {
        try fileThree()
        let mistake = try file("mistake", at: today)
        XCTAssertNotNil(suggestion.pending)
        suggestion.pending = nil
        suggestion.handleUndo([mistake])

        defaults.removeObject(forKey: try XCTUnwrap(throttleDateKey))
        try file("v4", at: today)
        XCTAssertNotNil(suggestion.pending)
    }

    func testQueueingAndDeferringAreNoClears() throws {
        let deferred = addVideo("deferred")
        deferred.clearedDate = yesterday
        deferred.deferDate = day(1)
        for index in 1...3 {
            let video = try file("v\(index)", at: yesterday)
            VideoService.insertQueueEntries(at: 0, videos: [video], modelContext: context)
            XCTAssertNil(video.inboxEntry)
        }
        try file("v4", at: today)
        XCTAssertNotNil(suggestion.pending)
    }

    func testVideosOverTheEpisodeLimitAreNoClears() throws {
        channel.episodeLimit = 5
        let dropped = addVideo("dropped")
        dropped.clearedDate = yesterday
        try fileHabit()
        XCTAssertNotNil(suggestion.pending)
    }

    func testUndoingAnotherPlacementKeepsTheHabit() throws {
        try fileThree()
        suggestion.handleUndo([try file("stacked", to: nil, at: yesterday)])
        try file("v4", at: today)
        XCTAssertEqual(suggestion.pending?.placement, .queueNext)
    }

    func testASingleSessionIsNoHabit() throws {
        for index in 1...6 {
            try file("v\(index)", at: today)
        }
        XCTAssertNil(suggestion.pending)
    }

    func testFilingElsewhereStartsOver() throws {
        try fileThree()
        try file("other", to: .queueLast, at: yesterday)
        try file("v4", at: today)
        XCTAssertNil(suggestion.pending)
    }

    func testUndoTakesTheVideoBackOut() throws {
        try file("v1", at: yesterday)
        try file("v2", at: yesterday)
        suggestion.handleUndo([try file("v3", at: yesterday)])
        try file("v4", at: today)
        XCTAssertNil(suggestion.pending)
    }

    func testOnlyVideosFromTheInboxCount() throws {
        for index in 1...3 {
            try file("v\(index)", at: yesterday, inInbox: false)
        }
        try file("v4", at: today)
        XCTAssertNil(suggestion.pending)
    }

    func testAVideoClearedUnseenBlocksIt() throws {
        let cleared = addVideo("cleared")
        cleared.clearedDate = yesterday
        try fileHabit()
        XCTAssertNil(suggestion.pending)
    }

    func testUndoingAClearUnblocksIt() throws {
        let video = addVideo("cleared")
        context.insert(InboxEntry(video))
        try context.save()

        VideoService.clearEntries(from: video, modelContext: context)
        XCTAssertNotNil(video.clearedDate)
        VideoService.moveVideoToInbox(video, modelContext: context)
        try fileHabit()
        XCTAssertNotNil(suggestion.pending)
    }

    func testABlockedChannelLeavesTheDayToOthers() throws {
        let cleared = addVideo("cleared")
        cleared.clearedDate = yesterday
        try fileHabit()
        XCTAssertNil(suggestion.pending)

        channel = Subscription(link: nil, title: "Music", youtubeChannelId: "music")
        context.insert(channel)
        try fileHabit("music")
        XCTAssertEqual(suggestion.pending?.title, "Music")
    }

    func testClearedShortsOnlyBlockWhileShortsAreShown() throws {
        let short = addVideo("short")
        short.isYtShort = true
        short.clearedDate = yesterday

        channel.shortsSetting = .show
        try fileHabit("shown")
        XCTAssertNil(suggestion.pending)

        channel.shortsSetting = .hide
        try fileHabit("hidden")
        XCTAssertNotNil(suggestion.pending)
    }

    func testAWatchedVideoDoesNotBlockIt() throws {
        let watched = addVideo("watched")
        watched.clearedDate = yesterday
        watched.watchedDate = yesterday
        try fileHabit()
        XCTAssertNotNil(suggestion.pending)
    }

    func testOnlyChannelsGoingToTheInboxAreSuggested() throws {
        channel.videoPlacement = .queueLast
        try fileHabit("own")
        channel.videoPlacement = .defaultPlacement
        defaults.set(VideoPlacement.queueNext.rawValue, forKey: Const.defaultVideoPlacement)
        try fileHabit("default")
        XCTAssertNil(suggestion.pending)
    }

    func testShownOnceADayAndTwicePerChannel() throws {
        try fileHabit("a")
        XCTAssertNotNil(suggestion.pending)
        suggestion.pending = nil

        try fileHabit("b")
        XCTAssertNil(suggestion.pending, "already shown today")

        for expected in [true, false] {
            defaults.removeObject(forKey: try XCTUnwrap(throttleDateKey))
            try fileHabit("c\(expected)")
            XCTAssertEqual(suggestion.pending != nil, expected)
            suggestion.pending = nil
        }
    }

    private var throttleDateKey: String? {
        defaults.persistentDomain(forName: suiteName)?.first { $0.value is Date }?.key
    }
}
