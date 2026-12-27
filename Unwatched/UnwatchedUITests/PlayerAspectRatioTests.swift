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
