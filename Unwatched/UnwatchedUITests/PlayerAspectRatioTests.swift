//
//  PlayerAspectRatioTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

@MainActor
final class PlayerAspectRatioTests: PlayerManagerTestCase {
    private let portrait: Double = 9 / 16

    func testWidePortraitZoomSupportsEveryVideoPlayerOnIPhone() {
        player.video = makeVideo()
        player.handleAspectRatio(16 / 9)
        for type in PlayerTypeSetting.allCases {
            XCTAssertEqual(player.canZoomWideVideoInPortrait(using: type),
                           Device.isIphone && type != .audio, type.rawValue)
        }
        player.embeddingDisabled = true
        for type in PlayerTypeSetting.allCases where type.usesWebPlayer {
            XCTAssertFalse(player.canZoomWideVideoInPortrait(using: type), type.rawValue)
        }
    }

    func testWidePortraitFullscreenIsExplicitAndIPhoneOnly() {
        player.video = makeVideo()
        player.handleAspectRatio(16 / 9)
        XCTAssertFalse(player.tallFullscreenActive)
        player.setTallFullscreen(true)
        XCTAssertEqual(player.tallFullscreenActive, Device.isIphone)
        XCTAssertFalse(player.isTallAspectRatio)
        player.setTallFullscreen(false)
        XCTAssertFalse(player.tallFullscreenActive)
    }

    func testMenuOpensAtMiniPlayerInWidePortraitFullscreen() throws {
        try XCTSkipUnless(Device.isIphone && Device.supportsFullscreenControls)
        let shared = PlayerManager.shared
        let sheetPos = SheetPositionReader.shared
        let previous = (shared.video, sheetPos.selectedDetent)
        defer {
            shared.setTallFullscreen(false)
            shared.video = previous.0
            sheetPos.selectedDetent = previous.1
        }
        shared.video = makeVideo()
        shared.handleAspectRatio(16 / 9)
        shared.setTallFullscreen(true)
        XCTAssertTrue(shared.tallFullscreenActive)
        sheetPos.setDetentVideoPlayer()
        XCTAssertTrue(sheetPos.isMiniPlayer)
    }

    func testPortraitCropReachesLeftEdgeAtFullHeight() {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 880)
        let frame = CGRect(x: 0, y: 327.5, width: 400, height: 225)
        let zoom = FillTransform.portraitZoom(3.9, frame: frame, screen: screen)
        XCTAssertEqual(zoom * frame.height, screen.height, accuracy: 0.001)
        let offset = CGSize(width: 1000, height: -150)
        let crop = FillTransform.portrait(zoom: zoom, offset: offset, frame: frame, screen: screen)
        XCTAssertEqual(frame.midX + crop.offset.width - frame.width * zoom / 2, screen.minX, accuracy: 0.001)
        XCTAssertEqual(crop.offset.height, 0, accuracy: 0.001)
        XCTAssertEqual(FillTransform.portrait(zoom: 1, offset: offset, frame: frame, screen: screen), .fit)
    }

    func testPortraitCropKeepsOffCenterSelectionAndCentersLetterbox() {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 880)
        let frame = CGRect(x: 0, y: 360, width: 400, height: 160)
        let offset = CGSize(width: 175, height: 90)
        let crop = FillTransform.portrait(zoom: 3, offset: offset, frame: frame, screen: screen)
        XCTAssertEqual(crop.offset, CGSize(width: 175, height: 0))
        XCTAssertEqual(FillTransform.portraitZoom(6, frame: frame, screen: screen), 5.5)
    }

    func testTallFullscreenDoesNotOptWideVideosIntoPortrait() {
        player.video = makeVideo()
        player.handleAspectRatio(portrait)
        player.setTallFullscreen(true)
        player.handleAspectRatio(16 / 9)
        XCTAssertFalse(player.tallFullscreenActive)
    }

    func testPortraitVideoWithoutAChannelIsTall() {
        let video = makeVideo(duration: 45)
        player.video = video

        player.handleAspectRatio(portrait)

        XCTAssertTrue(player.isTallAspectRatio)
        XCTAssertNil(video.isYtShort)
        player.setTallFullscreen(true)
        XCTAssertTrue(player.tallFullscreenActive)
    }

    func testPortraitVideoIsNotRememberedForTheChannel() {
        let subscription = makeSubscription()
        player.video = makeVideo(of: subscription)

        player.handleAspectRatio(portrait)

        XCTAssertTrue(player.isTallAspectRatio)
        XCTAssertNil(subscription.customAspectRatio)
    }

    func testWideVideoIsRememberedForTheChannel() {
        let subscription = makeSubscription()
        player.video = makeVideo(of: subscription)

        player.handleAspectRatio(4 / 3)

        XCTAssertEqual(subscription.customAspectRatio, 4 / 3)
        XCTAssertEqual(player.videoAspectRatio, 4 / 3)
    }

    func testWideVideoWithoutAChannelKeepsItsShape() {
        player.video = makeVideo()

        player.handleAspectRatio(4 / 3)

        XCTAssertEqual(player.videoAspectRatio, 4 / 3)
    }

    func testTheNextVideoStartsWithTheDefaultShape() {
        player.video = makeVideo(youtubeId: "portrait")
        player.handleAspectRatio(portrait)

        player.video = makeVideo(youtubeId: "next")

        XCTAssertEqual(player.videoAspectRatio, Const.defaultVideoAspectRatio)
    }

    func testVideoWithoutAChannelReturnsToWide() {
        player.video = makeVideo()
        player.handleAspectRatio(portrait)

        player.handleAspectRatio(16 / 9)

        XCTAssertFalse(player.isTallAspectRatio)
        XCTAssertEqual(player.videoAspectRatio, 16 / 9, accuracy: 0.01)
    }

    func testChannelAttachedLaterStillLearnsTheShape() {
        let video = makeVideo()
        player.video = video
        player.handleAspectRatio(4 / 3)

        let subscription = makeSubscription()
        video.youtubeChannelId = subscription.youtubeChannelId
        video.subscription = subscription
        player.handleAspectRatio(4 / 3)

        XCTAssertEqual(subscription.customAspectRatio, 4 / 3)
    }

    private func makeSubscription() -> Subscription {
        let subscription = Subscription(link: nil, title: "Channel", youtubeChannelId: "UC123")
        context.insert(subscription)
        return subscription
    }

    private func makeVideo(of subscription: Subscription) -> Video {
        let video = makeVideo()
        video.youtubeChannelId = subscription.youtubeChannelId
        video.subscription = subscription
        return video
    }
}
