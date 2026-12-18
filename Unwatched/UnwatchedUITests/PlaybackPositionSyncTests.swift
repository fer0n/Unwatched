//
//  PlaybackPositionSyncTests.swift
//  UnwatchedUITests
//

import XCTest

final class PlaybackPositionSyncTests: XCTestCase {
    private typealias Record = PlaybackPositionSync.Record

    private func record(_ id: String, _ seconds: Double, _ minute: Double) -> Record {
        Record(youtubeId: id, seconds: seconds, playedAt: Date(timeIntervalSince1970: minute * 60))
    }

    func testKeepsOneRecordPerVideo() {
        let merged = PlaybackPositionSync.merge([record("a", 100, 1)], [record("b", 200, 2)])
        XCTAssertEqual(merged, [record("b", 200, 2), record("a", 100, 1)])
    }

    func testNewerRecordOfAVideoWins() {
        let merged = PlaybackPositionSync.merge([record("a", 300, 5)], [record("a", 100, 1), record("b", 50, 3)])
        XCTAssertEqual(merged, [record("a", 300, 5), record("b", 50, 3)])
    }

    func testCapsToTheNewest() {
        let records = (0..<10).map { record("v\($0)", 0, Double($0)) }
        let merged = PlaybackPositionSync.merge(records, [], limit: 3)
        XCTAssertEqual(merged.map(\.youtubeId), ["v9", "v8", "v7"])
    }

    /// Both devices must reach the same list whichever side merges, or they'd keep rewriting it
    func testMergeIsOrderIndependent() {
        let lhs = [record("a", 1, 1), record("b", 2, 2), record("c", 9, 4)]
        let rhs = [record("c", 3, 4), record("d", 4, 3), record("a", 5, 6)]
        XCTAssertEqual(PlaybackPositionSync.merge(lhs, rhs), PlaybackPositionSync.merge(rhs, lhs))
        let merged = PlaybackPositionSync.merge(lhs, rhs)
        XCTAssertEqual(PlaybackPositionSync.merge(merged, lhs), merged)
    }

    func testCappedMergeIsAssociative() {
        let lhs = [record("a", 1, 1), record("b", 2, 5)]
        let middle = [record("c", 3, 3), record("a", 4, 4)]
        let rhs = [record("d", 5, 2), record("e", 6, 6)]
        let leftFirst = PlaybackPositionSync.merge(PlaybackPositionSync.merge(lhs, middle, limit: 3), rhs, limit: 3)
        let rightFirst = PlaybackPositionSync.merge(lhs, PlaybackPositionSync.merge(middle, rhs, limit: 3), limit: 3)
        XCTAssertEqual(leftFirst, rightFirst)
        XCTAssertEqual(leftFirst.map(\.youtubeId), ["e", "b", "a"])
    }
}
