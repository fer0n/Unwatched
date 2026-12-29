//
//  PackedRecordTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

final class PackedRecordTests: XCTestCase {
    private let context = DataProvider.newContext()

    private func count<T: PersistentModel>(_: T.Type) throws -> Int {
        try DataProvider.newContext().fetchCount(FetchDescriptor<T>())
    }

    // MARK: - Chapters

    private func videoWithRows(_ id: String) throws -> Video {
        let video = Video(title: id, url: nil, youtubeId: id, duration: 300)
        context.insert(video)
        let rows = ["Intro", "Middle", "End"].enumerated().map { index, title in
            Chapter(title: title, time: Double(index) * 60, endTime: Double(index + 1) * 60)
        }
        rows.forEach(context.insert)
        video.chapters = rows
        try context.save()
        return video
    }

    private func stored(_ id: String) throws -> Video {
        try XCTUnwrap(DataProvider.newContext().fetch(
            FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == id })
        ).first)
    }

    @MainActor
    func testAnEditLeavesTheRowsAndWinsOverThem() throws {
        let video = try videoWithRows("edited")

        ChapterService.setChapterActive(false, try XCTUnwrap(video.sortedChapterData.last), of: video)
        try context.save()

        XCTAssertEqual(try stored("edited").sortedChapterData.map(\.isActive), [true, true, false])
        XCTAssertEqual(try count(Chapter.self), 3, "older versions still read them")
        XCTAssertEqual(try count(ChapterSet.self), 1)
    }

    func testClearedChaptersDontComeBackFromTheRows() throws {
        let video = try videoWithRows("cleared")

        video.storeChapters(own: [])
        try context.save()

        XCTAssertFalse(try stored("cleared").hasStoredChapters)
    }

    func testTheNewerOfTwoSetsShows() throws {
        let video = try videoWithRows("twice")
        for (title, date) in [("New", Date.now), ("Old", Date.distantPast)] {
            let set = ChapterSet(youtubeId: "twice")
            set.update(own: [SendableChapter(0, title), SendableChapter(60, "Two")], merged: nil)
            set.updatedDate = date
            context.insert(set)
            set.video = video
        }
        try context.save()

        XCTAssertEqual(try stored("twice").storedChapters.first?.title, "New")
    }

    /// The player's context saves the position of a video it loaded before another one stored its chapters.
    func testSavingAnOutdatedVideoKeepsItsSet() throws {
        let video = try videoWithRows("outdated")
        _ = video.sortedChapterData
        let other = DataProvider.newContext()
        try XCTUnwrap(other.model(for: video.persistentModelID) as? Video).storeChapters()
        try other.save()

        video.elapsedSeconds = 42
        video.tags = []
        try context.save()

        XCTAssertNotNil(try stored("outdated").chapterSet)
        XCTAssertEqual(try stored("outdated").elapsedSeconds, 42)
    }

    func testAnEditWinsOverANewerAutomaticRefresh() throws {
        let video = try videoWithRows("refreshed")
        let edited = ChapterSet(youtubeId: "refreshed")
        edited.update(own: [SendableChapter(0, "Edited"), SendableChapter(60, "Two")], merged: nil, isEdit: true)
        edited.updatedDate = .distantPast
        let refreshed = ChapterSet(youtubeId: "refreshed")
        refreshed.update(own: [SendableChapter(0, "Refreshed"), SendableChapter(60, "Two")], merged: nil)
        for set in [edited, refreshed] {
            context.insert(set)
            set.video = video
        }
        try context.save()

        XCTAssertEqual(try stored("refreshed").storedChapters.first?.title, "Edited")
    }

    @MainActor
    func testOnlyWhatTheUserDoesCountsAsAnEdit() throws {
        let video = try videoWithRows("kinds")
        ChapterService.updateIfNeeded([SendableChapter(0, to: 60, "Ad"), SendableChapter(60, "Two")], video)
        XCTAssertEqual(video.chapterSet?.isEdited, false)

        ChapterService.setChapterActive(false, try XCTUnwrap(video.sortedChapterData.last), of: video)
        XCTAssertEqual(video.chapterSet?.isEdited, true)
    }

    func testChaptersFromANewerVersionAreNotOverwritten() throws {
        let video = try videoWithRows("newer")
        let data = Data("{\"v\":2}".utf8)
        let set = ChapterSet(youtubeId: "newer")
        set.ownData = data
        context.insert(set)
        set.video = video

        XCTAssertFalse(video.storeChapters(own: [SendableChapter(0, "Mine"), SendableChapter(60, "Two")]))
        XCTAssertEqual(set.ownData, data)
    }

    func testDuplicateAndUnownedSetsGo() async throws {
        let video = try videoWithRows("known")
        let sets = [("known", Date.now), ("known", .distantPast), ("unknown", .distantPast), ("notImported", .now)]
        for (id, date) in sets {
            let set = ChapterSet(youtubeId: id)
            set.update(own: [SendableChapter(0, "\(date == .distantPast)"), SendableChapter(60, "Two")], merged: nil)
            set.updatedDate = date
            context.insert(set)
            if id == "known", date == .distantPast { set.video = video }
        }
        try context.save()

        for _ in 0..<2 {
            _ = await CleanupActor().removeDuplicates(videoOnly: false)
            XCTAssertEqual(try stored("known").storedChapters.first?.title, "false", "the newer one")
        }
        let left = try DataProvider.newContext().fetch(FetchDescriptor<ChapterSet>())
        XCTAssertEqual(Set(left.map(\.youtubeId)), ["known", "notImported"], "a video can still arrive")
        XCTAssertEqual(left.count, 2)
    }

    /// Two devices each packed the rows they had. The later one had fewer.
    func testMergingPartlySyncedSetsLosesNoChapters() async throws {
        let video = try videoWithRows("partial")
        for (count, date) in [(12, Date.distantPast), (5, Date.now)] {
            let set = ChapterSet(youtubeId: "partial")
            set.update(own: (0..<count).map { SendableChapter(Double($0) * 10, "\($0)") }, merged: nil)
            set.updatedDate = date
            set.isConverted = true
            context.insert(set)
            set.video = video
        }
        try context.save()

        for _ in 0..<2 {
            _ = await CleanupActor().removeDuplicates(videoOnly: false)
            XCTAssertEqual(try stored("partial").storedChapters.map(\.title), (0..<12).map { "\($0)" })
        }
        XCTAssertEqual(try count(ChapterSet.self), 1)
    }

    /// What was merged from the video has to be saved along with its deletion.
    func testDeletingAnOutdatedVideoWithoutSaving() throws {
        let video = try videoWithRows("staged")
        let kept = Video(title: "kept", url: nil, youtubeId: "kept")
        context.insert(kept)
        try context.save()
        let other = DataProvider.newContext()
        let otherVideo = try XCTUnwrap(other.model(for: video.persistentModelID) as? Video)
        otherVideo.storeChapters()
        let rows = otherVideo.chapters ?? []
        rows.forEach(other.delete)
        try other.save()

        kept.elapsedSeconds = 5
        CleanupService.deleteVideos([video], save: false, context)
        try context.save()

        XCTAssertEqual(try stored("kept").elapsedSeconds, 5)
        XCTAssertEqual(try count(Video.self), 1)
        XCTAssertEqual(try count(ChapterSet.self), 0)
    }

    func testReadingChaptersOfALargeLibraryIsCheap() throws {
        for index in 0..<750 {
            let video = Video(title: "\(index)", url: nil, youtubeId: "large\(index)", duration: 900)
            context.insert(video)
            video.mergedChapters = (0..<12).map { Chapter(title: "\($0)", time: Double($0) * 60) }
            if index.isMultiple(of: 5) {
                video.storeChapters()
            }
        }
        try context.save()
        let fresh = DataProvider.newContext()
        let withRows = try XCTUnwrap(fresh.fetch(FetchDescriptor<Video>()).first { $0.chapterSet == nil })
        XCTAssertEqual(withRows.sortedChapterData.count, 12)

        let start = Date()
        for _ in 0..<200 { _ = withRows.sortedChapterData }
        let perRead = Date().timeIntervalSince(start) / 200 * 1000
        XCTAssertLessThan(perRead, 5, "milliseconds")
    }

    func testDeletingAVideoDeletesItsSet() throws {
        let video = try videoWithRows("gone")
        video.storeChapters()
        try context.save()

        CleanupService.deleteVideo(video, context)

        XCTAssertEqual(try count(ChapterSet.self), 0)
        XCTAssertEqual(try count(Chapter.self), 0)
    }

    // MARK: - Watch time

    private let month = Date(timeIntervalSince1970: 1_780_272_000)
    private var day: Date { month.addingTimeInterval(24 * 60 * 60) }

    private func entry(
        _ channel: String, _ date: Date, _ time: TimeInterval, finished: Int = 0
    ) -> SendableWatchTimeEntry {
        SendableWatchTimeEntry(
            date: date, channelId: channel, channelName: "Name", watchTime: time, finishedCount: finished
        )
    }

    private func pack(_ entries: [SendableWatchTimeEntry]) throws {
        let packed = WatchTimeMonth(month: month)
        packed.setEntries(entries)
        context.insert(packed)
        try context.save()
    }

    private func allDays() throws -> [String] {
        try WatchTimeMonth.allEntries(in: DataProvider.newContext())
            .map { "\($0.channelId) \($0.date == day ? 2 : 1) \($0.watchTime) \($0.finishedCount) \($0.channelName)" }
            .sorted()
    }

    func testADayThatIsThereTwiceCountsOnce() async throws {
        context.insert(WatchTimeEntry(date: day, channelId: "a", watchTime: 50, finishedCount: 3))
        try pack([entry("a", month, 10), entry("a", day, 100.123456, finished: 1), entry("b", day, 5)])

        XCTAssertEqual(try allDays(), ["a 1 10.0 0 Name", "a 2 100.123456 3 Name", "b 2 5.0 0 Name"])
        let stats = try await StatsActor().getStats()
        XCTAssertEqual(stats.count, 3)
    }

    func testDeletingStatisticsReachesPackedDays() async throws {
        try pack([entry("a", day, 100), entry("b", day, 100)])

        try await StatsActor().deleteStats(from: day, to: day.addingTimeInterval(60), channelId: "a")
        XCTAssertEqual(try allDays(), ["b 2 100.0 0 Name"])

        try await StatsActor().deleteStats(from: .distantPast, to: .distantFuture, channelId: nil)
        XCTAssertEqual(try count(WatchTimeMonth.self), 0)
    }

    func testWatchTimeAddsToAPackedDay() async throws {
        context.insert(Video(title: "v", url: nil, youtubeId: "v", youtubeChannelId: "channel"))
        try pack([entry("channel", day, 100, finished: 2)])

        try await StatsActor().addWatchTime([PendingWatchTime(videoId: "v", day: day): 20])
        XCTAssertEqual(try allDays(), ["channel 2 120.0 2 Name"])

        let fresh = DataProvider.newContext()
        let video = try XCTUnwrap(fresh.fetch(FetchDescriptor<Video>()).first)
        WatchTimeEntry.recordFinished(video, on: day.addingTimeInterval(12 * 60 * 60), adding: -1, in: fresh)
        try fresh.save()
        XCTAssertEqual(try allDays(), ["channel 2 120.0 1 Name"])
    }

    func testFinishedCountOfAPackedDayCanChange() throws {
        try pack([entry("channel", day, 100, finished: 2)])
        let video = Video(title: "v", url: nil, youtubeId: "v", youtubeChannelId: "channel")
        context.insert(video)

        WatchTimeEntry.recordFinished(video, on: day.addingTimeInterval(12 * 60 * 60), adding: -1, in: context)
        try context.save()

        XCTAssertEqual(try allDays(), ["channel 2 100.0 1 Name"])
        XCTAssertEqual(try count(WatchTimeEntry.self), 0)
    }

    func testDataFromANewerVersionIsLeftAlone() async throws {
        let unreadable = WatchTimeMonth(month: month)
        unreadable.data = Data("{\"v\":2}".utf8)
        context.insert(unreadable)
        try context.save()

        try await StatsActor().deleteStats(from: .distantPast, to: .distantFuture, channelId: nil)

        let kept = try DataProvider.newContext().fetch(FetchDescriptor<WatchTimeMonth>())
        XCTAssertEqual(kept.map(\.data), [Data("{\"v\":2}".utf8)])
    }

    func testRestoringABackupOfPackedDays() async throws {
        context.insert(Subscription(link: URL(string: "https://example.com"), title: "Sub"))
        try pack([entry("a", month, 10), entry("a", day, 100, finished: 1)])
        let before = try allDays()
        let backup = try UserDataService.decodeBackup(UserDataService.exportUserData())

        try await StatsActor().deleteStats(from: day, to: .distantFuture, channelId: nil)
        try await UserDataService.restoreVideoData(from: backup, mode: .addMissing)
        XCTAssertEqual(try allDays(), before)

        context.insert(WatchTimeEntry(date: day, channelId: "later", watchTime: 5))
        try context.save()
        try await UserDataService.restoreVideoData(from: backup, mode: .replaceAll)
        XCTAssertEqual(try allDays(), before, "exactly what the backup has")

        await CleanupService.deleteEverything()
        XCTAssertTrue(try allDays().isEmpty)
        try await UserDataService.restoreVideoData(from: backup, mode: .replaceAll)
        XCTAssertEqual(try allDays(), before)
    }
}
