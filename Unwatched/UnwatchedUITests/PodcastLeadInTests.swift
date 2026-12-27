//
//  PodcastLeadInTests.swift
//  UnwatchedUITests
//

import AVFoundation
import XCTest
import UnwatchedShared

/// Plays real files: one stands in for the download, a copy of it for the video.
@MainActor
final class PodcastLeadInTests: PlayerManagerTestCase {
    private let viewModel = AVPlayerViewModel.shared
    private var shared: PlayerManager { viewModel.player }
    private var folder: URL!
    private var previous: Any?

    override func setUpWithError() throws {
        try super.setUpWithError()
        previous = UserDefaults.standard.object(forKey: Const.podcastPlaysVideo)
        PodcastVideoStream.shared.prefersVideo = true
        // counts as visible: the test runner has no window
        shared.pipEnabled = true
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        shared.isPlaying = false
        viewModel.cleanup()
        shared.pipEnabled = false
        UserDefaults.standard.set(previous, forKey: Const.podcastPlaysVideo)
        shared.temporaryPlaybackSpeed = nil
        shared.video = nil
        shared.isLoading = nil
        try FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    func testTheVideoTakesOverInStep() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.podcastEngine.isPlaying }
        XCTAssertTrue(viewModel.isUsingPodcastEngine)
        XCTAssertNil(shared.isLoading)

        await assertHandsOver(near: 20)
        XCTAssertEqual(viewModel.avPlayer.timeControlStatus, .playing)
        XCTAssertFalse(viewModel.avPlayer.isMuted)
        XCTAssertEqual(viewModel.avPlayer.volume, 1)
        XCTAssertFalse(shared.isAudioOnly)
    }

    func testPickingTheAudioMeanwhileKeepsItPlaying() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine && self.viewModel.avPlayer.currentItem != nil }
        XCTAssertTrue(shared.isPodcastSwitchPending)
        shared.setPrefersPodcastVideo(false)

        XCTAssertTrue(viewModel.podcastEngine.isPlaying)
        XCTAssertFalse(shared.isPodcastSwitchPending)
        XCTAssertTrue(shared.isAudioOnly)
        XCTAssertNil(viewModel.avPlayer.currentItem)
    }

    func testASeekMeanwhileIsKept() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine && self.viewModel.avPlayer.currentItem != nil }
        viewModel.seek(to: 60)

        await assertHandsOver(near: 60)
    }

    func testAPauseMeanwhileIsKept() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine && self.viewModel.avPlayer.currentItem != nil }
        shared.isPlaying = false
        viewModel.pause()

        await assertHandsOver(near: 20)
        XCTAssertEqual(viewModel.avPlayer.rate, 0)
    }

    func testASpeedChangeMeanwhileIsKept() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine && self.viewModel.avPlayer.currentItem != nil }
        shared.temporaryPlaybackSpeed = 1.5
        viewModel.handlePlaybackSpeedChange()

        await assertHandsOver(near: 20)
        XCTAssertEqual(viewModel.avPlayer.rate, 1.5)
    }

    func testAReloadMeanwhileStillHandsOver() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine && self.viewModel.avPlayer.currentItem != nil }
        viewModel.reloadHLSItem(height: 720)
        XCTAssertTrue(viewModel.podcastEngine.isPlaying)

        await assertHandsOver(near: 20)
    }

    func testABrokenVideoLeavesTheAudioPlaying() async throws {
        let broken = folder.appending(path: "broken.m4a")
        try Data("nothing".utf8).write(to: broken)
        let id = try start(at: 20, video: broken)

        await viewModel.loadTask?.value

        XCTAssertTrue(viewModel.isUsingPodcastEngine)
        XCTAssertTrue(viewModel.podcastEngine.isPlaying)
        XCTAssertNil(viewModel.podcastSwitch)
        XCTAssertNil(viewModel.avPlayer.currentItem)
        XCTAssertTrue(PodcastVideoStream.shared.isAudioOnly(try XCTUnwrap(shared.video)), id)
    }

    func testAVideoOfAnotherLengthIsRememberedForNextTime() async throws {
        let id = try start(at: 20, video: makeFile("longer.caf", seconds: 130))
        await assertHandsOver(near: 20)
        XCTAssertTrue(viewModel.leadInMismatches.contains(id))
    }

    func testTheAudioTakesOverInStep() async throws {
        try start(at: 20)
        await assertHandsOver(near: 20)
        shared.setPrefersPodcastVideo(false)
        XCTAssertTrue(shared.isPodcastSwitchPending)
        XCTAssertEqual(viewModel.avPlayer.timeControlStatus, .playing)

        await waitUntil { self.viewModel.isUsingPodcastEngine }
        let drift = viewModel.avPlayer.currentTime().seconds - viewModel.podcastEngine.currentTime
        XCTAssertLessThan(abs(drift), 0.1)
        await viewModel.loadTask?.value
        XCTAssertTrue(viewModel.podcastEngine.isPlaying)
        XCTAssertEqual(viewModel.podcastEngine.volume, 1)
        XCTAssertNil(viewModel.avPlayer.currentItem)
        XCTAssertFalse(shared.isPodcastSwitchPending)
        XCTAssertTrue(shared.isAudioOnly)
    }

    func testOnlyTheVideoIsCappedAtDoubleSpeed() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine && self.viewModel.avPlayer.currentItem != nil }
        shared.temporaryPlaybackSpeed = 3
        viewModel.handlePlaybackSpeedChange()
        await waitUntil { !self.viewModel.isUsingPodcastEngine }
        XCTAssertEqual(viewModel.avPlayer.rate, 2)

        await viewModel.loadTask?.value
        viewModel.handlePlaybackSpeedChange()
        XCTAssertEqual(viewModel.avPlayer.rate, 2)

        shared.setPrefersPodcastVideo(false)
        await viewModel.loadTask?.value
        XCTAssertTrue(viewModel.isUsingPodcastEngine)
        await waitUntil { self.viewModel.podcastEngine.reading.rate == 3 }
        XCTAssertNil(shared.speedCap)
    }

    func testPickingTheVideoTwiceDuringTheFadeLeavesOnePlayer() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.podcastSwitch == .toVideo }
        await waitUntil { !self.viewModel.isUsingPodcastEngine && self.viewModel.podcastSwitch == nil }
        shared.setPrefersPodcastVideo(true)

        XCTAssertEqual(viewModel.avPlayer.volume, 1)
        XCTAssertFalse(viewModel.podcastEngine.isPlaying)
        XCTAssertEqual(viewModel.avPlayer.timeControlStatus, .playing)
    }

    func testAFractionalSpeedStaysInStepBothWays() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine }
        shared.temporaryPlaybackSpeed = 1.1
        viewModel.handlePlaybackSpeedChange()
        await assertHandsOver(near: 20)
        shared.setPrefersPodcastVideo(false)
        await waitUntil { self.viewModel.isUsingPodcastEngine }
        let epoch = viewModel.podcastEngine.reading.epoch

        await viewModel.loadTask?.value
        XCTAssertEqual(viewModel.podcastEngine.reading.epoch, epoch)
        XCTAssertEqual(viewModel.podcastEngine.reading.rate, 1.1, accuracy: 0.001)
    }

    func testTrimmedAudioTakesOver() async throws {
        let trimmed = UserDefaults.standard.object(forKey: Const.trimSilence)
        defer { UserDefaults.standard.set(trimmed, forKey: Const.trimSilence) }
        try start(at: 20)
        await assertHandsOver(near: 20)
        UserDefaults.standard.set(true, forKey: Const.trimSilence)
        shared.setPrefersPodcastVideo(false)

        await viewModel.loadTask?.value
        XCTAssertTrue(viewModel.isUsingPodcastEngine)
        XCTAssertTrue(viewModel.engineTrimsSilence)
        XCTAssertNil(viewModel.avPlayer.currentItem)
    }

    func testTheCapGoesWithTheVideo() async throws {
        try start(at: 20)
        await waitUntil { self.viewModel.isUsingPodcastEngine }
        shared.temporaryPlaybackSpeed = 3
        viewModel.handlePlaybackSpeedChange()
        await waitUntil { self.shared.speedCap != nil }
        shared.setPrefersPodcastVideo(false)
        XCTAssertNil(shared.speedCap)
    }

    func testSwitchingAPausedVideoKeepsItsPlace() async throws {
        try start(at: 20)
        await assertHandsOver(near: 20)
        shared.isPlaying = false
        viewModel.pause()
        viewModel.seek(to: 60)
        shared.setPrefersPodcastVideo(false)

        await viewModel.loadTask?.value
        XCTAssertTrue(viewModel.isUsingPodcastEngine)
        XCTAssertFalse(viewModel.podcastEngine.isPlaying)
        XCTAssertEqual(viewModel.podcastEngine.currentTime, 60, accuracy: 0.1)
    }

    func testSeekingAPlayingVideoBringsTheVolumeBack() async throws {
        try start(at: 20)
        await assertHandsOver(near: 20)
        try await Task.sleep(for: .seconds(0.5))
        for target in [40.0, 50, 60] { viewModel.seek(to: target) }

        await waitUntil { self.viewModel.avPlayer.volume < 1 }
        await waitUntil { self.viewModel.avPlayer.volume == 1 }
        XCTAssertEqual(viewModel.avPlayer.volume, 1)
        XCTAssertEqual(viewModel.avPlayer.timeControlStatus, .playing)
        XCTAssertEqual(viewModel.avPlayer.currentTime().seconds, 61, accuracy: 1.5)
        XCTAssertNil(viewModel.seekAnchor.time)
    }

    func testASeekWhileTheAudioComesInIsKept() async throws {
        try start(at: 20)
        await assertHandsOver(near: 20)
        shared.setPrefersPodcastVideo(false)
        try await Task.sleep(for: .seconds(0.2))
        viewModel.seek(to: 60)

        await viewModel.loadTask?.value
        XCTAssertTrue(viewModel.podcastEngine.isPlaying)
        XCTAssertEqual(viewModel.podcastEngine.currentTime, 62, accuracy: 2.5)
    }

    func testGoingBackToTheVideoMeanwhileKeepsItPlaying() async throws {
        try start(at: 20)
        await assertHandsOver(near: 20)
        shared.setPrefersPodcastVideo(false)
        shared.setPrefersPodcastVideo(true)

        XCTAssertFalse(shared.isPodcastSwitchPending)
        XCTAssertEqual(viewModel.avPlayer.timeControlStatus, .playing)
        XCTAssertFalse(viewModel.isUsingPodcastEngine)
        XCTAssertFalse(shared.isAudioOnly)
        try await Task.sleep(for: .seconds(0.8))
        XCTAssertFalse(viewModel.podcastEngine.isPlaying)
    }

    // MARK: - Helpers

    @discardableResult
    private func start(at time: Double, video: URL? = nil) throws -> String {
        let audioUrl = try makeFile("audio.caf", seconds: 120)
        let hlsUrl = try video ?? makeFile("video.caf", seconds: 120)
        let episode = makeVideo(youtubeId: UUID().uuidString, duration: 120)
        episode.mediaUrl = audioUrl
        episode.isAudioOnly = true
        episode.hlsUrl = hlsUrl
        episode.elapsedSeconds = time

        shared.temporaryPlaybackSpeed = 1
        shared.videoSource = .userInteraction
        shared.video = episode
        shared.videoSource = .userInteraction
        viewModel.loadVideoIfNeeded()
        return episode.youtubeId
    }

    private func assertHandsOver(near time: Double, file: StaticString = #filePath, line: UInt = #line) async {
        await waitUntil(file: file, line: line) { self.viewModel.podcastSwitch == .toVideo }
        await waitUntil(file: file, line: line) { !self.viewModel.isUsingPodcastEngine }
        let drift = viewModel.avPlayer.currentTime().seconds - viewModel.podcastEngine.currentTime
        XCTAssertLessThan(abs(drift), 0.1, file: file, line: line)
        XCTAssertGreaterThanOrEqual(viewModel.avPlayer.currentTime().seconds, time - 0.1, file: file, line: line)
        XCTAssertLessThan(viewModel.avPlayer.currentTime().seconds, time + 25, file: file, line: line)
        await viewModel.loadTask?.value
        XCTAssertNil(viewModel.podcastSwitch, file: file, line: line)
    }

    private func waitUntil(file: StaticString = #filePath, line: UInt = #line, _ condition: () -> Bool) async {
        let isMet = await Poll.until(timeout: 20, step: 0.02) { condition() ? .done : .retry }
        XCTAssertTrue(isMet, "timed out", file: file, line: line)
    }

    private func makeFile(_ name: String, seconds: Int) throws -> URL {
        let url = folder.appending(path: name)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let second = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100))
        second.frameLength = 44_100
        for _ in 0..<seconds { try file.write(from: second) }
        return url
    }
}
