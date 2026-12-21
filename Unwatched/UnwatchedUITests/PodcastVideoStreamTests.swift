//
//  PodcastVideoStreamTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

@MainActor
final class PodcastVideoStreamTests: PlayerManagerTestCase {
    private let keys = [Const.podcastPlaysVideo, Const.playerType]
    private var previous: [String: Any] = [:]
    private let stream = PodcastVideoStream.shared

    override func setUpWithError() throws {
        try super.setUpWithError()
        for key in keys {
            previous[key] = UserDefaults.standard.object(forKey: key)
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    override func tearDownWithError() throws {
        for key in keys {
            UserDefaults.standard.set(previous[key], forKey: key)
        }
        try super.tearDownWithError()
    }

    private func makeEpisode(id: String = UUID().uuidString, hlsUrl: String? = "https://example.com/a.m3u8") -> Video {
        let video = makeVideo(youtubeId: id)
        video.mediaUrl = URL(string: "https://example.com/a.mp3")
        video.isAudioOnly = true
        video.hlsUrl = hlsUrl.flatMap { URL(string: $0) }
        return video
    }

    func testEpisodesPlayTheirAudioByDefault() {
        let episode = makeEpisode()

        XCTAssertFalse(stream.wantsVideo(episode))
        XCTAssertTrue(stream.isAudioOnly(episode))
    }

    func testPickingVideoLeavesThePlayerTypeAlone() {
        let episode = makeEpisode()
        UserDefaults.standard.set(PlayerTypeSetting.audio.rawValue, forKey: Const.playerType)

        stream.prefersVideo = true

        XCTAssertTrue(stream.wantsVideo(episode))
        XCTAssertFalse(stream.isAudioOnly(episode))
        XCTAssertEqual(UserDefaults.standard.string(forKey: Const.playerType), PlayerTypeSetting.audio.rawValue)
    }

    func testAValueWrittenToTheDefaultsApplies() {
        UserDefaults.standard.set(true, forKey: Const.podcastPlaysVideo)

        XCTAssertTrue(stream.prefersVideo)
    }

    func testAnEpisodeWithoutAVideoStaysOnItsAudio() {
        stream.prefersVideo = true

        XCTAssertFalse(stream.wantsVideo(makeEpisode(hlsUrl: nil)))
    }

    func testAFailedVideoOnlyAffectsItsEpisodeUntilVideoIsPickedAgain() {
        stream.prefersVideo = true
        let failed = makeEpisode()
        stream.setVideoFailed(youtubeId: failed.youtubeId)

        XCTAssertFalse(stream.wantsVideo(failed))
        XCTAssertTrue(stream.wantsVideo(makeEpisode()))

        stream.prefersVideo = true
        XCTAssertTrue(stream.wantsVideo(failed))
    }

    func testAHiddenEpisodeStartsWithItsAudio() throws {
        let viewModel = AVPlayerViewModel.shared
        let wasHidden = viewModel.isVideoHidden
        defer { viewModel.isVideoHidden = wasHidden }
        stream.prefersVideo = true
        let episode = makeEpisode()
        let audioUrl = try XCTUnwrap(episode.mediaUrl)

        viewModel.isVideoHidden = true
        XCTAssertFalse(viewModel.shouldPlayPodcastVideo(episode, audioUrl: audioUrl))

        viewModel.isVideoHidden = false
        XCTAssertTrue(viewModel.shouldPlayPodcastVideo(episode, audioUrl: audioUrl))
    }

    func testAPrefetchStartsWhereTheEpisodeWill() {
        let episode = makeEpisode()
        episode.elapsedSeconds = 120

        XCTAssertEqual(PlayerManager.startPosition(for: episode), 120)
    }
}
