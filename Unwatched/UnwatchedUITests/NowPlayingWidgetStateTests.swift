//
//  NowPlayingWidgetStateTests.swift
//  UnwatchedUITests
//

import SwiftUI
import XCTest
import UnwatchedShared

final class NowPlayingWidgetStateTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func state(isPlaying: Bool = true, speed: Double = 1) -> NowPlayingWidgetState {
        NowPlayingWidgetState(
            title: "Video",
            isPlaying: isPlaying,
            position: 100,
            positionDate: start,
            speed: speed,
            duration: 1000,
            chapters: [
                .init(title: "A", startTime: 0, isActive: true),
                .init(title: "B", startTime: 400, isActive: true)
            ]
        )
    }

    func testPositionCarriesForwardAtSpeedAndStopsAtTheEnd() {
        let state = state(speed: 2)
        XCTAssertEqual(state.position(at: start.addingTimeInterval(50)), 200)
        XCTAssertEqual(state.position(at: start.addingTimeInterval(5000)), 1000)
        XCTAssertTrue(state.isPlaying(at: start.addingTimeInterval(449)))
        XCTAssertFalse(state.isPlaying(at: start.addingTimeInterval(450)))
    }

    func testPausedStaysPutAndNeedsOneEntry() {
        let state = state(isPlaying: false)
        XCTAssertEqual(state.position(at: start.addingTimeInterval(50)), 100)
        XCTAssertEqual(state.refreshDates(from: start), [start])
    }

    func testRemainingIsTheChaptersThenTheVideos() {
        let state = state()
        XCTAssertEqual(state.remaining(at: 100), 300)
        XCTAssertEqual(state.remaining(at: 400), 600)
    }

    func testRefreshesAtChapterStartsAndTheEnd() {
        let state = state(speed: 2)
        let dates = state.refreshDates(from: start)
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertTrue(dates.contains(start.addingTimeInterval(150)), "chapter B starts after 300s at 2x")
        XCTAssertEqual(dates.last, start.addingTimeInterval(450))
        XCTAssertFalse(state.isPlaying(at: dates.last!))
    }

    func testEntriesLandOnTheirSideOfABoundaryAtPresentDayDates() {
        for offset in stride(from: 0, to: 50, by: 0.137) {
            var state = state(speed: 1.5)
            state.positionDate = Date(timeIntervalSinceReferenceDate: 820_000_000.123 + offset)
            state.position = 100 + offset
            let dates = state.refreshDates(from: state.positionDate)
            let chapterStart = dates.map(state.position(at:)).first { abs($0 - 400) < 0.001 }
            XCTAssertEqual(chapterStart.flatMap(state.chapterIndex(at:)), 1, "offset \(offset)")
            XCTAssertFalse(state.isPlaying(at: dates.last!), "offset \(offset)")
        }
    }

    func testLongVideosStayWithinTheEntryLimit() {
        var state = state()
        state.duration = 36_000
        XCTAssertLessThanOrEqual(state.refreshDates(from: start, limit: 120).count, 122)
    }

    func testColorCodeAcceptsWhatPeopleType() {
        let orange = PageColorChoice.custom(hex: "FF8800").customColor
        for code in ["FF8800", "#ff8800", " FF8800 ", "f80", "#F80"] {
            XCTAssertEqual(Color(colorCode: code), orange, code)
        }
        for code in ["", "#", "FF88", "FF88000", "80FF8800", "GG8800", "orange"] {
            XCTAssertNil(Color(colorCode: code), code)
        }
    }

    func testEquivalenceIgnoresCarriedPositionButNotSeeks() {
        let old = state()
        var new = old
        new.positionDate = start.addingTimeInterval(60)
        new.position = 160.5
        XCTAssertTrue(new.isEquivalent(to: old, at: new.positionDate))
        new.position = 190
        XCTAssertFalse(new.isEquivalent(to: old, at: new.positionDate))
        new.position = 160
        new.isPlaying = false
        XCTAssertFalse(new.isEquivalent(to: old, at: new.positionDate))
    }

    func testChannelColorSurvivesTheHandoverAndCountsAsAChange() throws {
        let plain = state()
        var colored = plain
        colored.channelColor = .init(source: "channel", light: Color(.sRGB, red: 1, green: 0, blue: 0), dark: nil)
        XCTAssertFalse(colored.isEquivalent(to: plain, at: start))

        let decoded = try JSONDecoder().decode(NowPlayingWidgetState.self, from: JSONEncoder().encode(colored))
        XCTAssertEqual(decoded, colored)
        XCTAssertEqual(decoded.channelColor?.lightHex, "FF0000")
        XCTAssertNotNil(decoded.channelColor?.color(in: .light))
        XCTAssertNil(decoded.channelColor?.color(in: .dark))
    }

    func testQueueSurvivesTheHandoverAndCountsAsAChange() throws {
        let plain = state()
        var queued = plain
        queued.queue = [.init(id: "a", title: "Next", remaining: 60, playOpensApp: true)]
        XCTAssertFalse(queued.isEquivalent(to: plain, at: start))

        let decoded = try JSONDecoder().decode(NowPlayingWidgetState.self, from: JSONEncoder().encode(queued))
        XCTAssertEqual(decoded, queued)
    }

    func testStateSavedBeforeTheQueueExistedStillDecodes() throws {
        let data = try JSONEncoder().encode(state())
        XCTAssertNil(data.range(of: Data("queue".utf8)))
        XCTAssertNil(try JSONDecoder().decode(NowPlayingWidgetState.self, from: data).queue)
    }
}
