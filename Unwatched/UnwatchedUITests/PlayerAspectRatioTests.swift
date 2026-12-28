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

    func testPortraitFillReachesLeftEdgeAtFullHeight() {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 880)
        let frame = CGRect(x: 0, y: 327.5, width: 400, height: 225)
        let current = FillTransform(zoom: 3.8, offset: CGSize(width: 1000, height: -20))
        let fill = FillTransform.portraitFill(from: current, anchorX: 200, frame: frame, screen: screen)
        XCTAssertEqual(fill.zoom * frame.height, screen.height, accuracy: 0.001)
        XCTAssertEqual(frame.midX + fill.offset.width - frame.width * fill.zoom / 2, screen.minX, accuracy: 0.001)
        XCTAssertEqual(fill.offset.height, 0, accuracy: 0.001)
    }

    func testPortraitFillKeepsThePointUnderTheFingers() {
        let screen = CGRect(x: 0, y: 0, width: 400, height: 880)
        let frame = CGRect(x: 0, y: 360, width: 400, height: 160)
        let current = FillTransform(zoom: 5.3, offset: CGSize(width: 175, height: 10))
        let fill = FillTransform.portraitFill(from: current, anchorX: 300, frame: frame, screen: screen)
        XCTAssertEqual(fill.zoom, 5.5, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(FillTransform.maxZoom(frame: frame, screen: screen), fill.zoom)
        XCTAssertEqual((100 - fill.offset.width) / fill.zoom, (100 - 175) / 5.3, accuracy: 0.001)
        XCTAssertEqual(FillTransform.portraitFill(from: fill, anchorX: 0, frame: frame, screen: screen), fill)
    }

    func testPortraitFillDoesNotCarryOverToLandscape() {
        let layout = FullscreenVideoLayout()
        layout.fillMode = .portraitFullscreen
        layout.isFilled = true
        layout.fillMode = .landscapeFullscreen
        XCTAssertFalse(layout.isFilled)
        layout.isFilled = true
        layout.fillMode = nil
        layout.fillMode = .landscapeFullscreen
        XCTAssertTrue(layout.isFilled)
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
