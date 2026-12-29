//
//  ChapterOutOfOrderTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
@testable import UnwatchedShared

/// Descriptions whose timestamps aren't in order
@MainActor
final class ChapterOutOfOrderTests: PlayerManagerTestCase {
    private let mistyped = """
    50:04 Trench Zero
    51:05 Long Trip
    52:00 Idle Hero
    54:32 Audion
    53:40 Conductor
    54:47 Orbital Code
    56:21 Havenfall
    """

    private let unordered = """
    0:00 Intro
    10:00 Second
    20:00 Third
    5:00 Song A
    15:00 Song B
    """

    private func times(_ description: String, duration: Double? = 3552) -> [String] {
        ChapterService.extractChapters(from: description, videoDuration: duration).map {
            "\(ChapterService.secondsToTimestamp($0.startTime)) \($0.title ?? "-")"
        }
    }

    private func assertContinuous(_ description: String, line: UInt = #line) {
        let chapters = ChapterService.extractChapters(from: description, videoDuration: 3552)
        for (chapter, next) in zip(chapters, chapters.dropFirst()) {
            XCTAssertEqual(chapter.endTime, next.startTime, line: line)
            XCTAssertGreaterThan(chapter.duration ?? 0, 0, line: line)
        }
    }

    func testAMistypedTimestampIsCorrected() {
        XCTAssertEqual(times(mistyped), [
            "00:00 -", "50:04 Trench Zero", "51:05 Long Trip", "52:00 Idle Hero",
            "52:32 Audion", "53:40 Conductor", "54:47 Orbital Code", "56:21 Havenfall"
        ])
        assertContinuous(mistyped)
    }

    func testATimestampThatIsTooEarlyIsCorrected() {
        XCTAssertEqual(times("0:00 A\n10:00 B\n2:30 C\n30:00 D"), ["00:00 A", "10:00 B", "22:30 C", "30:00 D"])
    }

    func testAMistypedHourIsCorrected() {
        XCTAssertEqual(
            times("0:00:00 A\n1:05:00 B\n0:10:00 C\n0:20:00 D\n1:10:00 E", duration: nil),
            ["00:00 A", "05:00 B", "10:00 C", "20:00 D", "01:10:00 E"]
        )
    }

    func testTheBeginningIsNotCorrected() {
        XCTAssertEqual(
            times("5:00 Best moment\n0:00 Intro\n10:00 Topic\n20:00 End"),
            ["00:00 Intro", "05:00 Best moment", "10:00 Topic", "20:00 End"]
        )
    }

    func testUnorderedChaptersAreSorted() {
        XCTAssertEqual(times(unordered), ["00:00 Intro", "05:00 Song A", "10:00 Second", "15:00 Song B", "20:00 Third"])
        assertContinuous(unordered)
    }

    func testOrderedChaptersKeepTheirTimes() {
        XCTAssertEqual(times("0:00 A\n0:01 B\n59:00 C", duration: nil), ["00:00 A", "00:01 B", "59:00 C"])
    }

    func testSkippingGetsThroughEveryChapter() {
        for description in [mistyped, unordered] {
            let video = makeVideo(duration: 3552)
            ChapterService.insertChapters(
                ChapterService.extractChapters(from: description, videoDuration: 3552),
                for: video
            )
            let chapters = video.sortedChapterData
            player.video = video
            player.setChapter(chapters[0])

            var visited = [player.currentChapter?.title]
            while visited.count <= chapters.count, player.goToNextChapter() {
                visited.append(player.currentChapter?.title)
            }
            XCTAssertEqual(visited, chapters.map(\.title))
        }
    }
}
