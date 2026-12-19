//
//  PlaybackPersistenceTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

@MainActor
final class PlaybackPersistenceTests: PlayerManagerTestCase {
    private var savedSettings: [(String, Any?)] = []

    override func setUp() async throws {
        savedSettings = [Const.continuousPlay, Const.playbackPositionBackup]
            .map { ($0, UserDefaults.standard.object(forKey: $0)) }
        UserDefaults.standard.set(true, forKey: Const.playbackPositionBackup)
        PlaybackPositionBackup.applyToStore()
    }

    override func tearDown() async throws {
        for (key, value) in savedSettings {
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    private func storedVideo(_ id: String) throws -> Video {
        let video = Video(title: id, url: URL(string: "https://youtu.be/\(id)"), youtubeId: id, duration: 600)
        DataProvider.mainContext.insert(video)
        try DataProvider.mainContext.save()
        return video
    }

    private func storedPosition(_ id: String) throws -> Double? {
        let fetch = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == id })
        return try XCTUnwrap(DataProvider.newContext().fetch(fetch).first).elapsedSeconds
    }

    func testImmediatePositionIsInTheStoreRightAway() throws {
        player.video = try storedVideo("position")
        player.updateElapsedTime(123, videoId: "position", immediate: true)
        XCTAssertEqual(try storedPosition("position"), 123)
    }

    func testImmediatePositionOutranksAPendingSave() async throws {
        player.video = try storedVideo("pending")
        player.updateElapsedTime(50, videoId: "pending")
        try await Task.sleep(for: .milliseconds(50))
        player.updateElapsedTime(60, videoId: "pending", immediate: true)
        VideoService.commitPendingVideoUpdates()
        XCTAssertEqual(try storedPosition("pending"), 60)
    }

    func testABackedUpPositionIsRestoredOnce() throws {
        let video = try storedVideo("backup")
        PlaybackPositionBackup.record(77, youtubeId: "backup", force: true)

        PlaybackPositionBackup.applyToStore()
        XCTAssertEqual(try storedPosition("backup"), 77)

        video.elapsedSeconds = 200
        try DataProvider.mainContext.save()
        PlaybackPositionBackup.applyToStore()
        XCTAssertEqual(try storedPosition("backup"), 200)
    }

    func testABackupDoesNotReopenAWatchedVideo() throws {
        let video = try storedVideo("finished")
        video.watchedDate = .now
        video.elapsedSeconds = 600
        try DataProvider.mainContext.save()
        PlaybackPositionBackup.record(77, youtubeId: "finished", force: true)

        PlaybackPositionBackup.applyToStore()
        XCTAssertEqual(try storedPosition("finished"), 600)
    }

    func testAPauseWithoutMediaCarriesNoPosition() {
        let url = "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
        let empty = PausePayload("null,playback,\(url)")
        XCTAssertNil(empty.time)
        XCTAssertEqual(empty.playbackId, "playback")

        let playing = PausePayload("12.5,playback,\(url)")
        XCTAssertEqual(playing.time, 12.5)
        XCTAssertEqual(playing.videoId, "dQw4w9WgXcQ")
    }

    func testWhatHappensAtTheEndOfAVideo() {
        UserDefaults.standard.set(true, forKey: Const.continuousPlay)
        XCTAssertEqual(player.videoEndAction(), .continuousPlay)

        UserDefaults.standard.set(false, forKey: Const.continuousPlay)
        XCTAssertEqual(player.videoEndAction(), .finish)
    }

    func testMarkingWatchedTakesTheVideoOutOfQueueAndInbox() throws {
        let video = try storedVideo("watched")
        let store = DataProvider.mainContext
        store.insert(QueueEntry(video: video, order: 100))
        store.insert(InboxEntry(video))
        try store.save()

        VideoService.setVideoWatched(video, modelContext: store)

        let fresh = DataProvider.newContext()
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<QueueEntry>()), 0)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<InboxEntry>()), 0)
        let stored = try XCTUnwrap(fresh.fetch(FetchDescriptor<Video>()).first)
        XCTAssertNotNil(stored.watchedDate)
        XCTAssertNotNil(stored.clearedDate)
    }
}
