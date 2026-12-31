//
//  YoutubeBlockTests.swift
//  UnwatchedUITests
//

import XCTest
import UnwatchedShared

final class YoutubeBlockTests: XCTestCase {
    func testAppliesOnlyOnItsNetworkUntilItExpires() {
        let since = Date.now
        let block = YoutubeBlock(since: since, network: "en0")

        XCTAssertTrue(block.applies(on: "en0", now: since))
        XCTAssertTrue(block.applies(on: "en0", now: block.expiresAt.addingTimeInterval(-1)))
        XCTAssertFalse(block.applies(on: "en0", now: block.expiresAt))
        XCTAssertFalse(block.applies(on: "pdp_ip0", now: since))
        XCTAssertTrue(block.applies(on: nil, now: since), "the network isn't known yet")
        XCTAssertFalse(block.applies(on: "en0", now: since.addingTimeInterval(-60)), "the clock was set back")
    }

    #if os(iOS)
    @MainActor
    func testBlockKeepsTheNativePlayerFromStandingIn() {
        let defaults = UserDefaults.standard
        let typeKeys = [Const.playerType, Const.previousPlayerType, Const.playerTypeBeforeAudio]
        let previousTypes = typeKeys.map { defaults.string(forKey: $0) }
        let previousInBackground = BackgroundMonitor.inBackground
        defer {
            for (key, type) in zip(typeKeys, previousTypes) { defaults.set(type, forKey: key) }
            defaults.set(false, forKey: Const.nativeFallbackActive)
            BackgroundMonitor.inBackground = previousInBackground
            YoutubeBlockStore.shared.clear()
        }
        defaults.set(PlayerTypeSetting.youtubeEmbedded.rawValue, forKey: Const.playerType)
        BackgroundMonitor.inBackground = false
        let player = PlayerManager()

        YoutubeBlockStore.shared.record()
        XCTAssertFalse(player.standInWithNativePlayer())
        XCTAssertEqual(PlayerTypeSetting.stored, .youtubeEmbedded)

        YoutubeBlockStore.shared.clear()
        XCTAssertTrue(player.standInWithNativePlayer())
        XCTAssertEqual(PlayerTypeSetting.stored, .native)

        defaults.set(PlayerTypeSetting.youtubeEmbedded.rawValue, forKey: Const.playerType)
        YoutubeBlockStore.shared.record()
        XCTAssertTrue(player.standInWithNativePlayer(evenIfBlocked: true))
    }
    #endif
}
