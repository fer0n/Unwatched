//
//  StalledStartWatchTests.swift
//  UnwatchedUITests
//

import XCTest
import UnwatchedShared

final class StalledStartWatchTests: XCTestCase {
    private var watch = StalledStartWatch()

    private func pollUntilDecided(limit: Int = 50) -> (polls: Int, outcome: StalledStartWatch.Outcome) {
        watch.beginStart()
        for count in 1...limit {
            let outcome = watch.poll(isStalled: true, isOffline: false)
            guard outcome == .wait else { return (count, outcome) }
        }
        return (limit, .wait)
    }

    func testReloadsOnlyAfterTheWholeWait() {
        let result = pollUntilDecided()
        XCTAssertEqual(result.outcome, .reload)
        XCTAssertEqual(result.polls, StalledStartWatch.pollsBeforeReload)
    }

    func testMediaArrivingEndsTheWait() {
        watch.beginStart()
        for _ in 1..<StalledStartWatch.pollsBeforeReload {
            XCTAssertEqual(watch.poll(isStalled: true, isOffline: false), .wait)
        }
        XCTAssertEqual(watch.poll(isStalled: false, isOffline: false), .started)
    }

    func testOfflineTimeDoesNotCount() {
        watch.beginStart()
        for _ in 0..<100 {
            XCTAssertEqual(watch.poll(isStalled: true, isOffline: true), .wait)
        }
        for _ in 1..<StalledStartWatch.pollsBeforeReload {
            XCTAssertEqual(watch.poll(isStalled: true, isOffline: false), .wait)
        }
        XCTAssertEqual(watch.poll(isStalled: true, isOffline: false), .reload)
    }

    func testEveryStartGetsTheWholeWait() {
        watch.beginStart()
        for _ in 1..<StalledStartWatch.pollsBeforeReload {
            _ = watch.poll(isStalled: true, isOffline: false)
        }
        XCTAssertEqual(pollUntilDecided().polls, StalledStartWatch.pollsBeforeReload)
    }

    func testReloadsOncePerVideo() {
        XCTAssertEqual(pollUntilDecided().outcome, .reload)
        XCTAssertEqual(pollUntilDecided().outcome, .giveUp)
        watch = StalledStartWatch()
        XCTAssertEqual(pollUntilDecided().outcome, .reload)
    }
}
