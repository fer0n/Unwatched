//
//  PlayerTransitionTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

@MainActor
final class PlayerTransitionTests: PlayerManagerTestCase {
    private var current: Video!
    private var next: Video!
    private var showMenu = false
    private var swipedBelow = true

    override func setUpWithError() throws {
        try super.setUpWithError()
        current = makeVideo(youtubeId: "current")
        next = makeVideo(youtubeId: "next")
        player.video = current
        player.isLoading = nil
        showMenu = NavigationManager.shared.showMenu
        swipedBelow = SheetPositionReader.shared.swipedBelow
        showMiniPlayer(false)
    }

    override func tearDownWithError() throws {
        player.cancelVideoTransition()
        NavigationManager.shared.showMenu = showMenu
        SheetPositionReader.shared.swipedBelow = swipedBelow
        try super.tearDownWithError()
    }

    func testIncomingVideoIsDisplayedBeforeItIsSwappedIn() async throws {
        player.setNextVideo(next, .userInteraction)

        XCTAssertEqual(player.video?.youtubeId, "current")
        XCTAssertEqual(player.displayedVideo?.youtubeId, "next")
        XCTAssertTrue(player.isPlayingOrStarting)

        try await waitForSwap()
        XCTAssertEqual(player.video?.youtubeId, "next")
        XCTAssertNil(player.incomingVideo)
        XCTAssertTrue(player.transitionCovered)
    }

    func testOutgoingVideoDoesNotEndTheTransition() {
        player.setNextVideo(next, .userInteraction)
        player.endVideoTransition()

        XCTAssertTrue(player.transitionCovered)
    }

    func testPauseDuringTheFadeKeepsTheNextVideoFromStarting() async throws {
        player.setNextVideo(next, .userInteraction)
        player.handlePlayButton()

        XCTAssertFalse(player.isPlayingOrStarting)
        try await waitForSwap()
        XCTAssertEqual(player.videoSource, .nextUp)
    }

    func testPlayAfterPauseDuringTheFadeStartsTheNextVideo() async throws {
        player.setNextVideo(next, .userInteraction)
        player.handlePlayButton()
        player.handlePlayButton()

        XCTAssertTrue(player.isPlayingOrStarting)
        try await waitForSwap()
        XCTAssertEqual(player.videoSource, .userInteraction)
    }

    func testClearingTheVideoDuringTheFadeKeepsItCleared() async throws {
        player.setNextVideo(next, .userInteraction)
        player.setNextVideo(nil, .nextUp)

        XCTAssertFalse(player.transitionCovered)
        try await waitForSwap()
        XCTAssertNil(player.video)
    }

    func testPausingAStartedVideoEndsTheTransition() async throws {
        player.setNextVideo(next, .userInteraction)
        try await waitForSwap()
        player.unstarted = false
        player.reportPaused()

        XCTAssertFalse(player.transitionCovered)
    }

    func testVideosFadeToBlackAtFullWidth() {
        player.setNextVideo(next, .userInteraction)

        XCTAssertTrue(player.transitionIsBlack)
    }

    func testTheMiniPlayerKeepsTheArtwork() {
        showMiniPlayer(true)
        player.setNextVideo(next, .userInteraction)

        XCTAssertFalse(player.transitionIsBlack)
    }

    func testAPodcastKeepsTheArtworkEvenDuringABlackFade() {
        player.setNextVideo(next, .userInteraction)
        let podcast = makeVideo(youtubeId: "podcast")
        podcast.mediaUrl = URL(string: "https://example.com/episode.mp3")
        XCTAssertTrue(podcast.isPodcast)
        player.setNextVideo(podcast, .userInteraction)

        XCTAssertFalse(player.transitionIsBlack)
    }

    func testArtworkAlreadyShownStaysForTheNextVideo() {
        showMiniPlayer(true)
        player.setNextVideo(next, .userInteraction)
        showMiniPlayer(false)
        player.setNextVideo(makeVideo(youtubeId: "third"), .userInteraction)

        XCTAssertFalse(player.transitionIsBlack)
    }

    private func showMiniPlayer(_ isShown: Bool) {
        NavigationManager.shared.showMenu = isShown
        SheetPositionReader.shared.swipedBelow = !isShown
    }

    private func waitForSwap() async throws {
        try await Task.sleep(for: .seconds(PlayerManager.videoTransitionFade + 0.3))
    }
}
