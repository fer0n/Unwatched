//
//  BackgroundMonitorTests.swift
//  UnwatchedUITests
//

import XCTest
import UnwatchedShared

/// Covers what leaving the app does to playback once background playback is turned off.
@MainActor
final class BackgroundMonitorTests: PlayerManagerTestCase {
    private var savedSettings: [String: Any?] = [:]
    private var savedInBackground = true

    override func setUpWithError() throws {
        try super.setUpWithError()
        for key in [Const.backgroundPlayback, Const.pipAutoEnable] {
            savedSettings[key] = UserDefaults.standard.object(forKey: key)
        }
        savedInBackground = BackgroundMonitor.inBackground
        UserDefaults.standard.set(false, forKey: Const.backgroundPlayback)
        UserDefaults.standard.set(false, forKey: Const.pipAutoEnable)
        player.video = makeVideo()
        player.isLoading = nil
        player.isPlaying = true
        spy.commands.removeAll()
    }

    override func tearDownWithError() throws {
        BackgroundMonitor.stopTask?.cancel()
        BackgroundMonitor.stopTask = nil
        BackgroundMonitor.inBackground = savedInBackground
        for (key, value) in savedSettings {
            UserDefaults.standard.set(value, forKey: key)
        }
        try super.tearDownWithError()
    }

    func testStopsRightAwayWhenPipCannotStart() {
        BackgroundMonitor.stopPlayback(player)

        XCTAssertEqual(spy.withoutRateChanges, [.pause])
        XCTAssertFalse(player.isPlaying)
    }

    func testPodcastKeepsPlaying() {
        player.video?.mediaUrl = URL(string: "https://example.com/episode.mp3")
        XCTAssertEqual(player.video?.isPodcast, true)

        BackgroundMonitor.stopPlayback(player)

        XCTAssertNil(BackgroundMonitor.stopTask)
        XCTAssertEqual(spy.withoutRateChanges, [])
    }

    func testPipKeepsPlaying() {
        player.pipEnabled = true

        BackgroundMonitor.stopPlayback(player)

        XCTAssertEqual(spy.withoutRateChanges, [])
    }

    func testPipReportedAfterLeavingKeepsPlaying() async {
        UserDefaults.standard.set(true, forKey: Const.pipAutoEnable)

        BackgroundMonitor.stopPlayback(player)
        player.pipEnabled = true
        await BackgroundMonitor.stopTask?.value

        XCTAssertEqual(spy.withoutRateChanges, [])
    }

    func testStopsWhenPipDoesNotStart() async {
        UserDefaults.standard.set(true, forKey: Const.pipAutoEnable)

        BackgroundMonitor.stopPlayback(player)
        XCTAssertEqual(spy.withoutRateChanges, [])
        await BackgroundMonitor.stopTask?.value

        XCTAssertEqual(spy.withoutRateChanges, [.pause])
    }

    func testComingBackCancelsThePendingStop() async {
        UserDefaults.standard.set(true, forKey: Const.pipAutoEnable)

        BackgroundMonitor.stopPlayback(player)
        let task = BackgroundMonitor.stopTask
        BackgroundMonitor.handleActive()
        await task?.value

        XCTAssertEqual(spy.withoutRateChanges, [])
    }
}
