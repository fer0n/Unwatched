//
//  ChapterServiceTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// swiftlint:disable all
final class ChapterServiceTests: XCTestCase {

    func testChapterOverrides() {
        let data: [(
            regular: [SendableChapter],
            external: [SendableChapter],
            exptected: [SendableChapter]
        )] = [
            // empty
            (
                regular: [],
                external: [],
                exptected: []
            ),

            // no overlap
            (
                regular: [
                    .init(0,    to: 30,     category: nil),
                ],
                external: [
                    .init(50,   to: 80,    category: .sponsor)
                ],
                exptected: [
                    .init(0,    to: 50,     category: nil),
                    .init(50,   to: 80,    category: .sponsor)
                ]
            ),

            // continuous
            (
                regular: [
                    .init(0,    to: 30,     category: nil),
                ],
                external: [
                    .init(30,   to: 100,    category: .sponsor)
                ],
                exptected: [
                    .init(0,    to: 30,     category: nil),
                    .init(30,  to: 100,    category: .sponsor)
                ]
            ),

            // overlap
            (
                regular: [
                    .init(0,    to: 50,     category: nil),
                ],
                external: [
                    .init(30,   to: 100,    category: .sponsor)
                ],
                exptected: [
                    .init(0,    to: 30,     category: nil),
                    .init(30,   to: 100,    category: .sponsor)
                ]
            ),

            // overlap 2
            (
                regular: [
                    .init(0,    to: 50,     category: .sponsor),
                ],
                external: [
                    .init(30,   to: 100,    category: nil)
                ],
                exptected: [
                    .init(0,    to: 50,     category: .sponsor),
                    .init(50,   to: 100,    category: nil)
                ]
            ),

            // same start, different end
            (
                regular: [
                    .init(30,    to: 50,     category: nil),
                ],
                external: [
                    .init(30,   to: 100,    category: .sponsor)
                ],
                exptected: [
                    .init(30,  to: 100,    category: .sponsor)
                ]
            ),

            // same start, different end 2
            (
                regular: [
                    .init(30,    to: 50,     category: .sponsor),
                ],
                external: [
                    .init(30,   to: 100,    category: nil)
                ],
                exptected: [
                    .init(30,  to: 50,    category: .sponsor),
                    .init(50,  to: 100,    category: nil)
                ]
            ),

            // different start, same end
            (
                regular: [
                    .init(10,    to: 80,     category: nil),
                ],
                external: [
                    .init(30,   to: 80,    category: .sponsor)
                ],
                exptected: [
                    .init(10,  to: 30,    category: nil),
                    .init(30,  to: 80,    category: .sponsor)
                ]
            ),

            // different start, same end 2
            (
                regular: [
                    .init(30,   to: 80,    category: nil)
                ],
                external: [
                    .init(10,    to: 80,     category: .sponsor),
                ],
                exptected: [
                    .init(10,  to: 80,    category: .sponsor),
                ]
            ),

            // nested
            (
                regular: [
                    .init(10,    to: 80,     category: nil),
                ],
                external: [
                    .init(30,   to: 50,    category: .sponsor)
                ],
                exptected: [
                    .init(10,    to: 30,     category: nil),
                    .init(30,   to: 50,    category: .sponsor),
                    .init(50,    to: 80,     category: nil)
                ]
            ),

            // nested 2
            (
                regular: [
                    .init(30,   to: 50,    category: nil)
                ],
                external: [
                    .init(10,    to: 80,     category: .sponsor)
                ],
                exptected: [
                    .init(10,    to: 80,     category: .sponsor)
                ]
            )
        ]

        for (regular, external, expected) in data {
            let result = ChapterService.mergeSponsorSegments(
                regular,
                sponsorSegments: external,
                duration: nil
            )
            let isEqual = checkChapterEqual(result, expected)
            XCTAssertTrue(isEqual)
            if !isEqual {
                print("input", regular)
                print("expected", expected)
                print("result", result)
                print("\n")
            }
        }
    }

    func testCleanExternalChapters() {
        let data: [(input: [SendableChapter], exptected: [SendableChapter])] = [
            // empty
            (
                input: [],
                exptected: []
            ),

            // no overlap
            (
                input: [
                    .init(0,    to: 30,     category: .sponsor),
                    .init(50,   to: 80,    category: .sponsor)
                ],
                exptected: [
                    .init(0,    to: 30,     category: .sponsor),
                    .init(50,   to: 80,    category: .sponsor)
                ]
            ),

            // continuous
            (
                input: [
                    .init(0,    to: 30,     category: .sponsor),
                    .init(30,   to: 100,    category: .sponsor)
                ],
                exptected: [
                    .init(0,  to: 100,    category: .sponsor)
                ]
            ),

            // overlap
            (
                input: [
                    .init(0,    to: 50,     category: .sponsor),
                    .init(30,   to: 100,    category: .sponsor)
                ],
                exptected: [
                    .init(0,  to: 100,    category: .sponsor)
                ]
            ),

            // same start, different end
            (
                input: [
                    .init(30,    to: 50,     category: .sponsor),
                    .init(30,   to: 100,    category: .sponsor)
                ],
                exptected: [
                    .init(30,  to: 100,    category: .sponsor)
                ]
            ),

            // different start, same end
            (
                input: [
                    .init(10,    to: 80,     category: .sponsor),
                    .init(30,   to: 80,    category: .sponsor)
                ],
                exptected: [
                    .init(10,  to: 80,    category: .sponsor)
                ]
            ),

            // nested
            (
                input: [
                    .init(10,    to: 80,     category: .sponsor),
                    .init(30,   to: 50,    category: .sponsor)
                ],
                exptected: [
                    .init(10,  to: 80,    category: .sponsor)
                ]
            ),

            // different category
            (
                input: [
                    .init(10,    to: 80,     category: .sponsor),
                    .init(30,   to: 50,    category: .intro)
                ],
                exptected: [
                    .init(10,    to: 80,     category: .sponsor),
                ]
            ),


            // faulty external
            (
                input: [
                    .init(550.803, to: 587.897, category: .filler),
                    .init(550.824, to: 587.891, category: .outro),
                ],
                exptected: [
                    .init(550.803, to: 587.897, category: .filler),
                ]
            ),
        ]

        for (input, expected) in data {
            let result = ChapterService.cleanExternalChapters(input)
            let isEqual = checkChapterEqual(result, expected)
            XCTAssertTrue(isEqual)
            if !isEqual {
                print("input", input)
                print("expected", expected)
                print("result", result)
                print("\n")
            }
        }
    }

    /// SponsorBlock's community chapters sit back to back, and the first one here starts a second
    /// before the sponsor ends (youtu.be/_4iuMoJVChg). Merging them stretched the sponsor to the end.
    func testSponsorOverlappingCommunityChapters() {
        let segments: [SendableChapter] = [
            .init(58.8, to: 133.444, category: .sponsor),
            .init(132.41, to: 751.374, "Brown bricks", category: .chapter),
            .init(751.374, to: 1504.707, "The split community", category: .chapter),
            .init(3448.6, to: 4401.935, "Skycrab", category: .chapter),
            .init(4401.935, to: 4421.981, category: .selfpromo)
        ]
        let cleaned = ChapterService.cleanExternalChapters(segments)
        let expected: [SendableChapter] = [
            .init(58.8, to: 133.444, category: .sponsor),
            .init(133.444, to: 751.374, "Brown bricks", category: .chapter),
            .init(751.374, to: 1504.707, "The split community", category: .chapter),
            .init(3448.6, to: 4401.935, "Skycrab", category: .chapter),
            .init(4401.935, to: 4421.981, category: .selfpromo)
        ]
        XCTAssertTrue(checkChapterEqual(cleaned, expected), "\(cleaned)")
    }

    func testSponsorInsideCommunityChapterSplitsIt() {
        let segments: [SendableChapter] = [
            .init(0, to: 300, "Part one", category: .chapter),
            .init(100, to: 160, category: .sponsor)
        ]
        let cleaned = ChapterService.cleanExternalChapters(segments)
        let expected: [SendableChapter] = [
            .init(0, to: 100, "Part one", category: .chapter),
            .init(100, to: 160, category: .sponsor),
            .init(160, to: 300, "Part one", category: .chapter)
        ]
        XCTAssertTrue(checkChapterEqual(cleaned, expected), "\(cleaned)")
    }

    func testOneSponsorAcrossMultipleChapters() {
        let chapters: [SendableChapter] = [
            .init(0,    to: 250,     "Cool tech, no fluff!"),
            .init(250,  to: 313,     "A sacred bag you must NEVER touch"),
            .init(313,  to: 337,     "100W of POWAH!"),
            .init(337,  to: 360,     "End-game wireless travel charger"),
            .init(360,  to: 419,     "HUGE @SS BATTERY"),
            .init(419,  to: 444,     "250W bedside charging station"),
            .init(444,  to: 457,     "Laptop dock + charging station"),
            .init(457,  to: 550,     "Cheapo handheld game consoles!"),
            .init(550,  to: 608,     "The best controller, period")
        ]

        let sponsorSegments: [SendableChapter] = [
            .init(310.166, to: 457.5, category: .sponsor),
        ]

        // Skip everything
        let expected: [SendableChapter] = [
            .init(0,    to: 250,     "Cool tech, no fluff!"),
            .init(250,  to: 310.166,     "A sacred bag you must NEVER touch"),

            .init(310.166, to: 457.5, category: .sponsor),

            .init(457.5,  to: 550,     "Cheapo handheld game consoles!"),
            .init(550,     to: 608,     "The best controller, period")
        ]

        doChapterMergeTest(
            chapters: chapters,
            sponsorSegments: sponsorSegments,
            duration: nil,
            expected: expected
        )
    }

    func testOverride2() {
        let chapters: [SendableChapter] = [
            .init(0,    to: 81,     "Intro"),
            .init(81,   to: 612,    "Crazy Tundra truck"),
            .init(612,  to: 913,    "Li Auto van"),
            .init(913,  to: 987,    "Trivia"),
            .init(987,  to: 1038,   "AT&T (Sponsored)"),
            .init(1038, to: 2434,   "New Mac Mini"),
            .init(2434, to: 4000,   "Apps that we love/hate"),
            .init(4000, to: 4052,   "AT&T (Sponsored)"),
            .init(4052, to: 6384,   "Overrated or Underrated?"),
            .init(6384, to: 6687,   "Trivia answers"),
            .init(6687, to: nil,    "Outro")
        ]

        let sponsorSegments: [SendableChapter] = [
            .init(975, to: 1038.257, category: .sponsor),
            .init(3987.255, to: 4051.21, category: .sponsor),
            .init(3989.648, to: 3991.064, category: .sponsor)
        ]

        let expected: [SendableChapter] = [
            .init(0,    to: 81,     "Intro"),
            .init(81,   to: 612,    "Crazy Tundra truck"),
            .init(612,  to: 913,    "Li Auto van"),
            .init(913,  to: 975,    "Trivia"),

            .init(975, to: 1038.257, category: .sponsor),

            .init(1038.257, to: 2434,   "New Mac Mini"),
            .init(2434, to: 3987.255,   "Apps that we love/hate"),

            .init(3987.255, to: 4051.21, category: .sponsor),

            .init(4051.21, to: 6384,   "Overrated or Underrated?"),
            .init(6384, to: 6687,   "Trivia answers"),
            .init(6687, to: nil,    "Outro")
        ]

        doChapterMergeTest(
            chapters: chapters,
            sponsorSegments: sponsorSegments,
            duration: nil,
            expected: expected
        )
    }

    func testNestedChapter() {
        let chapters: [SendableChapter] = [
            .init(0,   to: 30,   "ch1"),
            .init(30,  to: 100,  "ch2"),
            .init(100, to: 150,  "ch3"),
            .init(150,           "ch4")
        ]

        let sponsorSegments: [SendableChapter] = [
            .init(startTime: 20, endTime: 110, category: .sponsor),
        ]

        let expected: [SendableChapter] = [
            .init(0, to: 20, "ch1"),

            .init(20, to: 110, category: .sponsor),

            .init(110, to: 150,  "ch3"),
            .init(150,  "ch4")
        ]

        doChapterMergeTest(
            chapters: chapters,
            sponsorSegments: sponsorSegments,
            duration: nil,
            expected: expected
        )
    }

    func testOverlappingChapter() {
        let chapters: [SendableChapter] = [
            .init(0,    "Intro"),
            .init(165,  "New rumored Apple accessories"),
            .init(361,  "Snapdragon X Elite"),
            .init(791,  "Apple's hearing test"),
            .init(1474, "Samsung Tri-fold rumors"),
            .init(1679, "Trivia question"),
            .init(1750, "AT&T (Sponsored)"),
            .init(1810, "Orion Vs Spectacles discussion"),
            .init(4330, "BOOX Palma 2 announced"),
            .init(4494, "Trivia question"),
            .init(4586, "AT&T (Sponsored)"),
            .init(4655, "Marques interviews Boz from Meta"),
            .init(5537, "Trivia answers")
        ]

        let sponsorSegments: [SendableChapter] = [
            .init(startTime: 1753.645, endTime: 1810.567, category: .sponsor),
            .init(startTime: 4586.197, endTime: 4655.412, category: .sponsor)
        ]

        let expected: [SendableChapter] = [
            .init(0,        to: 165,        "Intro"),
            .init(165,      to: 361,        "New rumored Apple accessories"),
            .init(361,      to: 791,        "Snapdragon X Elite"),
            .init(791,      to: 1474,       "Apple's hearing test"),
            .init(1474,     to: 1679,       "Samsung Tri-fold rumors"),
            .init(1679,     to: 1750,       "Trivia question"),
            .init(1750,     to: 1753.645,   "AT&T (Sponsored)"),

            .init(1753.645, to: 1810.567, category: .sponsor),

            .init(1810.567, to: 4330,       "Orion Vs Spectacles discussion"),
            .init(4330,     to: 4494,       "BOOX Palma 2 announced"),
            .init(4494,     to: 4586.197,   "Trivia question"),

            .init(4586.197, to: 4655.412, category: .sponsor),

            .init(4655.412, to: 5537,       "Marques interviews Boz from Meta"),
            .init(5537,                     "Trivia answers")
        ]

        doChapterMergeTest(
            chapters: chapters,
            sponsorSegments: sponsorSegments,
            duration: nil,
            expected: expected
        )
    }

    func testCleanupMergedChapters() {
        let chapters = [
            SendableChapter(
                title: "1",
                startTime: 0,
                endTime: 10,
                isActive: false
            ),
            SendableChapter(
                title: "sponsor end 1",
                startTime: 5,
                endTime: 10,
                isActive: false,
                category: .sponsor
            ),
            SendableChapter(
                title: "2",
                startTime: 10,
                endTime: 20,
                isActive: false
            ),
            SendableChapter(
                title: "3",
                startTime: 20,
                endTime: 30,
                isActive: false
            ),
            SendableChapter(
                title: "sponsor start 3",
                startTime: 20,
                endTime: 23,
                isActive: false
            ),
            SendableChapter(
                title: "4",
                startTime: 30,
                endTime: 40,
                isActive: false
            ),
            SendableChapter(
                title: "5",
                startTime: 40,
                endTime: 60,
                isActive: false
            ),
            SendableChapter(
                title: "sponsor mid 5",
                startTime: 45,
                endTime: 55,
                isActive: false
            ),
            SendableChapter(
                title: "6",
                startTime: 60,
                endTime: 626,
                isActive: false
            ),
            SendableChapter(
                title: "7",
                startTime: 600.348,
                endTime: 628.252,
                isActive: false,
                category: .sponsor
            ),
            SendableChapter(
                title: "8",
                startTime: 626.0,
                endTime: 638,
                isActive: false
            )

            // 536.0-626.0: The use Cases,
            // 600.348-628.252: .sponsor,
            // 626.0-638: Outro
        ]
        let newChapters = ChapterService.cleanupMergedChapters(chapters)
        print("newChapters: \(newChapters)")

        // correct order
        XCTAssertEqual(newChapters[0].title, "1")
        XCTAssertEqual(newChapters[1].title, "sponsor end 1")
        XCTAssertEqual(newChapters[2].title, "2")
        XCTAssertEqual(newChapters[3].title, "sponsor start 3")
        XCTAssertEqual(newChapters[4].title, "3")
        XCTAssertEqual(newChapters[5].title, "4")
        XCTAssertEqual(newChapters[6].title, "5")
        XCTAssertEqual(newChapters[7].title, "sponsor mid 5")
        XCTAssertEqual(newChapters[8].title, "5")
        XCTAssertEqual(newChapters[9].title, "6")
        XCTAssertEqual(newChapters[10].title, "7")
        XCTAssertEqual(newChapters[11].title, "8")
        XCTAssertEqual(newChapters.count, 12)

        // start/end time of neighbors has to be within 2s tolerance
        let tolerance = Const.chapterTimeTolerance
        for index in 0..<newChapters.count - 1 {
            let currentChapter = newChapters[index]
            let nextChapter = newChapters[index + 1]

            // Ensure both chapters have endTime and startTime
            guard let currentEndTime = currentChapter.endTime else {
                XCTFail("Chapters \(currentChapter.description) or \(nextChapter.description) do not have valid end/start times.")
                continue
            }
            let nextStartTime = nextChapter.startTime

            // Check if the end time of the current chapter and the start time of the next chapter are within tolerance
            let timeDifference = abs(nextStartTime - currentEndTime)
            XCTAssertLessThanOrEqual(
                timeDifference,
                tolerance,
                "Time difference between \(currentChapter.description) and \(nextChapter.description)"
                    + " exceeds \(tolerance) seconds: \(timeDifference)"
            )
        }

        // make sure isActive stays correct
        XCTAssertEqual(newChapters[0].isActive, false)
        XCTAssertEqual(newChapters[1].isActive, false)
        XCTAssertEqual(newChapters[2].isActive, false)
        XCTAssertEqual(newChapters[3].isActive, false)
        XCTAssertEqual(newChapters[4].isActive, false)
        XCTAssertEqual(newChapters[5].isActive, false)
        XCTAssertEqual(newChapters[6].isActive, false)
        XCTAssertEqual(newChapters[7].isActive, false)
        XCTAssertEqual(newChapters[8].isActive, false)
    }

    func testSponsorBlock() async throws {
        try requireNetworkTests()
        let modelContext = DataProvider.newContext()

        let video = ChapterServiceTestData.getSponsoredVideo()
        modelContext.insert(video)
        try? modelContext.save()

        guard let videoDescription = video.videoDescription else {
            XCTFail("video description is nil")
            return
        }
        let realChapters = ChapterService.extractChapters(from: videoDescription, videoDuration: nil)

        do {
            let chapters = try await ChapterService.mergeOrGenerateChapters(
                youtubeId: video.youtubeId,
                videoChapters: realChapters,
                categories: [.sponsor, .selfpromo]
            )
            print("chapters with duration: \(chapters)")
            XCTAssertGreaterThan(chapters.count, 0)
        } catch {
            XCTFail("error: \(error)")
        }
    }

    func testSponsorOverlap() {
        let chapters: [SendableChapter] = [
            .init(0,    "Intro"),
            .init(64,   "Premise"),
            .init(132,  "Nene"),
            .init(461,  "Alyssa"),
            .init(639,  "Michael"),
            .init(796,  "Skosche"),
            .init(923,  "The Leader"),
            .init(1458, "Conclusion"),
            .init(1539, "Outro")
        ]

        let sponsorSegments: [SendableChapter] = [
            .init(startTime: 36.293, endTime: 54.267, category: .sponsor),
            .init(startTime: 1539.968, endTime: 1618.18, category: .sponsor)
        ]

        let expected: [SendableChapter] = [
            .init(0,        to: 36.293,    "Intro"),
            .init(36.293,   to: 54.267,    category: .sponsor),
            .init(54.267,   to: 64,        "Intro"),
            .init(64,       to: 132,       "Premise"),
            .init(132,      to: 461,       "Nene"),
            .init(461,      to: 639,       "Alyssa"),
            .init(639,      to: 796,       "Michael"),
            .init(796,      to: 923,       "Skosche"),
            .init(923,      to: 1458,      "The Leader"),
            .init(1458,     to: 1539,  "Conclusion"),
            .init(1539,                 "Outro"),
            .init(1539.968, to: 1618.18,  category: .sponsor)
        ]

        doChapterMergeTest(
            chapters: chapters,
            sponsorSegments: sponsorSegments,
            duration: nil,
            expected: expected
        )
    }

    func testOverrideRegularChapter() async {

        let chapters: [SendableChapter] = [
            .init(0,    "Intro"),
            .init(20,   "Sponsored Ad"),
            .init(50,   "Quest Plus Games"),
            .init(147,  "Heroes Battle: Dark Sword"),
            .init(168,  "Dumb Ways Feel for All"),
            .init(186,  "Living room")
        ]

        let sponsorSegments: [SendableChapter] = [
            .init(startTime: 20.07, endTime: 49.616, category: .sponsor)
        ]

        let expected: [SendableChapter] = [
            .init(0,        to: 20.07,  "Intro"),
            .init(20.07,    to: 49.616, category: .sponsor),
            .init(49.616,   to: 147,    "Quest Plus Games"),
            .init(147,      to: 168,    "Heroes Battle: Dark Sword"),
            .init(168,      to: 186,    "Dumb Ways Feel for All"),
            .init(186,                  "Living room")
        ]

        doChapterMergeTest(
            chapters: chapters,
            sponsorSegments: sponsorSegments,
            duration: nil,
            expected: expected
        )
    }

    func testNoRegularChapters() {
        let chapters = [
            SendableChapter(
                title: nil,
                startTime: 10,
                endTime: 20,
                isActive: false,
                category: .sponsor
            ),
            SendableChapter(
                title: nil,
                startTime: 40,
                endTime: 50,
                isActive: false,
                category: .sponsor
            )
        ]

        let newChapters = ChapterService.generateChapters(from: chapters, videoDuration: 60)
        print("newChapters: \(newChapters)")

        XCTAssertEqual(newChapters[0].startTime, 0)
        XCTAssertEqual(newChapters[0].endTime, 10)
        XCTAssertEqual(newChapters[0].category, .generated)

        XCTAssertEqual(newChapters[1].startTime, 10)
        XCTAssertEqual(newChapters[1].endTime, 20)
        XCTAssertEqual(newChapters[1].category, .sponsor)

        XCTAssertEqual(newChapters[2].startTime, 20)
        XCTAssertEqual(newChapters[2].endTime, 40)
        XCTAssertEqual(newChapters[2].category, .generated)

        XCTAssertEqual(newChapters[3].startTime, 40)
        XCTAssertEqual(newChapters[3].endTime, 50)
        XCTAssertEqual(newChapters[3].category, .sponsor)

        XCTAssertEqual(newChapters[4].startTime, 50)
        XCTAssertEqual(newChapters[4].endTime, 60)
        XCTAssertEqual(newChapters[4].category, .generated)
    }

    func testUpdateDuration() async {
        let modelContext = DataProvider.newContext()

        let ch1 = Chapter(title: "0", time: 0, endTime: 10, category: nil)
        let ch2 = Chapter(title: "1", time: 10, endTime: nil, category: nil)
        let ch3 = Chapter(title: "2", time: 20, endTime: 30, category: nil)
        let ch4 = Chapter(title: "3", time: 30, endTime: nil, category: nil)
        let ch5 = Chapter(title: "4", time: 40, endTime: 50, category: nil)

        var chapters = [ch1, ch2, ch3, ch4, ch5]
        modelContext.insert(ch1)
        modelContext.insert(ch2)
        modelContext.insert(ch3)
        modelContext.insert(ch4)
        modelContext.insert(ch5)

        _ = ChapterService.fillOutEmptyEndTimes(chapters: &chapters, duration: 70, context: modelContext)

        XCTAssertEqual(chapters[1].endTime, 20)
        XCTAssertEqual(chapters[3].endTime, 40)
        XCTAssertEqual(chapters[5].endTime, 70)
    }

    func testUpdateDurationOneChapter() async {
        let context = DataProvider.newContext()
        var chapters = [Chapter(title: "0", time: 0, endTime: 10, category: nil)]
        _ = ChapterService.fillOutEmptyEndTimes(chapters: &chapters, duration: 40, context: context)

        XCTAssertEqual(chapters[0].endTime, 10)
        XCTAssertEqual(chapters[1].endTime, 40)
    }

    func testMergeThenDuration() async {
        // params
        let chapters = [
            Chapter(title: "0", time: 0, endTime: 10, category: nil),
            Chapter(title: "1", time: 10, endTime: nil, category: nil),
            Chapter(title: "2", time: 20, endTime: 30, category: nil),
            Chapter(title: "3", time: 30, endTime: nil, category: nil),
            Chapter(title: "4", time: 40, endTime: nil, category: nil)
        ]
        let externalChapters = [
            SendableChapter(title: "ad", startTime: 50, endTime: 60, category: .sponsor)
        ]
        let duration: Double = 70


        // -- Setup original chapters
        let modelContext = DataProvider.newContext()

        chapters.forEach(modelContext.insert)

        let video = Video(title: "My Video", url: nil, youtubeId: "1234")
        modelContext.insert(video)

        video.chapters = chapters

        print("chapters before: \(chapters)")
        try? modelContext.save()


        // -- Add sponsor chapter
        let sendableChapters = chapters.map { $0.toExport }


        // add merged chapters
        var newChapters = ChapterService.updateDurationAndEndTime(in: sendableChapters, videoDuration: nil)
        newChapters.append(contentsOf: externalChapters)
        newChapters.sort(by: { $0.startTime < $1.startTime})

        // update end time/duration correctly
        newChapters = ChapterService.cleanupMergedChapters(newChapters)
        print("chapters time update & merged: \(newChapters)")


        // -- Update duration after merged chapters are complete
        let result = ChapterService.updateDuration(in: newChapters)
        print("chapters duration: \(result)")

        let modelChapters = result.map(\.getChapter)
        for chapter in modelChapters {
            modelContext.insert(chapter)
        }

        guard let loadedVideo = try? modelContext.fetch(FetchDescriptor<Video>()).first else {
            XCTFail("no video")
            return
        }

        loadedVideo.mergedChapters = modelChapters
        print("modelChapters: \(modelChapters)")

        // add duration afterwards
        VideoService.updateDuration(loadedVideo, duration: duration)
        ChapterService.updateDuration(loadedVideo, duration: duration)
        try? modelContext.save()


        guard let finalVideo = try? modelContext.fetch(FetchDescriptor<Video>()).first else {
            XCTFail("no video")
            return
        }

        print("finalVideo mergedChapters: \(finalVideo.mergedChapters?.sorted(by: { $0.startTime < $1.startTime }))")
        print("finalVideo chapters: \(finalVideo.chapters?.sorted(by: { $0.startTime < $1.startTime }))")
        print("finalVideo sortedChapters: \(finalVideo.sortedChapters)")

        let final = Video.getSortedChapters(finalVideo.mergedChapters, finalVideo.mergedChapters)

        print("chapters sorted: \(final)")

        // TODO:
        // - problem: final chapter duration doesn't get updated, because .sponsor is placed after and has an end date
        // -> update both "chapters" and last regular "mergedChapter" duration with final stop time
        // -> re-run chapter cleanup for merged chapters afterwards to adjust chapters & end time accordingly
        //
        // - problem: unticking a merged chapter never updates the regular chapter
        // -> add uuid for regular chapters, link them in merged chapter (or maybe via persistentId)
        // -> update regular chapter when merged chapter is unticked/ticked?
        //
        // maybe: re-extract chapters from description when switching back to non-merged chapters? (reindex every single chapter? probably not)
        // ask marco?


        XCTAssertEqual(final[1].endTime, 20)
        XCTAssertEqual(final[3].endTime, 40)

        XCTAssertEqual(final[4].endTime, 50)
        XCTAssertEqual(final[4].title, "4")

        XCTAssertEqual(final[5].startTime, 50)
        XCTAssertEqual(final[5].endTime, 60)
        XCTAssertEqual(final[5].title, "ad")

        // XCTAssertEqual(final[6].title, "4") generated chapter
        XCTAssertEqual(final[6].startTime, 60)
        XCTAssertEqual(final[6].endTime, 70)
    }

    func testChapterRecognition() {
        let testValues = [
            // no chapters
            (
                """
                Fleischmann, M., and S. Pons. 1989. Electrochemically induced nuclear fusion of deuterium. Journal of Electroanalytical Chemistry 261:301–308.
                Fleischmann, M., and S. Pons et. al. 1990. Calorimetry of the palladium-deuterium-heavy water system. Journal of Electroanalytical Chemistry 287:293–348.
                Jones, S.E, E.P Palmer, J.B Czirr, D.L Decker, G.L Jensen, J.M Thorne, S.F Taylor, and J Rafelski. 1989. Observation of cold nuclear fusion in condensed matter. Nature 388:737–740.
                """,
                []
            ),

            // title then time
            (
                """
                CHAPTERS

                Chapter 1: 10:13
                Chapter 2: 20:45
                Chapter 3: 30:22
                """,
                [
                    SendableChapter(title: nil, startTime: 0, endTime: 10 * 60 + 13, category: .generated),
                    SendableChapter(title: "Chapter 1", startTime: 10 * 60 + 13, endTime: 20 * 60 + 45),
                    SendableChapter(title: "Chapter 2", startTime: 20 * 60 + 45, endTime: 30 * 60 + 22),
                    SendableChapter(title: "Chapter 3", startTime: 30 * 60 + 22, endTime: nil)
                ]
            ),
            (
                """
                Links From Todays Video:
                https://blog.google/technology/google...

                • Gemini 2.0 Intro: 0:00:00
                • Gemini in Action (Astra): 0:02:43
                • Chrome AI Agent (Marianna): 0:07:15
                • Marianna: Web Shopping: 0:09:31
                • Gemini Live Stream: 0:13:33
                • Gemini Image Output: 0:16:08
                • Gemini Spatial: 0:19:44
                • Gemini Audio: 0:22:48
                • Gemini Tool Use: 0:26:24
                • AI Plays Squad Busters: 0:29:36
                """,
                [
                    SendableChapter(title: "Gemini 2.0 Intro", startTime: 0, endTime: 2 * 60 + 43),
                    SendableChapter(title: "Gemini in Action (Astra)", startTime: 2 * 60 + 43, endTime: 7 * 60 + 15),
                    SendableChapter(title: "Chrome AI Agent (Marianna)", startTime: 7 * 60 + 15, endTime: 9 * 60 + 31),
                    SendableChapter(title: "Marianna: Web Shopping", startTime: 9 * 60 + 31, endTime: 13 * 60 + 33),
                    SendableChapter(title: "Gemini Live Stream", startTime: 13 * 60 + 33, endTime: 16 * 60 + 8),
                    SendableChapter(title: "Gemini Image Output", startTime: 16 * 60 + 8, endTime: 19 * 60 + 44),
                    SendableChapter(title: "Gemini Spatial", startTime: 19 * 60 + 44, endTime: 22 * 60 + 48),
                    SendableChapter(title: "Gemini Audio", startTime: 22 * 60 + 48, endTime: 26 * 60 + 24),
                    SendableChapter(title: "Gemini Tool Use", startTime: 26 * 60 + 24, endTime: 29 * 60 + 36),
                    SendableChapter(title: "AI Plays Squad Busters", startTime: 29 * 60 + 36, endTime: nil)
                ]
            ),
            (
                """
                Timestamps:
                Intro: 0:00
                Iron Rebellion Sponsor: 0:35
                Quest 3S Giveaway: 1:46
                Behemoth Fix: 2:11
                AndroidXR: 3:32
                New Quest Features: 5:02
                Metallica Beatsaber: 8:00
                Smash Drums 2000's: 8:27
                SING Mental Health: 8:42
                Panic Room MR: 9:15
                X8 Contra: 9:45
                Outro: 10:15
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 35),
                    SendableChapter(title: "Iron Rebellion Sponsor", startTime: 35, endTime: 1 * 60 + 46),
                    SendableChapter(title: "Quest 3S Giveaway", startTime: 1 * 60 + 46, endTime: 2 * 60 + 11),
                    SendableChapter(title: "Behemoth Fix", startTime: 2 * 60 + 11, endTime: 3 * 60 + 32),
                    SendableChapter(title: "AndroidXR", startTime: 3 * 60 + 32, endTime: 5 * 60 + 02),
                    SendableChapter(title: "New Quest Features", startTime: 5 * 60 + 02, endTime: 8 * 60 + 00),
                    SendableChapter(title: "Metallica Beatsaber", startTime: 8 * 60 + 00, endTime: 8 * 60 + 27),
                    SendableChapter(title: "Smash Drums 2000's", startTime: 8 * 60 + 27, endTime: 8 * 60 + 42),
                    SendableChapter(title: "SING Mental Health", startTime: 8 * 60 + 42, endTime: 9 * 60 + 15),
                    SendableChapter(title: "Panic Room MR", startTime: 9 * 60 + 15, endTime: 9 * 60 + 45),
                    SendableChapter(title: "X8 Contra", startTime: 9 * 60 + 45, endTime: 10 * 60 + 15),
                    SendableChapter(title: "Outro", startTime: 10 * 60 + 15),
                ]
            ),
            (
                """
                Show notes: https://atp.fm/atp-tier-list-emoji

                Welcome (00:00:00)
                Backhand index finger pointing up (00:02:17)
                Final ranking [02:18:25]
                """,
                [
                    SendableChapter(title: "Welcome", startTime: 0, endTime: 2 * 60 + 17),
                    SendableChapter(title: "Backhand index finger pointing up", startTime: 2 * 60 + 17, endTime: 2 * 3600 + 18 * 60 + 25),
                    SendableChapter(title: "Final ranking", startTime: 2 * 3600 + 18 * 60 + 25)
                ]
            ),

            // time then title
            (
                """
                No Leading Zeroes

                0:00 Intro,
                1:30 Overview,
                03:45 Topic 1,
                05:10 Topic 2,
                07:25 Conclusion
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 30),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30, endTime: 3 * 60 + 45),
                    SendableChapter(title: "Topic 1", startTime: 3 * 60 + 45, endTime: 5 * 60 + 10),
                    SendableChapter(title: "Topic 2", startTime: 5 * 60 + 10, endTime: 7 * 60 + 25),
                    SendableChapter(title: "Conclusion", startTime: 7 * 60 + 25, endTime: nil)
                ]
            ),
            (
                """
                0:00 Intro
                1:30 Overview
                3:45 Topic 1
                5:10 Topic 2
                7:25 Conclusion
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 30),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30, endTime: 3 * 60 + 45),
                    SendableChapter(title: "Topic 1", startTime: 3 * 60 + 45, endTime: 5 * 60 + 10),
                    SendableChapter(title: "Topic 2", startTime: 5 * 60 + 10, endTime: 7 * 60 + 25),
                    SendableChapter(title: "Conclusion", startTime: 7 * 60 + 25, endTime: nil)
                ]
            ),
            (
                """
                00:00 — Introduction;
                01:30 - Overview;
                03:45 - Topic 1,
                05:10 - Topic 2,
                07:25 - Conclusion
                """,
                [
                    SendableChapter(title: "Introduction", startTime: 0, endTime: 1 * 60 + 30),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30, endTime: 3 * 60 + 45),
                    SendableChapter(title: "Topic 1", startTime: 3 * 60 + 45, endTime: 5 * 60 + 10),
                    SendableChapter(title: "Topic 2", startTime: 5 * 60 + 10, endTime: 7 * 60 + 25),
                    SendableChapter(title: "Conclusion", startTime: 7 * 60 + 25, endTime: nil)
                ]
            ),
            (
                """
                • 00:00 Intro
                • 01:30 Overview
                • 03:45 Topic 1
                - 05:10 Topic 2
                - 07:25 Conclusion
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 30),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30, endTime: 3 * 60 + 45),
                    SendableChapter(title: "Topic 1", startTime: 3 * 60 + 45, endTime: 5 * 60 + 10),
                    SendableChapter(title: "Topic 2", startTime: 5 * 60 + 10, endTime: 7 * 60 + 25),
                    SendableChapter(title: "Conclusion", startTime: 7 * 60 + 25, endTime: nil)
                ]
            ),
            (
                """
                Chapters:
                Intro 00:00
                Crazy Tundra truck 01:21
                Li Auto van 10:12
                Trivia 15:13
                AT&T (Sponsored) 16:27
                New Mac Mini 17:18
                Apps that we love/hate 40:34
                AT&T (Sponsored) 01:06:40
                Overrated or Underrated? 01:07:32
                Trivia answers 01:46:24
                Outro 01:51:27
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 21),
                    SendableChapter(title: "Crazy Tundra truck", startTime: 1 * 60 + 21, endTime: 10 * 60 + 12),
                    SendableChapter(title: "Li Auto van", startTime: 10 * 60 + 12, endTime: 15 * 60 + 13),
                    SendableChapter(title: "Trivia", startTime: 15 * 60 + 13, endTime: 16 * 60 + 27),
                    SendableChapter(title: "AT&T (Sponsored)", startTime: 16 * 60 + 27, endTime: 17 * 60 + 18),
                    SendableChapter(title: "New Mac Mini", startTime: 17 * 60 + 18, endTime: 40 * 60 + 34),
                    SendableChapter(title: "Apps that we love/hate", startTime: 40 * 60 + 34, endTime: 3600 + 6 * 60 + 40),
                    SendableChapter(title: "AT&T (Sponsored)", startTime: 3600 + 6 * 60 + 40, endTime: 3600 + 7 * 60 + 32),
                    SendableChapter(title: "Overrated or Underrated?", startTime: 1 * 3600 + 7 * 60 + 32, endTime: 3600 + 46 * 60 + 24),
                    SendableChapter(title: "Trivia answers", startTime: 3600 + 46 * 60 + 24, endTime: 3600 + 51 * 60 + 27),
                    SendableChapter(title: "Outro", startTime: 3600 + 51 * 60 + 27, endTime: nil)
                ]
            ),
            (
                """
                Chapters:
                00:00 Intro
                01:21 Crazy Tundra truck
                10:12 Li Auto van
                15:13 Trivia
                16:27 AT&T (Sponsored)
                17:18 New Mac Mini
                40:34 Apps that we love/hate
                01:06:40 AT&T (Sponsored)
                01:07:32 Overrated or Underrated?
                01:46:24 Trivia answers
                01:51:27 Outro
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 21),
                    SendableChapter(title: "Crazy Tundra truck", startTime: 1 * 60 + 21, endTime: 10 * 60 + 12),
                    SendableChapter(title: "Li Auto van", startTime: 10 * 60 + 12, endTime: 15 * 60 + 13),
                    SendableChapter(title: "Trivia", startTime: 15 * 60 + 13, endTime: 16 * 60 + 27),
                    SendableChapter(title: "AT&T (Sponsored)", startTime: 16 * 60 + 27, endTime: 17 * 60 + 18),
                    SendableChapter(title: "New Mac Mini", startTime: 17 * 60 + 18, endTime: 40 * 60 + 34),
                    SendableChapter(title: "Apps that we love/hate", startTime: 40 * 60 + 34, endTime: 3600 + 6 * 60 + 40),
                    SendableChapter(title: "AT&T (Sponsored)", startTime: 3600 + 6 * 60 + 40, endTime: 3600 + 7 * 60 + 32),
                    SendableChapter(title: "Overrated or Underrated?", startTime: 1 * 3600 + 7 * 60 + 32, endTime: 3600 + 46 * 60 + 24),
                    SendableChapter(title: "Trivia answers", startTime: 3600 + 46 * 60 + 24, endTime: 3600 + 51 * 60 + 27),
                    SendableChapter(title: "Outro", startTime: 3600 + 51 * 60 + 27, endTime: nil)
                ]
            ),
            (
                """
                separators

                0:00: Intro,
                1:30 - Overview,
                03:45 | Topic 1,
                05:10| Topic 2,
                07:25 Conclusion,
                07:50 "Me at the zoo" turns 20
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 30),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30, endTime: 3 * 60 + 45),
                    SendableChapter(title: "Topic 1", startTime: 3 * 60 + 45, endTime: 5 * 60 + 10),
                    SendableChapter(title: "Topic 2", startTime: 5 * 60 + 10, endTime: 7 * 60 + 25),
                    SendableChapter(title: "Conclusion", startTime: 7 * 60 + 25, endTime: 7 * 60 + 50),
                    SendableChapter(title: #""Me at the zoo" turns 20"#, startTime: 7 * 60 + 50, endTime: nil)
                ]
            ),
            (
                """
                parenthesis

                (0:00) Intro,
                (1:30) - Overview,
                (03:45) Topic 1,
                (05:10) | Topic 2,
                (07:25) Conclusion
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 30),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30, endTime: 3 * 60 + 45),
                    SendableChapter(title: "Topic 1", startTime: 3 * 60 + 45, endTime: 5 * 60 + 10),
                    SendableChapter(title: "Topic 2", startTime: 5 * 60 + 10, endTime: 7 * 60 + 25),
                    SendableChapter(title: "Conclusion", startTime: 7 * 60 + 25, endTime: nil)
                ]
            ),
            (
                """
                links

                1:56 Dino Hab:
                https://www.uploadvr.com/raise

                6:55 Encounter Dinosaurs:
                https://www.uploadvr.com/encounter-dinosaurs/

                8:00 Encounter: Dinosaurs
                """,
                [
                    SendableChapter(title: nil, startTime: 0, endTime: 1 * 60 + 56, category: .generated),
                    SendableChapter(
                        title: "Dino Hab",
                        startTime: 1 * 60 + 56,
                        endTime: 6 * 60 + 55,
                        link: URL(
                            string: "https://www.uploadvr.com/raise"
                        )
                    ),
                    SendableChapter(
                        title: "Encounter Dinosaurs",
                        startTime: 6 * 60 + 55,
                        endTime: 8 * 60,
                        link: URL(
                            string: "https://www.uploadvr.com/encounter-dinosaurs/"
                        )
                    ),
                    SendableChapter(title: "Encounter: Dinosaurs", startTime: 8 * 60, endTime: nil)
                ]
            ),
            (
                """
                decimals

                0:00.0 Intro
                1:30.345 Overview
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 1 * 60 + 30 + 0.345),
                    SendableChapter(title: "Overview", startTime: 1 * 60 + 30 + 0.345, endTime: nil),
                ]
            ),
            (
                """
                ► Timestamps
                    0:00 Intro
                    0:40 Project Setup
                    1:12 Implementing Conditional Rating Popup
                """,
                [
                    SendableChapter(title: "Intro", startTime: 0, endTime: 40),
                    SendableChapter(title: "Project Setup", startTime: 40, endTime: 1 * 60 + 12),
                    SendableChapter(title: "Implementing Conditional Rating Popup", startTime: 1 * 60 + 12, endTime: nil)
                ]
            ),

            // time range format: start <sep> end <sep> Title (same separator pattern applies on both sides)
            (
                """
                00:00 -  00:55 - I Showed My Breasts to AI
                00:55 -  05:00 - Second chapter
                """,
                [
                    SendableChapter(title: "I Showed My Breasts to AI", startTime: 0, endTime: 55),
                    SendableChapter(title: "Second chapter", startTime: 55, endTime: nil)
                ]
            ),
            (
                """
                00:00 —  00:55 — Third chapter title
                00:55 —  05:00 — Fourth chapter title
                """,
                [
                    SendableChapter(title: "Third chapter title", startTime: 0, endTime: 55),
                    SendableChapter(title: "Fourth chapter title", startTime: 55, endTime: nil)
                ]
            ),
            (
                """
                00:00 - 00:55 | Fifth chapter title
                00:55 - 05:00 | Sixth chapter title
                """,
                [
                    SendableChapter(title: "Fifth chapter title", startTime: 0, endTime: 55),
                    SendableChapter(title: "Sixth chapter title", startTime: 55, endTime: nil)
                ]
            ),

            // time range format: start - end  Title (end time is ignored)
            (
                """
                00:00 - 00:41  Chinese robots are invading America
                00:41 - 03:15  The rise of automation
                03:15 - 10:00  What experts say
                """,
                [
                    SendableChapter(title: "Chinese robots are invading America", startTime: 0, endTime: 41),
                    SendableChapter(title: "The rise of automation", startTime: 41, endTime: 3 * 60 + 15),
                    SendableChapter(title: "What experts say", startTime: 3 * 60 + 15, endTime: nil)
                ]
            ),
            (
                """
                1:23:45 - 2:34:56  Long video chapter one
                2:34:56 - 3:00:00  Long video chapter two
                """,
                [
                    SendableChapter(title: nil, startTime: 0, endTime: 1 * 3600 + 23 * 60 + 45, category: .generated),
                    SendableChapter(title: "Long video chapter one", startTime: 1 * 3600 + 23 * 60 + 45, endTime: 2 * 3600 + 34 * 60 + 56),
                    SendableChapter(title: "Long video chapter two", startTime: 2 * 3600 + 34 * 60 + 56, endTime: nil)
                ]
            ),

            // emoticon title: the separator must not eat the ":" of ":)"
            (
                """
                0:00 Welcome
                16:07 How are brain implants huge if true?
                17:40 :)
                """,
                [
                    SendableChapter(title: "Welcome", startTime: 0, endTime: 16 * 60 + 7),
                    SendableChapter(title: "How are brain implants huge if true?", startTime: 16 * 60 + 7, endTime: 17 * 60 + 40),
                    SendableChapter(title: ":)", startTime: 17 * 60 + 40, endTime: nil)
                ]
            ),
        ]

        for (description, expected) in testValues {
            let chapters = ChapterService.extractChapters(from: description, videoDuration: nil)
            let isEqual = checkChapterEqual(chapters, expected)
            if !isEqual {
                print("chapters", chapters)
                print("expected", expected)
                print("\n")
            }
            XCTAssertTrue(isEqual)
        }
    }

    // MARK: Helper functions

    func doChapterMergeTest(
        chapters: [SendableChapter],
        sponsorSegments: [SendableChapter],
        duration: Double? = nil,
        expected: [SendableChapter]
    ) {

        let cleanSponsorSegments = ChapterService.cleanExternalChapters(sponsorSegments)
        let result = ChapterService.mergeSponsorSegments(
            chapters,
            sponsorSegments: cleanSponsorSegments,
            duration: duration
        )

        print("result: \(result)")

        checkChapterStartEndTimes(result)
        let isEqual = checkChapterEqual(result, expected)
        if !isEqual {
            print("chapters", result)
            print("expected", expected)
            print("\n")
        }
        XCTAssertTrue(isEqual)
    }

    /// Makes sure title, times, and category are the same
    func checkChapterEqual(_ lhs: [SendableChapter], _ rhs: [SendableChapter]) -> Bool {
        XCTAssertEqual(lhs.count, rhs.count)

        for (index, chapter) in lhs.enumerated() {
            if chapter.title != rhs[index].title {
                print("title mismatch: \(chapter.title) != \(rhs[index].title)")
                return false
            }

            if chapter.startTime != rhs[index].startTime {
                print("start time mismatch: \(chapter.startTime) != \(rhs[index].startTime)")
                return false
            }

            if chapter.endTime != rhs[index].endTime {
                print("end time mismatch: \(chapter.endTime) != \(rhs[index].endTime)")
                return false
            }

            if chapter.category != rhs[index].category {
                print("category mismatch: \(chapter.category) != \(rhs[index].category)")
                return false
            }

            if chapter.link != rhs[index].link {
                print("link mismatch: \(chapter.link) != \(rhs[index].link)")
                return false
            }
        }

        return true
    }

    /// Check that each end of the previous chapter matches the start of the next chapter
    func checkChapterStartEndTimes(_ chapters: [SendableChapter]) {
        for index in 0..<chapters.count - 1 {
            let currentChapter = chapters[index]
            let nextChapter = chapters[index + 1]

            // Ensure both chapters have endTime and startTime
            guard let currentEndTime = currentChapter.endTime else {
                print("Chapters \(currentChapter.description) or \(nextChapter.description) do not have valid end/start times.")
                continue
            }
            let nextStartTime = nextChapter.startTime

            // Check if the end time of the current chapter and the start time of the next chapter are within tolerance
            let timeDifference = abs(nextStartTime - currentEndTime)
            XCTAssertEqual(
                timeDifference,
                0,
                "Time difference between \(currentChapter.description) and \(nextChapter.description)"
                    + " exceeds \(Const.chapterTimeTolerance) seconds: \(timeDifference)"
            )
        }
    }

    // Check if the end time of the current chapter and the start time of the next chapter are within tolerance
    func testChaptersSimilarity_allEqual() {
        let chapters1: [SendableChapter] = [
            .init(0, to: 10, "Intro"),
            .init(10, to: 20, "Middle"),
            .init(20, to: 30, "End")
        ]
        let chapters2: [Chapter] = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil),
            Chapter(title: "End", time: 20, endTime: 30, category: nil)
        ]
        let similarity = ChapterService.chaptersSimilarity(chapters1, chapters2)
        XCTAssertEqual(similarity, 1.0)
    }

    func testChaptersSimilarity_noneEqual() {
        let chapters1: [SendableChapter] = [
            .init(0, to: 10, "Intro"),
            .init(10, to: 20, "Middle"),
            .init(20, to: 30, "End")
        ]
        let chapters2: [Chapter] = [
            Chapter(title: "A", time: 100, endTime: 110, category: nil),
            Chapter(title: "B", time: 110, endTime: 120, category: nil),
            Chapter(title: "C", time: 120, endTime: 130, category: nil)
        ]
        let similarity = ChapterService.chaptersSimilarity(chapters1, chapters2)
        XCTAssertEqual(similarity, 0.0)
    }

    func testChaptersSimilarity_partialEqual() {
        let chapters1: [SendableChapter] = [
            .init(0, to: 10, "Intro"),
            .init(10, to: 20, "Middle"),
            .init(20, to: 30, "End")
        ]
        let chapters2: [Chapter] = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "B", time: 110, endTime: 120, category: nil),
            Chapter(title: "End", time: 20, endTime: 30, category: nil)
        ]
        // sorted by start time before pairing, so "B" lands opposite "Middle" and shifts "End"
        let similarity = ChapterService.chaptersSimilarity(chapters1, chapters2)
        XCTAssertEqual(similarity, 1.0 / 3.0)
    }

    func testChaptersSimilarity_ignoresChapterOrder() {
        let chapters1: [SendableChapter] = [
            .init(0, to: 10, "Intro"),
            .init(10, to: 20, "Middle"),
            .init(20, to: 30, "End")
        ]
        // a relationship hands its chapters back in no particular order
        let chapters2: [Chapter] = [
            Chapter(title: "End", time: 20, endTime: 30, category: nil),
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil)
        ]
        let similarity = ChapterService.chaptersSimilarity(chapters1, chapters2)
        XCTAssertEqual(similarity, 1.0)
    }

    func testChaptersSimilarity_emptyArrays() {
        let chapters1: [SendableChapter] = []
        let chapters2: [Chapter] = []
        let similarity = ChapterService.chaptersSimilarity(chapters1, chapters2)
        XCTAssertEqual(similarity, 0.0)
    }

    func testChaptersSimilarity_differentLengths() {
        let chapters1: [SendableChapter] = [
            .init(0, to: 10, "Intro"),
            .init(10, to: 20, "Middle")
        ]
        let chapters2: [Chapter] = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil),
            Chapter(title: "End", time: 20, endTime: 30, category: nil)
        ]
        let similarity = ChapterService.chaptersSimilarity(chapters1, chapters2)
        XCTAssertEqual(similarity, 1.0)
    }

    // MARK: - applySkipIntro

    func testApplySkipIntro_nilSecondsIsNoOp() {
        let chapters: [SendableChapter] = [.init(0, to: 30, "Intro")]
        XCTAssertEqual(
            ChapterService.applySkipIntro(chapters, skipIntroSeconds: nil, videoDuration: nil),
            chapters
        )
    }

    func testApplySkipIntro_zeroSecondsIsNoOp() {
        let chapters: [SendableChapter] = [.init(0, to: 30, "Intro")]
        XCTAssertEqual(
            ChapterService.applySkipIntro(chapters, skipIntroSeconds: 0, videoDuration: nil),
            chapters
        )
    }

    func testApplySkipIntro_emptyChaptersOpenEnded() {
        let result = ChapterService.applySkipIntro([], skipIntroSeconds: 20, videoDuration: nil)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].startTime, 0)
        XCTAssertEqual(result[0].endTime, 20)
        XCTAssertFalse(result[0].isActive)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertNil(result[1].endTime)
        XCTAssertTrue(result[1].isActive)
    }

    func testApplySkipIntro_emptyChaptersWithDuration() {
        let result = ChapterService.applySkipIntro([], skipIntroSeconds: 20, videoDuration: 100)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertEqual(result[1].endTime, 100)
    }

    func testApplySkipIntro_chapterFullyInsideIntroIsDropped() {
        let chapters: [SendableChapter] = [
            .init(0, to: 15, "Cold open"),
            .init(15, to: 60, "Main")
        ]
        let result = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 20, videoDuration: nil)
        // the 0-15 chapter is fully inside the skip window and is dropped, "Main" starts exactly at the boundary once
        // clamped, so no gap filler is needed
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].startTime, 0)
        XCTAssertEqual(result[0].endTime, 20)
        XCTAssertFalse(result[0].isActive)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertEqual(result[1].title, "Main")
    }

    func testApplySkipIntro_chapterStraddlingBoundaryIsTruncated() {
        let chapters: [SendableChapter] = [.init(0, to: 40, "Intro segment", category: .sponsor)]
        let result = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 20, videoDuration: nil)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertEqual(result[1].endTime, 40)
        XCTAssertEqual(result[1].title, "Intro segment")
        XCTAssertEqual(result[1].category, .sponsor)
    }

    func testApplySkipIntro_chapterAlreadyStartingAtBoundaryNeedsNoFiller() {
        let chapters: [SendableChapter] = [.init(20, to: 60, "Main")]
        let result = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 20, videoDuration: nil)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertEqual(result[1].title, "Main")
    }

    func testApplySkipIntro_gapBetweenIntroAndNextChapterIsFilled() {
        let chapters: [SendableChapter] = [.init(45, to: 60, "Main")]
        let result = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 20, videoDuration: nil)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertEqual(result[1].endTime, 45)
        XCTAssertTrue(result[1].isActive)
        XCTAssertEqual(result[2].startTime, 45)
    }

    func testApplySkipIntro_marksAndStampsTheGeneratedIntro() {
        let chapters: [SendableChapter] = [.init(0, to: 60, "Main")]
        let result = ChapterService.applySkipIntro(
            chapters, skipIntroSeconds: 20, videoDuration: 60, videoId: "abc"
        )
        XCTAssertTrue(result[0].isIntro)
        XCTAssertEqual(result[0].videoId, "abc", "otherwise every video's intro shares a chapterId")
        XCTAssertEqual(result[0].duration, 20, "the list shows a time label like any other chapter")
        XCTAssertFalse(result[1].isIntro)
    }

    /// The per-video override: same chapters either way, so re-enabling doesn't reshape the list.
    func testApplySkipIntro_keepIntroOnlyLeavesTheIntroActive() {
        let chapters: [SendableChapter] = [.init(0, to: 15, "Cold open"), .init(15, to: 60, "Main")]
        let skipped = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 20, videoDuration: 60)
        let kept = ChapterService.applySkipIntro(
            chapters, skipIntroSeconds: 20, videoDuration: 60, keepIntro: true
        )

        XCTAssertTrue(kept[0].isActive)
        XCTAssertEqual(kept.map(\.startTime), skipped.map(\.startTime))
        XCTAssertEqual(kept.map(\.endTime), skipped.map(\.endTime))
        XCTAssertEqual(kept.dropFirst().map(\.isActive), skipped.dropFirst().map(\.isActive))
    }

    func testApplySkipIntro_truncatedChapterDurationMatchesItsNewRange() {
        let chapters: [SendableChapter] = [.init(0, to: 40, "Straddling")]
        let result = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 20, videoDuration: 40)
        XCTAssertEqual(result[1].startTime, 20)
        XCTAssertEqual(result[1].duration, 20, "the first 20s belong to the intro now")
    }

    func testApplySkipIntro_secondsPastDurationIsNoOp() {
        // requested skip clamps to `videoDuration - chapterTimeTolerance`, which is <= 0 for a video shorter than the
        // tolerance itself — too short to skip into at all
        let chapters: [SendableChapter] = [.init(0, to: 1, "Only chapter")]
        let result = ChapterService.applySkipIntro(chapters, skipIntroSeconds: 30, videoDuration: 1)
        XCTAssertEqual(result, chapters)
    }

    // MARK: - applySkipOutro

    func testApplySkipOutro_nilSecondsIsNoOp() {
        let chapters: [SendableChapter] = [.init(0, to: 60, "Main")]
        XCTAssertEqual(
            ChapterService.applySkipOutro(chapters, skipOutroSeconds: nil, videoDuration: 60),
            chapters
        )
    }

    /// There's no end to measure back from, so the chapters are left as they are.
    func testApplySkipOutro_nilDurationIsNoOp() {
        let chapters: [SendableChapter] = [.init(0, to: 60, "Main")]
        XCTAssertEqual(
            ChapterService.applySkipOutro(chapters, skipOutroSeconds: 20, videoDuration: nil),
            chapters
        )
    }

    func testApplySkipOutro_emptyChaptersAreFilledUpToTheOutro() {
        let result = ChapterService.applySkipOutro([], skipOutroSeconds: 20, videoDuration: 100)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].startTime, 0)
        XCTAssertEqual(result[0].endTime, 80)
        XCTAssertTrue(result[0].isActive)
        XCTAssertEqual(result[1].startTime, 80)
        XCTAssertEqual(result[1].endTime, 100)
        XCTAssertFalse(result[1].isActive)
    }

    func testApplySkipOutro_chapterFullyInsideOutroIsDropped() {
        let chapters: [SendableChapter] = [
            .init(0, to: 85, "Main"),
            .init(85, to: 100, "Credits")
        ]
        let result = ChapterService.applySkipOutro(chapters, skipOutroSeconds: 20, videoDuration: 100)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].title, "Main")
        XCTAssertEqual(result[0].endTime, 80)
        XCTAssertEqual(result[1].startTime, 80)
        XCTAssertFalse(result[1].isActive)
    }

    func testApplySkipOutro_chapterStraddlingBoundaryIsTruncated() {
        let chapters: [SendableChapter] = [.init(0, to: 40, "First"), .init(40, to: 100, "Second")]
        let result = ChapterService.applySkipOutro(chapters, skipOutroSeconds: 20, videoDuration: 100)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[1].title, "Second")
        XCTAssertEqual(result[1].endTime, 80)
        XCTAssertEqual(result[1].duration, 40, "the last 20s belong to the outro now")
    }

    func testApplySkipOutro_gapBeforeTheOutroIsFilled() {
        let chapters: [SendableChapter] = [.init(0, to: 40, "First")]
        let result = ChapterService.applySkipOutro(chapters, skipOutroSeconds: 20, videoDuration: 100)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[1].startTime, 40)
        XCTAssertEqual(result[1].endTime, 80)
        XCTAssertTrue(result[1].isActive)
        XCTAssertEqual(result[2].startTime, 80)
    }

    func testApplySkipOutro_marksAndStampsTheGeneratedOutro() {
        let chapters: [SendableChapter] = [.init(0, to: 100, "Main")]
        let result = ChapterService.applySkipOutro(
            chapters, skipOutroSeconds: 20, videoDuration: 100, videoId: "abc"
        )
        XCTAssertTrue(result[1].isOutro)
        XCTAssertEqual(result[1].videoId, "abc", "otherwise every video's outro shares a chapterId")
        XCTAssertEqual(result[1].duration, 20, "the list shows a time label like any other chapter")
        XCTAssertFalse(result[0].isOutro)
    }

    func testApplySkipOutro_keepOutroOnlyLeavesTheOutroActive() {
        let chapters: [SendableChapter] = [.init(0, to: 85, "Main"), .init(85, to: 100, "Credits")]
        let skipped = ChapterService.applySkipOutro(chapters, skipOutroSeconds: 20, videoDuration: 100)
        let kept = ChapterService.applySkipOutro(
            chapters, skipOutroSeconds: 20, videoDuration: 100, keepOutro: true
        )

        XCTAssertTrue(kept[kept.count - 1].isActive)
        XCTAssertEqual(kept.map(\.startTime), skipped.map(\.startTime))
        XCTAssertEqual(kept.map(\.endTime), skipped.map(\.endTime))
        XCTAssertEqual(kept.dropLast().map(\.isActive), skipped.dropLast().map(\.isActive))
    }

    /// A skip that covers the whole video leaves nothing to play, so it's ignored.
    func testApplySkipOutro_secondsPastDurationIsNoOp() {
        let chapters: [SendableChapter] = [.init(0, to: 30, "Only chapter")]
        let result = ChapterService.applySkipOutro(chapters, skipOutroSeconds: 60, videoDuration: 30)
        XCTAssertEqual(result, chapters)
    }
}

final class ChapterReconcileTests: XCTestCase {

    /// These reach the app's own store — a context nothing saves still autosaves eventually — so
    /// every one has to be taken back out through the context that holds it. Anything left behind
    /// counts towards `SharedContextActorTests`' video tally. Chapters go with the cascade rule.
    private var created = [Video]()

    override func tearDown() {
        for video in created where !video.isDeleted {
            guard let context = video.modelContext else { continue }
            context.delete(video)
            try? context.save()
        }
        created.removeAll()
        super.tearDown()
    }

    private func makeVideo(owning chapters: [Chapter], in context: ModelContext) -> Video {
        let video = Video(title: "My Video", url: nil, youtubeId: "reconcile-\(UUID().uuidString)")
        context.insert(video)
        chapters.forEach(context.insert)
        ChapterService.attach(chapters, to: video)
        created.append(video)
        return video
    }

    /// Why `attach` writes the row side first: a check made after the array assignment never fires.
    func testAssigningTheArrayAlsoFillsInTheRowSide() {
        let context = DataProvider.newContext()
        let rows = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil)
        ]
        let video = makeVideo(owning: [], in: context)
        rows.forEach(context.insert)

        video.chapters = rows

        XCTAssertEqual(rows.compactMap(\.video).count, rows.count,
                       "the inverse populates the row side, so a later !== check skips every row")
    }

    func testUnchangedChaptersKeepTheirRows() {
        let context = DataProvider.newContext()
        let existing = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil)
        ]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters(
            [.init(0, to: 10, "Intro"), .init(10, to: 20, "Middle")], for: video
        )

        XCTAssertFalse(result.hasChanges)
        XCTAssertTrue(result.chapters[0] === existing[0])
        XCTAssertTrue(result.chapters[1] === existing[1])
    }

    func testChangedChapterIsUpdatedInPlaceInsteadOfReplaced() {
        let context = DataProvider.newContext()
        let existing = [Chapter(title: "Intro", time: 0, endTime: nil, category: nil)]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters([.init(0, to: 10, "Intro")], for: video)

        XCTAssertTrue(result.hasChanges)
        XCTAssertTrue(result.chapters[0] === existing[0], "the row has to survive, not be recreated")
        XCTAssertFalse(existing[0].isDeleted)
        XCTAssertEqual(result.chapters[0].endTime, 10)
    }

    func testSurplusChaptersAreDeleted() {
        let context = DataProvider.newContext()
        let existing = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil),
            Chapter(title: "End", time: 20, endTime: 30, category: nil)
        ]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters([.init(0, to: 10, "Intro")], for: video)

        XCTAssertTrue(result.hasChanges)
        XCTAssertEqual(result.chapters.count, 1)
        XCTAssertTrue(existing[1].isDeleted)
        XCTAssertTrue(existing[2].isDeleted)
    }

    func testMissingChaptersAreInserted() {
        let context = DataProvider.newContext()
        let existing = [Chapter(title: "Intro", time: 0, endTime: 10, category: nil)]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters(
            [.init(0, to: 10, "Intro"), .init(10, to: 20, "Middle")], for: video
        )

        XCTAssertTrue(result.hasChanges)
        XCTAssertEqual(result.chapters.count, 2)
        XCTAssertTrue(result.chapters[0] === existing[0])
        XCTAssertEqual(result.chapters[1].title, "Middle")
        XCTAssertFalse(result.chapters[1].isDeleted)
    }

    /// Every row an insert creates has to name its video, or it syncs and exports as an orphan.
    func testInsertedRowsNameTheirVideo() {
        let context = DataProvider.newContext()
        let video = makeVideo(owning: [], in: context)

        let result = ChapterService.reconcileChapters(
            [.init(0, to: 10, "Intro"), .init(10, to: 20, "Middle")], for: video
        )

        XCTAssertTrue(result.chapters.allSatisfy { $0.video === video })
        XCTAssertEqual(video.chapters?.count, 2)
    }

    func testMergedRowsNameTheirVideoOnTheMergedSide() {
        let context = DataProvider.newContext()
        let video = makeVideo(owning: [], in: context)

        let result = ChapterService.reconcileChapters(
            [.init(0, to: 10, "Ad", category: .sponsor)], for: video, merged: true
        )

        XCTAssertTrue(result.chapters.allSatisfy { $0.mergedChapterVideo === video })
        XCTAssertTrue(result.chapters.allSatisfy { $0.video == nil })
        XCTAssertEqual(video.mergedChapters?.count, 1)
    }

    func testExistingRowsArePairedInStartTimeOrder() {
        let context = DataProvider.newContext()
        let existing = [
            Chapter(title: "Middle", time: 10, endTime: 20, category: nil),
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil)
        ]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters(
            [.init(0, to: 10, "Intro"), .init(10, to: 20, "Middle")], for: video
        )

        XCTAssertFalse(result.hasChanges)
        XCTAssertTrue(result.chapters[0] === existing[1])
        XCTAssertTrue(result.chapters[1] === existing[0])
    }

    /// A hand-toggled `isActive` used to survive an otherwise identical refresh because the row
    /// was kept as-is. Reusing the row has to keep that true.
    func testManualIsActiveSurvivesAnOtherwiseIdenticalChapter() {
        let context = DataProvider.newContext()
        let existing = [Chapter(title: "Intro", time: 0, endTime: 10, isActive: false, category: nil)]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters([.init(0, to: 10, "Intro")], for: video)

        XCTAssertFalse(result.hasChanges)
        XCTAssertFalse(result.chapters[0].isActive)
    }

    /// The counterpart: a changed chapter used to be recreated from the incoming one, so
    /// `isActive` went back to what the feed said. Overwriting in place keeps that.
    func testIsActiveIsRestoredWhenTheChapterChanged() {
        let context = DataProvider.newContext()
        let existing = [Chapter(title: "Intro", time: 0, endTime: 10, isActive: false, category: nil)]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters([.init(0, to: 10, "Renamed")], for: video)

        XCTAssertTrue(result.hasChanges)
        XCTAssertTrue(result.chapters[0].isActive)
        XCTAssertEqual(result.chapters[0].title, "Renamed")
    }

    func testEmptyDesiredDeletesEverything() {
        let context = DataProvider.newContext()
        let existing = [Chapter(title: "Intro", time: 0, endTime: 10, category: nil)]
        let video = makeVideo(owning: existing, in: context)

        let result = ChapterService.reconcileChapters([], for: video)

        XCTAssertTrue(result.hasChanges)
        XCTAssertTrue(result.chapters.isEmpty)
        XCTAssertTrue(existing[0].isDeleted)
        XCTAssertEqual(video.chapters?.count ?? 0, 0, "the relationship can't be left listing gone rows")
    }

    func testReconcilingNothingIntoNothingReportsNoChanges() {
        let context = DataProvider.newContext()
        let video = makeVideo(owning: [], in: context)
        let result = ChapterService.reconcileChapters([], for: video)

        XCTAssertFalse(result.hasChanges)
        XCTAssertTrue(result.chapters.isEmpty)
    }

    /// A shorter merge used to leave the extra rows both listed on the video and undeleted.
    func testUpdateIfNeededTrimsASurplusMerge() {
        let context = DataProvider.newContext()
        let existing = [
            Chapter(title: "Intro", time: 0, endTime: 10, category: nil),
            Chapter(title: "Ad", time: 10, endTime: 20, category: .sponsor)
        ]
        let video = makeVideo(owning: [], in: context)
        existing.forEach(context.insert)
        video.mergedChapters = existing

        ChapterService.updateIfNeeded([.init(0, to: 10, "Intro")], video)

        XCTAssertEqual(video.mergedChapters?.count, 1)
        XCTAssertTrue(existing[1].isDeleted)
    }

    /// The player's video comes from a context of its own (`loadTopmostVideoFromQueue`), so a
    /// merged row built anywhere else and then attached is a SwiftData fatal error — the crash on
    /// launch as soon as the SponsorBlock merge ran.
    func testUpdateIfNeededBuildsRowsInTheVideosContext() {
        let videoContext = DataProvider.newContext()
        let video = makeVideo(owning: [], in: videoContext)
        try? videoContext.save()

        ChapterService.updateIfNeeded([.init(0, to: 10, "Intro")], video)

        XCTAssertEqual(video.mergedChapters?.count, 1)
        XCTAssertTrue(video.mergedChapters?.first?.modelContext === videoContext)
    }

    /// Without a video the old version still built and inserted chapter rows, then dropped them
    /// on the floor when the assignment no-oped.
    func testUpdateIfNeededWithoutAVideoInsertsNothing() {
        let context = DataProvider.newContext()

        ChapterService.updateIfNeeded([.init(0, to: 10, "Intro")], nil)

        XCTAssertTrue(context.insertedModelsArray.isEmpty)
    }

    /// Deleting a row does not take it out of the relationship that lists it — checked against the
    /// old `deleteChapters`, which left both arrays pointing at rows it had just deleted. That is
    /// the state a reader picks up and traps on, so clearing has to be explicit.
    func testDeleteMergedChaptersClearsTheRelationship() {
        let context = DataProvider.newContext()
        let video = makeVideo(owning: [], in: context)
        let merged = Chapter(title: "Ad", time: 10, endTime: 20, category: .sponsor)
        context.insert(merged)
        ChapterService.attach([merged], to: video, merged: true)

        CleanupService.deleteMergedChapters(from: video, context)

        XCTAssertEqual(video.mergedChapters?.count ?? 0, 0)
        XCTAssertTrue(merged.isDeleted)
        XCTAssertNil(video.sponserBlockUpdateDate)
    }

    /// `updateDuration` used to save a throwaway context, so the edits it made to the video's own
    /// chapters were left sitting unsaved and only persisted if something else happened to save.
    func testUpdateDurationPersistsThroughTheVideosContext() {
        let context = DataProvider.newContext()
        let openEnded = Chapter(title: "Intro", time: 0, endTime: nil, category: nil)
        let video = makeVideo(owning: [openEnded], in: context)
        try? context.save()

        ChapterService.updateDuration(video, duration: 70)

        // read back through a separate context: only a save on the video's own context shows up here
        let fresh = DataProvider.newContext()
        let youtubeId = video.youtubeId
        let descriptor = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == youtubeId })
        let reloaded = try? fresh.fetch(descriptor).first
        XCTAssertEqual(reloaded?.chapters?.first?.endTime, 70)
    }

    /// The generated intro starts at 0 like the video's own first chapter, so matching it by start time would hand
    /// back — and toggle — the wrong row.
    @MainActor
    func testMaterializeRefusesTheGeneratedIntro() {
        let context = DataProvider.newContext()
        let own = [Chapter(title: "Chapter 1", time: 0, endTime: 60, category: nil)]
        let video = makeVideo(owning: own, in: context)

        let intro = SendableChapter(
            title: "skipIntro",
            startTime: 0,
            endTime: 20,
            isActive: false,
            category: .generated,
            isIntro: true
        )

        XCTAssertNil(
            ChapterService.materialize(intro, of: video),
            "a row here is the video's own first chapter, and toggling it would disable that"
        )
    }
}

/// In-memory stand-in for NSUbiquitousKeyValueStore so settings tests don't touch iCloud
final class FakeKeyValueStore: KeyValueStoring {
    private var values = [String: Any]()

    init(_ values: [String: Any] = [:]) {
        self.values = values
    }

    func object(forKey aKey: String) -> Any? {
        values[aKey]
    }

    func set(_ anObject: Any?, forKey aKey: String) {
        values[aKey] = anObject
    }

    func removeObject(forKey aKey: String) {
        values.removeValue(forKey: aKey)
    }

    func longLong(forKey aKey: String) -> Int64 {
        (values[aKey] as? Int64) ?? Int64((values[aKey] as? Int) ?? 0)
    }

    func bool(forKey aKey: String) -> Bool {
        (values[aKey] as? Bool) ?? false
    }

    var dictionaryRepresentation: [String: Any] {
        values
    }
}

final class SponsorBlockSegmentSettingTests: XCTestCase {

    // MARK: - Defaults

    func testDefaults() {
        XCTAssertEqual(SponsorBlockSegmentSetting.sponsorDefault, .show)
        XCTAssertEqual(SponsorBlockSegmentSetting.selfPromoDefault, .show)
    }

    func testUnsetKeysFallBackToDefaults() {
        let store = FakeKeyValueStore()
        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .show
        )
        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.selfPromoSegmentSetting, default: .show, store: store),
            .show
        )
    }

    /// `.nothing` is stored as 0, which an unset key also reads back as
    func testStoredNothingIsNotMistakenForUnset() {
        let store = FakeKeyValueStore([
            Const.sponsorSegmentSetting: Int64(SponsorBlockSegmentSetting.nothing.rawValue)
        ])
        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .nothing
        )
    }

    func testStoredValueIsRead() {
        let store = FakeKeyValueStore([
            Const.selfPromoSegmentSetting: Int64(SponsorBlockSegmentSetting.showAndSkip.rawValue)
        ])
        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.selfPromoSegmentSetting, default: .nothing, store: store),
            .showAndSkip
        )
    }

    func testUnknownRawValueFallsBackToDefault() {
        let store = FakeKeyValueStore([Const.sponsorSegmentSetting: Int64(99)])
        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .show
        )
    }

    func testShowsChaptersAndSkips() {
        XCTAssertFalse(SponsorBlockSegmentSetting.nothing.showsChapters)
        XCTAssertFalse(SponsorBlockSegmentSetting.nothing.skips)

        XCTAssertTrue(SponsorBlockSegmentSetting.show.showsChapters)
        XCTAssertFalse(SponsorBlockSegmentSetting.show.skips)

        XCTAssertTrue(SponsorBlockSegmentSetting.showAndSkip.showsChapters)
        XCTAssertTrue(SponsorBlockSegmentSetting.showAndSkip.skips)
    }

    // MARK: - Migration

    private func makeDefaults(_ name: String = #function) -> UserDefaults {
        let suite = "SponsorBlockSegmentSettingTests.\(name)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite)!
    }

    func testMigratesEnabledAutoSkipToShowAndSkip() {
        let store = FakeKeyValueStore([Const.skipSponsorSegments: true])
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: makeDefaults())

        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .showAndSkip
        )
        // self promotion isn't migrated, it stays unset and falls back to its (now `.show`) default
        XCTAssertNil(store.object(forKey: Const.selfPromoSegmentSetting))
        XCTAssertNil(store.object(forKey: Const.skipSponsorSegments))
    }

    func testMigratesDisabledAutoSkipToShow() {
        let store = FakeKeyValueStore([Const.skipSponsorSegments: false])
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: makeDefaults())

        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .nothing, store: store),
            .show
        )
        XCTAssertNil(store.object(forKey: Const.skipSponsorSegments))
    }

    func testMigrationWithoutLegacyKeyWritesNothing() {
        let store = FakeKeyValueStore()
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: makeDefaults())

        XCTAssertNil(store.object(forKey: Const.sponsorSegmentSetting))
        XCTAssertNil(store.object(forKey: Const.selfPromoSegmentSetting))
    }

    /// The legacy key surviving means the old toggle was the user's last word, so it wins over
    /// a stale `sponsorSegmentSetting` rather than being dropped on the floor
    func testLegacyKeyOverwritesExistingSetting() {
        let store = FakeKeyValueStore([
            Const.skipSponsorSegments: true,
            Const.sponsorSegmentSetting: Int64(SponsorBlockSegmentSetting.nothing.rawValue)
        ])
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: makeDefaults())

        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .showAndSkip
        )
        XCTAssertNil(store.object(forKey: Const.skipSponsorSegments))
    }

    /// Dropping the legacy key on a run that migrates nothing would lose the setting for good
    func testMigrationWithoutLegacyKeyKeepsExistingSetting() {
        let store = FakeKeyValueStore([
            Const.sponsorSegmentSetting: Int64(SponsorBlockSegmentSetting.nothing.rawValue)
        ])
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: makeDefaults())

        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .nothing
        )
    }

    /// A backup made before the iCloud move restores the legacy key into UserDefaults
    func testMigratesLegacyKeyFromUserDefaults() {
        let store = FakeKeyValueStore()
        let defaults = makeDefaults()
        defaults.set(true, forKey: Const.skipSponsorSegments)

        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: defaults)

        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .showAndSkip
        )
        XCTAssertNil(defaults.object(forKey: Const.skipSponsorSegments))
    }

    func testMigrationIsIdempotent() {
        let store = FakeKeyValueStore([Const.skipSponsorSegments: true])
        let defaults = makeDefaults()

        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: defaults)
        store.set(Int64(SponsorBlockSegmentSetting.nothing.rawValue), forKey: Const.sponsorSegmentSetting)
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded(store: store, defaults: defaults)

        XCTAssertEqual(
            SponsorBlockSegmentSetting.stored(Const.sponsorSegmentSetting, default: .show, store: store),
            .nothing
        )
    }
}

final class SponsorBlockSegmentBehaviorTests: XCTestCase {

    // MARK: - Requested categories

    func testDefaultSettingsRequestSponsorOnly() {
        let categories = SponsorBlockSegmentSetting.requestedCategories(
            videoHasChapters: true,
            sponsorSetting: .show,
            selfPromoSetting: .nothing
        )
        XCTAssertEqual(categories, [.sponsor])
    }

    func testSelfPromoIsRequestedWhenEnabled() {
        let categories = SponsorBlockSegmentSetting.requestedCategories(
            videoHasChapters: true,
            sponsorSetting: .showAndSkip,
            selfPromoSetting: .show
        )
        XCTAssertEqual(categories, [.sponsor, .selfpromo])
    }

    func testSponsorIsNotRequestedWhenTurnedOff() {
        let categories = SponsorBlockSegmentSetting.requestedCategories(
            videoHasChapters: true,
            sponsorSetting: .nothing,
            selfPromoSetting: .showAndSkip
        )
        XCTAssertEqual(categories, [.selfpromo])
    }

    /// Without chapters of its own a video falls back to SponsorBlock's chapters
    func testChapterSegmentsAreRequestedWhenVideoHasNoChapters() {
        let categories = SponsorBlockSegmentSetting.requestedCategories(
            videoHasChapters: false,
            sponsorSetting: .nothing,
            selfPromoSetting: .nothing
        )
        XCTAssertEqual(categories, [.chapter])
    }

    func testNothingIsRequestedWhenBothCategoriesAreOff() {
        let categories = SponsorBlockSegmentSetting.requestedCategories(
            videoHasChapters: true,
            sponsorSetting: .nothing,
            selfPromoSetting: .nothing
        )
        XCTAssertTrue(categories.isEmpty)
    }

    // MARK: - Skipping

    private var sampleChapters: [SendableChapter] {
        [
            .init(0, to: 10, category: .sponsor),
            .init(10, to: 20, category: .selfpromo),
            .init(20, to: 30, "Content")
        ]
    }

    func testShowDoesNotSkip() {
        var chapters = sampleChapters
        ChapterService.skipSponsorBlockSegments(in: &chapters, sponsorSetting: .show, selfPromoSetting: .show)
        XCTAssertEqual(chapters.map(\.isActive), [true, true, true])
    }

    func testShowAndSkipDeactivatesSponsorOnly() {
        var chapters = sampleChapters
        ChapterService.skipSponsorBlockSegments(in: &chapters, sponsorSetting: .showAndSkip, selfPromoSetting: .show)
        XCTAssertEqual(chapters.map(\.isActive), [false, true, true])
    }

    func testShowAndSkipDeactivatesSelfPromoOnly() {
        var chapters = sampleChapters
        ChapterService.skipSponsorBlockSegments(in: &chapters, sponsorSetting: .show, selfPromoSetting: .showAndSkip)
        XCTAssertEqual(chapters.map(\.isActive), [true, false, true])
    }

    func testShowAndSkipDeactivatesBoth() {
        var chapters = sampleChapters
        ChapterService.skipSponsorBlockSegments(
            in: &chapters,
            sponsorSetting: .showAndSkip,
            selfPromoSetting: .showAndSkip
        )
        XCTAssertEqual(chapters.map(\.isActive), [false, false, true])
    }

    func testSkippingNeverTouchesRegularChapters() {
        var chapters: [SendableChapter] = [.init(0, to: 10, "Intro"), .init(10, to: 20, category: .chapter)]
        ChapterService.skipSponsorBlockSegments(
            in: &chapters,
            sponsorSetting: .showAndSkip,
            selfPromoSetting: .showAndSkip
        )
        XCTAssertEqual(chapters.map(\.isActive), [true, true])
    }

    func testModelChaptersAreSkipped() {
        let chapters = [
            Chapter(title: nil, time: 0, endTime: 10, category: .sponsor),
            Chapter(title: nil, time: 10, endTime: 20, category: .selfpromo),
            Chapter(title: "Content", time: 20, endTime: 30, category: nil)
        ]
        ChapterService.skipSponsorBlockSegments(in: chapters, sponsorSetting: .showAndSkip, selfPromoSetting: .show)
        XCTAssertEqual(chapters.map(\.isActive), [false, true, true])
    }

    // MARK: - API query

    func testCategoryApiNames() {
        XCTAssertEqual(ChapterCategory.sponsor.apiName, "sponsor")
        XCTAssertEqual(ChapterCategory.selfpromo.apiName, "selfpromo")
        XCTAssertEqual(ChapterCategory.chapter.apiName, "chapter")
        XCTAssertNil(ChapterCategory.generated.apiName)
    }

    func testSkipSegmentsRequiresAtLeastOneCategory() async {
        do {
            _ = try await SponsorBlockAPI.skipSegments(for: "gIMOtNzjHL4", categories: [])
            XCTFail("expected an error when no category is enabled")
        } catch SponsorBlockError.noCategories {
            // expected
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }
}

struct ChapterServiceTestData {

    static func getSponsoredVideo() -> Video {
        let videoDescription = """
CHAPTERS
---------------------------------------------------
0:00 Intro
1:16 Cables not Included
2:44 Keep it Basic
4:43 An Old Workhorse
5:45 Too Soon?
6:37 But Now!
7:18 Hehe
7:52 Linus Mad.
9:02 TUF one
10:20 Some Light Gaming
11:15 Let's go to Spain
11:59 They know what they have.
12:42 Linus-plaining water cooling
13:59 Linus Knows French?
15:23 He didn't just say that...
17:10 Just a GPU?
17:49 So Much Room for Activities!
18:44 Rainbow Road
20:23 Credits
"""
        return Video(
            title: "I Can’t Believe These are Real - Reacting to Ridiculous PCs on Craigslist",
            url: URL(string: "https://www.youtube.com/watch?v=gIMOtNzjHL4"),
            youtubeId: "gIMOtNzjHL4",
            thumbnailUrl: nil,
            publishedDate: nil,
            updatedDate: nil,
            youtubeChannelId: nil,
            duration: nil,
            elapsedSeconds: nil,
            videoDescription: videoDescription,
            watchedDate: nil,
            isYtShort: false,
            bookmarkedDate: nil,
            createdDate: nil
        )
    }
}

/// Podcast chapters are fetched, not parsed, but they stay out of the synced store exactly like a video's description
/// chapters: cached until the user edits them.
final class PodcastChapterCacheTests: XCTestCase {

    private var youtubeId = ""
    private var created = [Video]()

    private static let fetched: [SendableChapter] = [
        .init(0, to: 0, "Cold open"),
        .init(120, to: 0, "The main thing"),
        .init(900, to: 0, "Sign-off")
    ]

    override func setUp() {
        super.setUp()
        youtubeId = "podcastChapterTest-\(UUID().uuidString.prefix(8))"
    }

    override func tearDown() {
        ChapterService.invalidateDerivedChapters(youtubeId: youtubeId)
        for video in created where !video.isDeleted {
            guard let context = video.modelContext else { continue }
            for chapter in video.allChapterRows {
                context.delete(chapter)
            }
            context.delete(video)
            try? context.save()
        }
        created.removeAll()
        super.tearDown()
    }

    /// `mediaUrl` is what makes a `Video` a podcast episode.
    private func makeEpisode(
        duration: Double? = 1200,
        description: String? = nil,
        in context: ModelContext
    ) -> Video {
        let video = Video(
            title: "episode",
            url: nil,
            youtubeId: youtubeId,
            duration: duration,
            videoDescription: description,
            mediaUrl: URL(string: "https://example.com/\(youtubeId).mp3")
        )
        context.insert(video)
        try? context.save()
        created.append(video)
        return video
    }

    func testCachedChaptersAreShownWithoutWritingRows() {
        let context = DataProvider.newContext()
        let video = makeEpisode(in: context)

        ChapterService.cachePodcastChapters(Self.fetched, youtubeId: youtubeId)

        let shown = video.sortedChapterData
        XCTAssertEqual(shown.map(\.startTime), [0, 120, 900])
        XCTAssertEqual(shown.map(\.title), ["Cold open", "The main thing", "Sign-off"])
        XCTAssertTrue(video.chapters?.isEmpty ?? true, "caching may not write a single row")
    }

    /// End times are applied on read, so the duration the file reports once it loads wins over the one the feed
    /// advertised.
    func testEndTimesFollowTheVideosDuration() {
        let context = DataProvider.newContext()
        let video = makeEpisode(in: context)
        ChapterService.cachePodcastChapters(Self.fetched, youtubeId: youtubeId)

        XCTAssertEqual(video.sortedChapterData.last?.endTime, 1200)

        video.duration = 1500
        XCTAssertEqual(video.sortedChapterData.last?.endTime, 1500,
                       "a corrected duration has to reach the last chapter")
        XCTAssertEqual(video.sortedChapterData.first?.endTime, 120, "the rest are unaffected")
    }

    /// Only shows that ship no chapters of their own fall through to timestamps in the notes.
    func testFetchedChaptersWinOverTheDescription() {
        let context = DataProvider.newContext()
        let video = makeEpisode(description: "0:00 From the notes\n5:00 Second", in: context)

        XCTAssertEqual(video.sortedChapterData.map(\.title), ["From the notes", "Second"])

        ChapterService.cachePodcastChapters(Self.fetched, youtubeId: youtubeId)

        XCTAssertEqual(video.sortedChapterData.map(\.startTime), [0, 120, 900])
    }

    func testChaptersStartingAfterAnIntroGetABeginningChapter() {
        let context = DataProvider.newContext()
        let video = makeEpisode(in: context)
        let afterIntro = Self.fetched.dropFirst().map { $0 }

        ChapterService.cachePodcastChapters(afterIntro, youtubeId: youtubeId)

        let shown = video.sortedChapterData
        XCTAssertEqual(shown.map(\.startTime), [0, 120, 900])
        XCTAssertEqual(shown.first?.category, .generated)
        XCTAssertEqual(shown.first?.endTime, 120)
        XCTAssertEqual(shown.first?.videoId, youtubeId)
    }

    func testAnEpisodeWithoutCachedChaptersHasNone() {
        let context = DataProvider.newContext()
        let video = makeEpisode(in: context)

        XCTAssertTrue(video.sortedChapterData.isEmpty)
        XCTAssertNil(ChapterService.fetchedChapters(youtubeId: youtubeId, duration: 1200))
    }

    /// The first edit is where an episode's chapters become rows, same as a video's.
    @MainActor
    func testTheFirstEditMaterializesTheCachedChapters() {
        let context = DataProvider.newContext()
        let video = makeEpisode(in: context)
        ChapterService.cachePodcastChapters(Self.fetched, youtubeId: youtubeId)

        let toggled = video.sortedChapterData[1]
        let row = ChapterService.materialize(toggled, of: video)

        XCTAssertNotNil(row, "the chapter the user acted on has to end up with a row")
        XCTAssertEqual(row?.startTime, 120)
        XCTAssertEqual(video.chapters?.count, 3, "the whole set becomes rows, not just the one")
        XCTAssertTrue(video.chapters?.allSatisfy { $0.video != nil } ?? false)

        row?.isActive = false
        try? context.save()

        let shown = video.sortedChapterData
        XCTAssertEqual(shown.count, 3, "the rows are what's read from here on")
        XCTAssertEqual(shown.filter { !$0.isActive }.map(\.startTime), [120])
        XCTAssertNil(
            ChapterService.fetchedChapters(youtubeId: youtubeId, duration: 1200),
            "the cached copy goes, so it can't drift from the rows"
        )
    }
}

/// YouTube's generated chapters only fill in where a video has none of its own.
final class AutoChapterTests: XCTestCase {

    private var youtubeId = ""
    private var created = [Video]()

    private static let auto: [SendableChapter] = [
        .init(title: "Intro", startTime: 0),
        .init(title: "College", startTime: 110),
        .init(title: "Death", startTime: 544)
    ]

    override func setUp() {
        super.setUp()
        youtubeId = "autoChapterTest-\(UUID().uuidString.prefix(8))"
    }

    override func tearDown() {
        ChapterService.invalidateDerivedChapters(youtubeId: youtubeId)
        ChapterService.invalidateDerivedChapters(youtubeId: ChapterService.autoChaptersKey(youtubeId))
        for video in created where !video.isDeleted {
            guard let context = video.modelContext else { continue }
            for chapter in video.allChapterRows {
                context.delete(chapter)
            }
            context.delete(video)
            try? context.save()
        }
        created.removeAll()
        super.tearDown()
    }

    private func makeVideo(description: String? = "No timestamps here", in context: ModelContext) -> Video {
        let video = Video(
            title: "video", url: nil, youtubeId: youtubeId, duration: 900, videoDescription: description
        )
        context.insert(video)
        try? context.save()
        created.append(video)
        return video
    }

    private func response(key: String) -> [String: Any] {
        let json = """
        {"playerOverlays":{"playerOverlayRenderer":{"decoratedPlayerBarRenderer":{"decoratedPlayerBarRenderer":
        {"playerBar":{"multiMarkersPlayerBarRenderer":{"markersMap":[
        {"key":"QUIZ_MARKERS","value":{}},
        {"key":"\(key)","value":{"chapters":[
        {"chapterRenderer":{"title":{"simpleText":"My procrastination journey"},"timeRangeStartMillis":0}},
        {"chapterRenderer":{"title":{"simpleText":"The procrastinator's brain"},"timeRangeStartMillis":176239}}
        ]}}]}}}}}}}
        """
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
    }

    func testParsesOnlyGeneratedChapters() {
        let chapters = InnerTubeAPI.parseAutoChapters(from: response(key: "AUTO_CHAPTERS"))
        XCTAssertEqual(chapters.map(\.title), ["My procrastination journey", "The procrastinator's brain"])
        XCTAssertEqual(chapters.map(\.startTime), [0, 176.239])

        XCTAssertTrue(InnerTubeAPI.parseAutoChapters(from: response(key: "DESCRIPTION_CHAPTERS")).isEmpty)
        XCTAssertTrue(InnerTubeAPI.parseAutoChapters(from: [:]).isEmpty)
    }

    @MainActor
    func testFillInWithoutWritingRows() {
        let video = makeVideo(in: DataProvider.newContext())
        XCTAssertTrue(video.sortedChapterData.isEmpty)

        ChapterService.cacheAutoChapters(Self.auto, youtubeId: youtubeId)

        let shown = video.sortedChapterData
        XCTAssertEqual(shown.map(\.title), ["Intro", "College", "Death"])
        XCTAssertEqual(shown.map(\.endTime), [110, 544, 900])
        XCTAssertEqual(shown.first?.videoId, youtubeId)
        XCTAssertTrue(video.chapters?.isEmpty ?? true)
        XCTAssertTrue(video.hasOnlyAutoChapters)
    }

    @MainActor
    func testTheDescriptionWins() {
        let video = makeVideo(description: "0:00 Mine\n5:00 Also mine", in: DataProvider.newContext())
        ChapterService.cacheAutoChapters(Self.auto, youtubeId: youtubeId)

        XCTAssertEqual(video.sortedChapterData.map(\.title), ["Mine", "Also mine"])
    }

    @MainActor
    func testSegmentsAreMergedInButOtherChaptersWin() {
        let video = makeVideo(in: DataProvider.newContext())
        let sponsor = SendableChapter(title: "Ad", startTime: 200, endTime: 260, category: .sponsor)
        let filler = SendableChapter(title: nil, startTime: 0, endTime: 200, category: .generated)
        XCTAssertNil(ChapterService.mergeIntoAutoChapters([filler, sponsor], of: video), "nothing generated yet")

        ChapterService.cacheAutoChapters(Self.auto, youtubeId: youtubeId)

        let merged = ChapterService.mergeIntoAutoChapters([filler, sponsor], of: video)
        XCTAssertEqual(merged?.map(\.title), ["Intro", "College", "Ad", "College", "Death"])
        XCTAssertEqual(merged?.map(\.startTime), [0, 110, 200, 260, 544])

        let submitted = SendableChapter(title: "By hand", startTime: 0, endTime: 200, category: .chapter)
        XCTAssertNil(ChapterService.mergeIntoAutoChapters([submitted, sponsor], of: video))
        XCTAssertNil(ChapterService.mergeIntoAutoChapters([], of: video))
    }

    @MainActor
    func testEditingMaterializesThem() {
        let video = makeVideo(in: DataProvider.newContext())
        ChapterService.cacheAutoChapters(Self.auto, youtubeId: youtubeId)

        let row = ChapterService.materialize(video.sortedChapterData[1], of: video)

        XCTAssertEqual(row?.title, "College")
        XCTAssertEqual(video.chapters?.count, 3)
        row?.isActive = false
        XCTAssertEqual(video.sortedChapterData.filter { !$0.isActive }.map(\.title), ["College"])
    }
}

final class ChapterOrderTests: XCTestCase {

    private var youtubeId = ""
    private var created = [Video]()

    override func setUp() {
        super.setUp()
        youtubeId = "chapterOrderTest-\(UUID().uuidString.prefix(8))"
    }

    override func tearDown() {
        ChapterService.invalidateDerivedChapters(youtubeId: youtubeId)
        for video in created where !video.isDeleted {
            guard let context = video.modelContext else { continue }
            for chapter in video.allChapterRows {
                context.delete(chapter)
            }
            context.delete(video)
            try? context.save()
        }
        created.removeAll()
        super.tearDown()
    }

    private func makeVideo(in context: ModelContext) -> Video {
        let video = Video(
            title: "My Video",
            url: nil,
            youtubeId: youtubeId,
            duration: 300,
            videoDescription: "0:00 First\n1:00 Second\n2:00 Third"
        )
        context.insert(video)
        try? context.save()
        created.append(video)
        return video
    }

    // MARK: - inPlaybackOrder

    func testChaptersWithoutAnOrderAreLeftAlone() {
        let chapters: [SendableChapter] = [.init(0, to: 60, "First"), .init(60, to: 120, "Second")]

        XCTAssertEqual(ChapterService.inPlaybackOrder(chapters).map(\.title), ["First", "Second"])
    }

    func testChaptersFollowTheirOrder() {
        let chapters: [SendableChapter] = [
            SendableChapter(title: "First", startTime: 0, order: 2),
            SendableChapter(title: "Second", startTime: 60, order: 0),
            SendableChapter(title: "Third", startTime: 120, order: 1)
        ]

        XCTAssertEqual(
            ChapterService.inPlaybackOrder(chapters).map(\.title),
            ["Second", "Third", "First"]
        )
    }

    /// A chapter that arrived after the reorder has no order of its own.
    func testUnorderedChaptersGoLast() {
        let chapters: [SendableChapter] = [
            SendableChapter(title: "First", startTime: 0, order: 1),
            SendableChapter(title: "Second", startTime: 60),
            SendableChapter(title: "Third", startTime: 120, order: 0)
        ]

        XCTAssertEqual(
            ChapterService.inPlaybackOrder(chapters).map(\.title),
            ["Third", "First", "Second"]
        )
    }

    func testIntroAndOutroStayWhereTheyAre() {
        let chapters: [SendableChapter] = [
            SendableChapter(title: "Intro", startTime: 0, isIntro: true),
            SendableChapter(title: "First", startTime: 30, order: 1),
            SendableChapter(title: "Second", startTime: 60, order: 0),
            SendableChapter(title: "Outro", startTime: 120, isOutro: true)
        ]

        XCTAssertEqual(
            ChapterService.inPlaybackOrder(chapters).map(\.title),
            ["Intro", "Second", "First", "Outro"],
            "the generated chapters cover the ends of the video and can't be moved out of them"
        )
    }

    // MARK: - setChapterOrder

    /// Reordering is an edit like toggling one off: it's what gives a video its rows.
    @MainActor
    func testReorderingMaterializesTheChapters() {
        let context = DataProvider.newContext()
        let video = makeVideo(in: context)

        XCTAssertTrue(video.chapters?.isEmpty ?? true, "the description alone writes no rows")

        var reordered = video.orderedChapterData
        reordered.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        ChapterService.setChapterOrder(reordered, of: video)

        XCTAssertEqual(video.chapters?.count, 3, "the whole set becomes rows, not just the one moved")
        XCTAssertEqual(video.orderedChapterData.map(\.title), ["Third", "First", "Second"])
        XCTAssertEqual(
            video.sortedChapterData.map(\.title), ["First", "Second", "Third"],
            "the timeline itself doesn't move"
        )
        XCTAssertTrue(video.hasCustomChapterOrder)
    }

    @MainActor
    func testReorderingTwiceKeepsOneOrderPerChapter() {
        let context = DataProvider.newContext()
        let video = makeVideo(in: context)

        var reordered = video.orderedChapterData
        reordered.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        ChapterService.setChapterOrder(reordered, of: video)

        reordered = video.orderedChapterData
        reordered.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        ChapterService.setChapterOrder(reordered, of: video)

        XCTAssertEqual(video.orderedChapterData.map(\.title), ["First", "Second", "Third"])
        XCTAssertEqual(
            (video.chapters ?? []).compactMap(\.order).sorted(), [0, 1, 2],
            "every row carries its own slot"
        )
    }

    @MainActor
    func testResettingTheOrderKeepsEverythingElse() {
        let context = DataProvider.newContext()
        let video = makeVideo(in: context)

        var reordered = video.orderedChapterData
        reordered.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        ChapterService.setChapterOrder(reordered, of: video)

        let row = video.sortedChapters.first { $0.title == "Second" }
        row?.isActive = false
        ChapterService.resetChapterOrder(for: video)

        XCTAssertFalse(video.hasCustomChapterOrder)
        XCTAssertEqual(video.orderedChapterData.map(\.title), ["First", "Second", "Third"])
        XCTAssertEqual(video.chapters?.count, 3, "resetting the order doesn't drop the rows")
        XCTAssertEqual(
            video.sortedChapterData.filter { !$0.isActive }.map(\.title), ["Second"],
            "what was toggled off stays off"
        )
    }

    /// Generated chapters replace the set wholesale, so the slots the old ones were dragged into
    /// would land on chapters that have nothing to do with them.
    @MainActor
    func testGeneratingChaptersDropsTheOrder() {
        let context = DataProvider.newContext()
        let video = makeVideo(in: context)

        var reordered = video.orderedChapterData
        reordered.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        ChapterService.setChapterOrder(reordered, of: video)

        ChapterService.insertChapters(
            [.init(0, to: 100, "Intro"), .init(100, to: 200, "Middle"), .init(200, to: 300, "End")],
            for: video
        )

        XCTAssertFalse(video.hasCustomChapterOrder)
        XCTAssertEqual(video.orderedChapterData.map(\.title), ["Intro", "Middle", "End"])
    }

    /// A refresh pairs rows with the incoming chapters by position, so the slot the user dragged a
    /// row into is still that row's slot afterwards.
    @MainActor
    func testARefreshKeepsTheOrder() {
        let context = DataProvider.newContext()
        let video = makeVideo(in: context)

        var reordered = video.orderedChapterData
        reordered.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        ChapterService.setChapterOrder(reordered, of: video)

        ChapterService.reconcileChapters(
            [.init(0, to: 60, "First"), .init(60, to: 120, "Second renamed"), .init(120, to: 300, "Third")],
            for: video
        )

        XCTAssertEqual(video.orderedChapterData.map(\.title), ["Third", "First", "Second renamed"])
    }
}

// swiftlint:enable all
