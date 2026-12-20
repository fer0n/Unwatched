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

    // MARK: start timing

    private func recordingWatch() -> (StalledStartWatch, () -> [(StartTiming, Bool)]) {
        final class Box { var ended: [(StartTiming, Bool)] = [] }
        let box = Box()
        var watch = StalledStartWatch()
        watch.recordTiming = { box.ended.append(($0, $1)) }
        return (watch, { box.ended })
    }

    func testTimingRunsFromTheFirstPlayToTheMedia() {
        let (fresh, ended) = recordingWatch()
        var watch = fresh
        watch.beginTiming()
        let betweenPlays = Date()
        watch.beginTiming()
        watch.endTiming(mediaArrived: true)
        watch.endTiming(mediaArrived: true)
        XCTAssertEqual(ended().count, 1)
        XCTAssertLessThanOrEqual(ended()[0].0.since, betweenPlays, "a second play mustn't restart the clock")
        XCTAssertTrue(ended()[0].1)
        XCTAssertFalse(ended()[0].0.reloaded)
    }

    func testTimingCarriesThroughTheStallReload() {
        let (fresh, ended) = recordingWatch()
        var watch = fresh
        watch.beginTiming()
        let since = Date()
        watch.beginStart()
        var outcome = StalledStartWatch.Outcome.wait
        while outcome == .wait {
            outcome = watch.poll(isStalled: true, isOffline: false)
        }
        XCTAssertEqual(outcome, .reload)
        // the reload pauses the player before cueing the page again
        watch.endTiming(mediaArrived: false)
        XCTAssertTrue(ended().isEmpty, "the reload's own pause must not end the start")
        watch.beginTiming()
        watch.endTiming(mediaArrived: true)
        XCTAssertEqual(ended().count, 1)
        XCTAssertTrue(ended()[0].0.reloaded)
        XCTAssertLessThanOrEqual(ended()[0].0.since, since)
    }

    func testPauseEndsTheStart() {
        let (fresh, ended) = recordingWatch()
        var watch = fresh
        watch.beginTiming()
        watch.endTiming(mediaArrived: false)
        watch.endTiming(mediaArrived: true)
        XCTAssertEqual(ended().count, 1)
        XCTAssertFalse(ended()[0].1)
    }
}
