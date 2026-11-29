//
//  YearReviewFinishedTests.swift
//  UnwatchedUITests
//

import XCTest
import UnwatchedShared

final class YearReviewFinishedTests: XCTestCase {
    private let podcast = "https://example.com/feed"

    private func day(_ month: Int, _ day: Int, year: Int = 2027) -> Date {
        YearReviewVM.calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
    }

    private func entry(
        _ date: Date,
        channel: String = "UCchannel",
        watchTime: TimeInterval = 600,
        finished: Int = 0
    ) -> SendableWatchTimeEntry {
        SendableWatchTimeEntry(
            date: date, channelId: channel, channelName: channel, watchTime: watchTime, finishedCount: finished
        )
    }

    private func review(_ entries: [SendableWatchTimeEntry]) -> YearReview {
        YearReview.make(year: 2027, source: YearReviewSource(entries: entries), today: day(12, 31))
    }

    func testCountsWhenCountingCoversTheYear() {
        let review = review([
            entry(day(12, 20, year: 2026), finished: 1),
            entry(day(1, 5), finished: 3),
            entry(day(3, 1), channel: podcast, finished: 2),
            entry(day(8, 9), finished: 1)
        ])
        XCTAssertEqual(review.finished?.videos, 4)
        XCTAssertEqual(review.finished?.episodes, 2)
        XCTAssertTrue(review.cards.contains(.finished))
    }

    func testToleratesCountingThatBeganInTheFirstWeeks() {
        let review = review([entry(day(1, 2)), entry(day(1, 15), finished: 1)])
        XCTAssertEqual(review.finished?.total, 1)
    }

    func testHiddenWhenCountingBeganMidYear() {
        let review = review([entry(day(1, 2)), entry(day(6, 1), finished: 5)])
        XCTAssertNil(review.finished)
        XCTAssertFalse(review.cards.contains(.finished))
    }

    func testLateStarterCountsFromTheirFirstDay() {
        let review = review([entry(day(6, 1), finished: 2), entry(day(7, 1), finished: 1)])
        XCTAssertTrue(review.startedLate)
        XCTAssertEqual(review.finished?.total, 3)
    }

    func testFinishOnlyDaysArentWatchedDays() {
        let review = review([
            entry(day(1, 2), finished: 1),
            entry(day(3, 3), watchTime: 0, finished: 4),
            entry(day(5, 5))
        ])
        XCTAssertEqual(review.activeDays, 2)
        XCTAssertEqual(review.finished?.total, 5)
        XCTAssertFalse(review.watchedDays.contains(day(3, 3)))
    }

    func testFinishOnlyStartIsntALateStartsFirstDay() {
        let review = review([entry(day(1, 2), watchTime: 0, finished: 1), entry(day(6, 1))])
        XCTAssertTrue(review.startedLate)
        XCTAssertEqual(review.reviewedDays.lowerBound, day(6, 1))
    }

    func testHiddenWithoutCounts() {
        let review = review([entry(day(1, 2)), entry(day(5, 2))])
        XCTAssertNil(review.finished)
        XCTAssertFalse(review.cards.contains(.finished))
    }
}
