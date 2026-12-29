//
//  PlayerBackendDispatchTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

/// Covers what reaches the playback engine, and what deliberately doesn't.
@MainActor
final class PlayerBackendDispatchTests: PlayerManagerTestCase {

    // MARK: - Seeking

    func testSeekReachesTheEngine() {
        player.seek(to: 42)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(42)])
    }

    /// The regression this refactor exists for: two seeks in quick succession used to be written to
    /// one optional and the second overwrote the first before any view got to look at it, so a fast
    /// double chapter-skip only moved once.
    func testTwoSeeksInARowBothReachTheEngine() {
        player.seek(to: 30)
        player.seek(to: 60)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(30), .seek(60)])
    }

    func testSeekPastTheEndClampsShortOfIt() {
        player.video = makeVideo(duration: 600)
        spy.commands.removeAll()

        player.seek(to: 900)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(600 - Const.seekToEndBuffer)])
    }

    func testRelativeSeekReachesTheEngineAndMovesTheScrubber() {
        player.video = makeVideo(duration: 600)
        player.currentTime = 100
        spy.commands.removeAll()

        XCTAssertTrue(player.seekForward(20))

        XCTAssertEqual(spy.withoutRateChanges, [.seek(120)])
        XCTAssertEqual(player.currentTime, 120)
    }

    /// With no video there is nothing to seek in, and the engine shouldn't be poked.
    func testRelativeSeekWithoutAVideoDoesNothing() {
        XCTAssertFalse(player.seekForward(20))

        XCTAssertEqual(spy.withoutRateChanges, [])
    }

    // MARK: - Position

    func testAReportedPositionIsNotRewoundByTheNextSave() {
        let video = makeVideo()
        player.video = video
        player.currentTime = 100

        player.updateElapsedTime(101.7, videoId: video.youtubeId)
        player.updateElapsedTime(immediate: true)

        XCTAssertEqual(player.currentTime, 101.7)
        XCTAssertEqual(video.elapsedSeconds, 101.7)
    }

    func testAPositionReportedForAnotherVideoIsIgnored() {
        player.video = makeVideo()
        player.currentTime = 100

        player.updateElapsedTime(300, videoId: "previous")

        XCTAssertEqual(player.currentTime, 100)
    }

    // MARK: - The speed counted for the recent speeds

    func testTheCountedSpeedFollowsTheVideo() {
        let subscription = Subscription(link: nil, title: "Fast", youtubeChannelId: "fast")
        subscription.customSpeedSetting = 1.7
        context.insert(subscription)
        let video = makeVideo()
        video.subscription = subscription

        player.video = nil
        player.trackSpeedUsage()
        XCTAssertEqual(PlayerManager.trackedSpeed, player.defaultPlaybackSpeed)

        player.video = video
        player.trackSpeedUsage()
        XCTAssertEqual(PlayerManager.trackedSpeed, 1.7)
    }

    /// A speed set on the channel's page reaches the engine when it's applied or playback resumes.
    func testTheCountedSpeedIsLookedUpAgainOnceAnotherOneMayPlay() {
        let subscription = Subscription(link: nil, title: "Fast", youtubeChannelId: "fast")
        subscription.customSpeedSetting = 1.7
        context.insert(subscription)
        let video = makeVideo()
        video.subscription = subscription
        player.video = video
        player.play()
        player.trackSpeedUsage()

        subscription.customSpeedSetting = 1.4
        player.applyPlaybackSpeed()
        player.trackSpeedUsage()
        XCTAssertEqual(PlayerManager.trackedSpeed, 1.4)

        subscription.customSpeedSetting = 1.2
        player.pause()
        player.play()
        player.trackSpeedUsage()
        XCTAssertEqual(PlayerManager.trackedSpeed, 1.2)
    }

    // MARK: - Play / pause, and the engine reporting back

    func testPlayCommandsTheEngine() {
        player.play()

        XCTAssertEqual(spy.withoutRateChanges, [.play])
        XCTAssertTrue(player.isPlaying)
    }

    func testPauseCommandsTheEngine() {
        player.play()
        spy.commands.removeAll()

        player.pause()

        XCTAssertEqual(spy.withoutRateChanges, [.pause])
        XCTAssertFalse(player.isPlaying)
    }

    /// The page's own controls report that playback started.
    func testReportedPlayingUpdatesStateWithoutCommandingTheEngine() {
        player.reportPlaying()

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertTrue(player.isPlaying)
    }

    func testReportedPausedUpdatesStateWithoutCommandingTheEngine() {
        player.play()
        spy.commands.removeAll()

        player.reportPaused()

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertFalse(player.isPlaying)
    }

    /// `handlePlayButton` is the one the play button and the shortcuts go through.
    func testPlayButtonTogglesAndCommandsEachWay() {
        player.handlePlayButton()
        XCTAssertEqual(spy.withoutRateChanges, [.play])

        spy.commands.removeAll()
        player.handlePlayButton()
        XCTAssertEqual(spy.withoutRateChanges, [.pause])
    }

    /// Pausing while the page is still loading used to be undone by the auto-start that runs once it finishes.
    func testPauseWhileLoadingCancelsThePendingAutoStart() {
        player.isLoading = Date()
        player.videoSource = .userInteraction

        player.pause()
        spy.commands.removeAll()

        player.isLoading = nil
        player.handleAutoStart(nil)

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertFalse(player.isPlaying)
    }

    /// The same for a player switch, which starts again only if it was playing before.
    func testPauseWhileLoadingCancelsAHotSwapResume() {
        player.isLoading = Date()
        player.previousIsPlaying = true
        player.videoSource = .hotSwap

        player.pause()
        spy.commands.removeAll()

        player.isLoading = nil
        player.handleAutoStart(nil)

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertFalse(player.isPlaying)
    }

    /// Nothing is loading, so the pause is a plain pause and a later start is unaffected.
    func testPauseWhileLoadedLeavesTheSourceAlone() {
        player.videoSource = .userInteraction

        player.pause()
        spy.commands.removeAll()

        player.handleAutoStart(nil)

        XCTAssertEqual(spy.withoutRateChanges, [.play])
        XCTAssertTrue(player.isPlaying)
    }

    // MARK: - Launch restore

    #if os(iOS)
    func testRestoredVideoDoesNotSwitchToTheNativePlayer() {
        let defaults = UserDefaults.standard
        let previousType = defaults.string(forKey: Const.playerType)
        let previousInBackground = BackgroundMonitor.inBackground
        defer {
            defaults.set(previousType, forKey: Const.playerType)
            defaults.set(false, forKey: Const.nativeFallbackActive)
            BackgroundMonitor.inBackground = previousInBackground
        }
        defaults.set(PlayerTypeSetting.youtubeEmbedded.rawValue, forKey: Const.playerType)
        defaults.set(false, forKey: Const.nativeFallbackActive)
        BackgroundMonitor.inBackground = true

        player.switchToNativeForBackgroundPlayback(.restore)

        XCTAssertEqual(PlayerTypeSetting.stored, .youtubeEmbedded)
        XCTAssertFalse(player.nativeFallbackActive)
    }
    #endif

    // MARK: - Picture in picture

    func testSetPipCommandsTheEngine() {
        player.setPip(true)

        XCTAssertEqual(spy.withoutRateChanges, [.setPip(true)])
        XCTAssertTrue(player.pipEnabled)
    }

    func testTogglePipCommandsTheEngine() {
        player.togglePip()

        XCTAssertEqual(spy.withoutRateChanges, [.setPip(true)])
        XCTAssertTrue(player.pipEnabled)
    }

    /// The system PiP button, or the PiP window being closed: the page has already done it.
    func testReportedPipUpdatesStateWithoutCommandingTheEngine() {
        player.reportPip(true)

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertTrue(player.pipEnabled)
    }

    // MARK: - Speed

    func testTemporarySpeedPushesARateAndReleasingPutsItBack() {
        player.defaultPlaybackSpeed = 1.5
        spy.commands.removeAll()

        player.temporaryPlaybackSpeed = 2.5
        XCTAssertEqual(spy.commands, [.setRate(2.5)])

        player.resetTemporaryPlaybackSpeed()
        XCTAssertEqual(spy.commands, [.setRate(2.5), .setRate(1.5)])
    }

    /// Nothing changed, so nothing should be pushed — the `didSet` guards on the old value.
    func testSettingTheSameTemporarySpeedPushesNothing() {
        player.temporaryPlaybackSpeed = 2
        spy.commands.removeAll()

        player.temporaryPlaybackSpeed = 2

        XCTAssertEqual(spy.commands, [])
    }

    // MARK: - Loading a video

    func testSettingAVideoCuesItOnTheEngine() {
        player.video = makeVideo(youtubeId: "first")

        XCTAssertTrue(spy.withoutRateChanges.contains(.cueVideo))
    }

    /// `handleNewVideoSet` bails on an unchanged id, so re-assigning the same video mustn't reload the page out from
    /// under whatever is playing.
    func testSettingTheSameVideoAgainDoesNotCue() {
        let video = makeVideo(youtubeId: "same")
        player.video = video
        spy.commands.removeAll()

        player.video = video

        XCTAssertEqual(spy.withoutRateChanges, [])
    }

    func testClearingTheVideoStopsTheEngine() {
        player.video = makeVideo()
        player.play()
        spy.commands.removeAll()

        player.video = nil

        XCTAssertEqual(spy.withoutRateChanges, [.stop, .cueVideo])
    }

    // MARK: - Track and variant selection

    func testPickingAnAudioLanguageCommandsTheEngine() {
        player.setAudioLanguage("de")

        XCTAssertEqual(spy.withoutRateChanges, [.setAudioLanguage("de")])
        XCTAssertEqual(player.selectedAudioLanguage, "de")
    }

    /// The engine reporting which track it actually landed on.
    func testReportedAudioLanguageDoesNotCommandTheEngine() {
        player.reportAudioLanguage("de")

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertEqual(player.selectedAudioLanguage, "de")
    }

    func testPickingAQualityCommandsTheEngine() {
        player.setVideoQuality(1080)

        XCTAssertEqual(spy.withoutRateChanges, [.setVideoQuality(1080)])
        XCTAssertEqual(player.selectedVideoQuality, 1080)
    }

    /// A chosen quality failing reverts to automatic and retries.
    func testRevertingToAutomaticQualityDoesNotCommandTheEngine() {
        player.setVideoQuality(1080)
        spy.commands.removeAll()

        player.reportVideoQuality(0)

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertEqual(player.selectedVideoQuality, 0)
    }

    // MARK: - Trim silence

    /// The toggles bind through the player, so the engine hears about the setting with no view in the middle.
    func testTogglingTrimSilenceWritesTheSettingAndTellsTheEngine() {
        let original = UserDefaults.standard.bool(forKey: Const.trimSilence)
        defer { UserDefaults.standard.set(original, forKey: Const.trimSilence) }

        player.setTrimSilence(true)

        XCTAssertEqual(spy.withoutRateChanges, [.applyTrimSilence])
        XCTAssertTrue(UserDefaults.standard.bool(forKey: Const.trimSilence))

        player.setTrimSilence(false)

        XCTAssertEqual(spy.withoutRateChanges, [.applyTrimSilence, .applyTrimSilence])
        XCTAssertFalse(UserDefaults.standard.bool(forKey: Const.trimSilence))
    }

    // MARK: - Getting the embedded page to start

    func testRetryingPlayOnlyStarts() {
        let retry = PlayerWebView.retryPlayScript(unstarted: true)

        XCTAssertTrue(retry.contains("playVideo"))
        XCTAssertFalse(retry.contains("ytp-size-button"), "a retry must not re-toggle theater mode")
        XCTAssertFalse(retry.contains("hideOverlay"))
    }

    func testRetryingPlayOnAStartedPageOnlyPlays() {
        let retry = PlayerWebView.retryPlayScript(unstarted: false)

        XCTAssertEqual(retry, "play();")
    }

    // MARK: - Reload

    /// A reload has to silence the outgoing page first, or its audio plays on unseen until the web view is torn down.
    func testHotReloadStopsTheEngineBeforeSwapping() {
        player.video = makeVideo()
        spy.commands.removeAll()

        player.hotReloadPlayer()

        XCTAssertEqual(spy.withoutRateChanges.first, .stop)
    }

    func testHotSwapKeepsPlayingWithAnEarlierSwapStillPending() {
        player.video = makeVideo()
        player.isPlaying = true
        player.videoSource = .hotSwap

        player.handleHotSwap()

        XCTAssertTrue(player.previousIsPlaying)
    }

    // MARK: - Custom chapter order

    /// Timeline A(0-60) B(60-120) C(120-180), dragged into A, C, B.
    private func makeReorderedVideo() -> Video {
        let video = makeVideo(duration: 180)
        let rows = [
            Chapter(title: "A", time: 0, duration: 60, endTime: 60, order: 0),
            Chapter(title: "B", time: 60, duration: 60, endTime: 120, order: 2),
            Chapter(title: "C", time: 120, duration: 60, endTime: 180, order: 1)
        ]
        rows.forEach { context.insert($0) }
        video.chapters = rows
        return video
    }

    private func setPlayhead(_ video: Video, chapter: String, time: Double) {
        player.video = video
        player.currentChapter = video.sortedChapterData.first { $0.title == chapter }
        player.currentTime = time
        spy.commands.removeAll()
    }

    func testAChapterRunningOutJumpsToItsSuccessorInTheOrder() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "A", time: 60)

        player.handleChapterChange()

        XCTAssertEqual(spy.withoutRateChanges, [.seek(120)])
    }

    /// The playhead only follows the order where it ran out of a chapter. Scrubbing lands anywhere,
    /// and used to be redirected because it satisfied the same "past the end of the last chapter" check.
    func testSeekingIntoTheNextChapterIsLeftAlone() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "A", time: 90)

        player.handleChapterChange()

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertEqual(player.currentChapter?.title, "B")
    }

    func testTheLastChapterOfTheOrderEndsTheVideo() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "B", time: 120)

        player.handleChapterChange()

        XCTAssertEqual(spy.withoutRateChanges, [.seek(180 - Const.seekToEndBuffer)])
    }

    /// The chapter after this one on the timeline is also the one the order wants: nothing to jump to.
    func testAnOrderThatMatchesTheTimelineJustPlaysOn() {
        let video = makeVideo(duration: 180)
        let rows = [
            Chapter(title: "A", time: 0, duration: 60, endTime: 60, order: 0),
            Chapter(title: "B", time: 60, duration: 60, endTime: 120, order: 1),
            Chapter(title: "C", time: 120, duration: 60, endTime: 180, order: 2)
        ]
        rows.forEach { context.insert($0) }
        video.chapters = rows
        setPlayhead(video, chapter: "A", time: 60)

        player.handleChapterChange()

        XCTAssertEqual(spy.withoutRateChanges, [])
        XCTAssertEqual(player.currentChapter?.title, "B")
    }

    // MARK: - Seeking backward through the order

    /// Back out of C lands in A, which played before it, not in B, which sits before it on the
    /// timeline and plays last.
    func testSeekingBackwardFollowsTheOrder() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "C", time: 125)

        _ = player.seek(backward: true, 10)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(55)])
    }

    /// A seek that stays inside the chapter it started in doesn't care about the order.
    func testSeekingBackwardWithinAChapterIsPlain() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "C", time: 150)

        _ = player.seek(backward: true, 10)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(140)])
    }

    /// The first chapter of the order is where playback began: a seek reaching past it stops there.
    func testSeekingBackwardPastTheFirstChapterOfTheOrderStops() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "C", time: 125)

        _ = player.seek(backward: true, 300)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(0)])
    }

    /// Forward is left alone: it has never skipped anything.
    func testSeekingForwardIsPlain() {
        let video = makeReorderedVideo()
        setPlayhead(video, chapter: "C", time: 150)

        _ = player.seek(backward: false, 10)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(160)])
    }

    /// Without an order of the user's own, a backward seek still skips the chapters that are off.
    func testSeekingBackwardStillSkipsInactiveChapters() {
        let video = makeVideo(duration: 180)
        let rows = [
            Chapter(title: "A", time: 0, duration: 60, endTime: 60),
            Chapter(title: "B", time: 60, duration: 60, endTime: 120, isActive: false),
            Chapter(title: "C", time: 120, duration: 60, endTime: 180)
        ]
        rows.forEach { context.insert($0) }
        video.chapters = rows
        setPlayhead(video, chapter: "C", time: 125)

        _ = player.seek(backward: true, 10)

        XCTAssertEqual(spy.withoutRateChanges, [.seek(55)])
    }
}
