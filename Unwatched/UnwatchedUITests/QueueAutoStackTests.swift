//
//  QueueAutoStackTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// MARK: - Auto stack

extension QueueStackTests {
    /// b and d of a channel with auto stack on; dates descend a→e.
    private func autoStackedChannel(gathering ids: [String] = ["b", "d"]) throws -> Subscription {
        let channel = Subscription(link: URL(string: "https://example.com/ch.xml"), title: "Channel", youtubeChannelId: "ch")
        context.insert(channel)
        for id in ids {
            entry(id).video?.subscription = channel
        }
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        try context.save()
        return channel
    }

    private func newVideo(_ youtubeId: String, of channel: Subscription, published: TimeInterval) -> Video {
        let video = Video(title: youtubeId, url: nil, youtubeId: youtubeId)
        video.publishedDate = Date(timeIntervalSince1970: published)
        context.insert(video)
        video.subscription = channel
        return video
    }

    private func insert(_ video: Video, at index: Int, _ autoStacking: AutoStacking = .moveStack) throws {
        QueueInsertionService.insertQueueEntries(at: index, videos: [video], autoStacking: autoStacking, modelContext: context)
        try context.save()
    }

    func testTurningAutoStackOnGathersTheChannelsQueuedVideos() throws {
        let channel = try autoStackedChannel()
        let stack = try XCTUnwrap(autoStack(of: channel))
        XCTAssertTrue(stack.isAutoStack)
        XCTAssertEqual(ids(), ["a", "b", "d", "c", "e"])
        XCTAssertEqual(members(stack), ["b", "d"])
    }

    func testQueueingNextTakesTheStackAlongAndJoinsByDate() throws {
        let channel = try autoStackedChannel()
        try insert(newVideo("x", of: channel, published: 8500), at: 1)
        XCTAssertEqual(ids(), ["a", "b", "x", "d", "c", "e"])
        XCTAssertEqual(members(autoStack(of: channel)), ["b", "x", "d"])
        XCTAssertEqual(stackCount(), 1)
    }

    func testQueueingLastTakesTheStackToTheBottom() throws {
        let channel = try autoStackedChannel()
        try insert(newVideo("x", of: channel, published: 6500), at: -1)
        XCTAssertEqual(ids(), ["a", "c", "e", "b", "d", "x"])
    }

    func testANewEpisodeJoinsTheStackWhereItIs() throws {
        let channel = try autoStackedChannel()
        try insert(newVideo("x", of: channel, published: 11000), at: -1, .joinInPlace)
        XCTAssertEqual(ids(), ["a", "x", "b", "d", "c", "e"], "the stack runs newest first, so the newest goes on top")
    }

    func testSeveralNewEpisodesJoinInPlaceTogether() throws {
        let channel = try autoStackedChannel()
        let stack = try XCTUnwrap(autoStack(of: channel))
        QueueStackService.setOrder(.oldestFirst, of: stack, modelContext: context)
        let videos = [newVideo("x", of: channel, published: 11000), newVideo("y", of: channel, published: 10000)]
        QueueInsertionService.insertQueueEntries(at: -1, videos: videos, autoStacking: .joinInPlace, modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "d", "b", "y", "x", "c", "e"])
    }

    func testQueueingNextLeavesTheStackOfThePlayingVideoOnTop() throws {
        let channel = try autoStackedChannel(gathering: ["a", "c"])
        try insert(newVideo("x", of: channel, published: 9500), at: 1)
        XCTAssertEqual(ids(), ["a", "x", "c", "b", "d", "e"])
    }

    func testASortedAutoStackStaysSorted() throws {
        let channel = try autoStackedChannel()
        let stack = try XCTUnwrap(autoStack(of: channel))
        QueueStackService.setOrder(.oldestFirst, of: stack, modelContext: context)
        try insert(newVideo("x", of: channel, published: 8500), at: -1, .joinInPlace)
        XCTAssertEqual(members(stack), ["d", "x", "b"])
    }

    func testPlayingAVideoLeavesItOutOfTheStack() throws {
        let channel = try autoStackedChannel()
        let video = newVideo("x", of: channel, published: 8500)
        try insert(video, at: 0)
        XCTAssertEqual(ids(), ["x", "a", "b", "d", "c", "e"])
        XCTAssertNil(video.queueEntry?.stack)
    }

    func testWithoutAStackTheFirstVideoStartsOneWhereItGoes() throws {
        let channel = try autoStackedChannel(gathering: [])
        XCTAssertNil(autoStack(of: channel))
        try insert(newVideo("x", of: channel, published: 1000), at: -1, .joinInPlace)
        try insert(newVideo("y", of: channel, published: 2000), at: 1, .joinInPlace)
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e", "x", "y"])
        XCTAssertEqual(members(autoStack(of: channel)), ["x", "y"])
    }

    func testAVideoTakenOutStaysOutUntilQueuedAgain() throws {
        let channel = try autoStackedChannel()
        QueueStackService.remove(entry("b"), modelContext: context)
        QueueStackService.repair(modelContext: context)
        try context.save()
        XCTAssertNil(entry("b").stack)

        let video = try XCTUnwrap(entry("b").video)
        try insert(video, at: 1)
        XCTAssertTrue(entry("b").stack === autoStack(of: channel))
        XCTAssertEqual(stackCount(), 1)
    }

    func testOtherChannelsAndStacksMadeOnPurposeAreLeftAlone() throws {
        let channel = try autoStackedChannel()
        let video = newVideo("x", of: channel, published: 8500)
        try insert(video, at: 1, .off)
        XCTAssertNil(video.queueEntry?.stack)

        let loose = try XCTUnwrap(entry("a").video)
        try insert(loose, at: -1)
        XCTAssertNil(entry("a").stack)
    }

    func testTurningAutoStackOffLeavesANormalStack() throws {
        let channel = try autoStackedChannel()
        let stack = try XCTUnwrap(autoStack(of: channel))
        QueueStackService.setAutoStack(false, for: channel, modelContext: context)
        try context.save()
        XCTAssertNil(stack.subscription)
        XCTAssertEqual(members(stack), ["b", "d"])

        try insert(newVideo("x", of: channel, published: 8500), at: 1)
        XCTAssertEqual(members(stack), ["b", "d"])
    }

    func testRepairMergesTwoAutoStacksOfOneChannel() throws {
        let channel = try autoStackedChannel()
        let second = QueueStack(subscription: channel)
        context.insert(second)
        entry("e").video?.subscription = channel
        entry("e").stack = second
        try context.save()
        XCTAssertEqual(stackCount(), 2)

        QueueStackService.repair(modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 1)
        XCTAssertEqual(members(autoStack(of: channel)), ["b", "d", "e"])
        XCTAssertEqual(ids(), ["a", "b", "d", "e", "c"])
    }

    func testTurningAutoFillOffKeepsTheAutoStack() throws {
        let channel = try autoStackedChannel()
        let stack = try XCTUnwrap(autoStack(of: channel))
        QueueStackService.startFilling(stack, from: channel, keepReady: 3)
        QueueStackService.stopFilling(stack, modelContext: context)
        XCTAssertTrue(stack.isAutoStack)
        XCTAssertFalse(stack.isAutoFilling)
    }

    // MARK: - Series of an auto-stacked channel

    /// Queues the channel's videos below a→e, a day apart, without stacking them.
    @discardableResult
    private func queue(_ titles: [String], of channel: Subscription) throws -> [Video] {
        let videos = titles.enumerated().map { index, title in
            newVideo(title, of: channel, published: 1_000_000 + Double(index) * 86400)
        }
        QueueInsertionService.insertQueueEntries(at: -1, videos: videos, autoStacking: .off, modelContext: context)
        try context.save()
        return videos
    }

    private func emptyChannel() -> Subscription {
        let channel = Subscription(link: URL(string: "https://example.com/s.xml"), title: "Show", youtubeChannelId: "s")
        context.insert(channel)
        return channel
    }

    private func autoStack(of channel: Subscription) -> QueueStack? {
        (channel.queueStacks ?? []).filter { !$0.isGone }.min {
            (QueueStackService.members(of: $0).first?.order ?? .max) < (QueueStackService.members(of: $1).first?.order ?? .max)
        }
    }

    private func stack(_ youtubeId: String) -> QueueStack? { entry(youtubeId).stack }

    private var nelson: [String] { ["Nelson: Youth (Part 1)", "Nelson: The Nile (Part 2)", "Nelson: Trafalgar (Part 3)"] }
    private var titanic: [String] { ["Titanic: Dawn (Part 1)", "Titanic: Dusk (Part 2)"] }

    func testTurningAutoStackOnGivesEachSeriesItsStack() throws {
        let channel = emptyChannel()
        try queue([nelson[0], titanic[0], "Bonus", nelson[1], titanic[1], "Live"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 3)
        XCTAssertEqual(members(stack(nelson[0])), Array(nelson.prefix(2)))
        XCTAssertEqual(members(stack(titanic[0])), titanic)
        XCTAssertEqual(members(stack("Bonus")), ["Bonus", "Live"])
        XCTAssertEqual(stack(nelson[0])?.displayName, "Nelson")
        XCTAssertEqual(stack("Bonus")?.displayName, "Show")
    }

    func testASecondPartTakesTheFirstOutOfTheChannelsStack() throws {
        let channel = emptyChannel()
        try queue(["Bonus", nelson[0], "Live"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 1)

        try insert(newVideo(nelson[1], of: channel, published: 1_500_000), at: -1, .joinInPlace)
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e", nelson[0], nelson[1], "Bonus", "Live"])
        XCTAssertEqual(members(stack(nelson[1])), Array(nelson.prefix(2)))
        XCTAssertEqual(members(stack("Bonus")), ["Bonus", "Live"])
    }

    func testSplittingAStackLeavesThePlayingVideoOnTop() throws {
        for playing in ["Bonus", nelson[0]] {
            try tearDownWithError()
            try setUpWithError()
            let channel = emptyChannel()
            let others = ["Bonus", nelson[0], "Live"].filter { $0 != playing }
            let videos = try queue([playing] + others, of: channel)
            QueueStackService.setAutoStack(true, for: channel, modelContext: context)
            let stack = try XCTUnwrap(self.stack(playing))
            QueueStackService.move(stack, to: 0, modelContext: context)
            try context.save()
            XCTAssertEqual(ids().first, playing)

            try insert(newVideo(nelson[1], of: channel, published: 1_500_000), at: 1)
            XCTAssertEqual(ids().first, playing)
            XCTAssertEqual(members(self.stack(nelson[1])), Array(nelson.prefix(2)))
            for case let stack? in Set(videos.map { $0.queueEntry?.stack }) {
                XCTAssertTrue(QueueStackService.isContiguous(
                    QueueStackService.members(of: stack), in: QueueFilter.all.entries(context)
                ))
            }
        }
    }

    func testAnUnrelatedVideoStaysOutOfASeriesStack() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)), of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        try insert(newVideo("Bonus", of: channel, published: 1_500_000), at: -1)
        XCTAssertEqual(members(stack("Bonus")), ["Bonus"])
        XCTAssertEqual(members(stack(nelson[0])), Array(nelson.prefix(2)))
    }

    func testAWatchedPartStillCountsForTheSeries() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)), of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        try insert(newVideo("Bonus", of: channel, published: 1_500_000), at: -1)
        context.delete(entry(nelson[0]))
        try context.save()

        try insert(newVideo(nelson[2], of: channel, published: 1_600_000), at: -1, .joinInPlace)
        XCTAssertEqual(members(stack(nelson[2])), Array(nelson.suffix(2)))
        XCTAssertEqual(members(stack("Bonus")), ["Bonus"])
    }

    func testRepairKeepsSeriesStacksAndMergesTheirDuplicates() throws {
        let channel = emptyChannel()
        try queue(nelson + ["Bonus"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let duplicate = QueueStack(name: "Nelson", subscription: channel)
        context.insert(duplicate)
        entry(nelson[2]).stack = duplicate
        try context.save()
        XCTAssertEqual(stackCount(), 3)

        QueueStackService.repair(modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 2)
        XCTAssertEqual(members(stack(nelson[0])), nelson)
        XCTAssertFalse(QueueStackService.repair(modelContext: context))
    }

    func testAnotherVideoDroppedIntoASeriesStackStaysThere() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)) + ["Bonus", "Live"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        QueueStackService.stack([entry("Bonus")], onto: entry(nelson[1]), modelContext: context)
        try context.save()
        QueueStackService.repair(modelContext: context)
        try context.save()
        XCTAssertEqual(members(stack("Bonus")), nelson.prefix(2) + ["Bonus"])
        XCTAssertEqual(members(stack("Live")), ["Live"])
    }

    func testAnOlderPartGoesBelowThePlayingOne() throws {
        let channel = emptyChannel()
        try queue([nelson[1], "Bonus"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        QueueStackService.move(try XCTUnwrap(stack("Bonus")), to: 0, modelContext: context)
        try context.save()

        try insert(newVideo(nelson[0], of: channel, published: 900_000), at: 1)
        XCTAssertEqual(ids(), [nelson[1], nelson[0], "Bonus", "a", "b", "c", "d", "e"])
        XCTAssertEqual(members(stack(nelson[0])), [nelson[1], nelson[0]])
    }

    func testTurningAutoStackOnLeavesAPlayingVideoOnTop() throws {
        let channel = emptyChannel()
        try queue(["Bonus", "Live"], of: channel)
        let stack = try XCTUnwrap(QueueStackService.createStack(
            with: [entry("Bonus"), entry("Live")], modelContext: context
        ))
        entry("a").video?.subscription = channel
        stack.subscription = channel
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e", "Bonus", "Live"])
        XCTAssertEqual(members(stack), ["Bonus", "Live"])
    }

    func testSeveralVideosOfAMixedStackJoinBelowThePlayingOne() throws {
        let channel = emptyChannel()
        try queue(["Bonus", titanic[0]], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let videos = [newVideo("Live", of: channel, published: 1_400_000),
                      newVideo(titanic[1], of: channel, published: 1_500_000)]
        QueueInsertionService.insertQueueEntries(
            at: -1, videos: videos, autoStacking: .joinInPlace, modelContext: context
        )
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e"] + titanic + ["Bonus", "Live"])
    }

    func testRepairLeavesStacksItCannotRecognize() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)) + ["Bonus"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let synced = QueueStack(name: "Titanic", subscription: channel)
        context.insert(synced)
        let video = try XCTUnwrap(entry(nelson[0]).video)
        context.delete(entry(nelson[0]))
        context.delete(video)
        try context.save()

        QueueStackService.repair(modelContext: context)
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(stackCount(), 3)
        XCTAssertEqual(members(stack(nelson[1])), [nelson[1]])
    }

    func testARenamedSeriesStackIsStillTheSeries() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)) + ["Bonus", "Live"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let stack = try XCTUnwrap(self.stack(nelson[0]))
        stack.rename(to: "Admiral")
        QueueStackService.stack([entry("Bonus")], onto: entry(nelson[1]), modelContext: context)
        QueueStackService.repair(modelContext: context)
        try insert(newVideo(nelson[2], of: channel, published: 1_500_000), at: -1)
        XCTAssertTrue(self.stack(nelson[2]) === stack)
        XCTAssertEqual(stack.name, "Admiral")
        XCTAssertEqual(members(self.stack("Live")), ["Live"])
    }

    func testTurningAutoStackOffAndOnKeepsTheSeriesStacks() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)) + ["Bonus"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let stack = try XCTUnwrap(self.stack(nelson[0]))
        QueueStackService.setAutoStack(false, for: channel, modelContext: context)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        XCTAssertTrue(stack.isAutoStack)
        try insert(newVideo(nelson[2], of: channel, published: 1_500_000), at: -1)
        XCTAssertEqual(members(stack), nelson)
    }

    func testAPartJoinsTheSeriesStackMadeByHand() throws {
        let channel = emptyChannel()
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let videos = try queue(Array(nelson.prefix(2)), of: channel)
        let stack = QueueStackService.queueAsStack(videos, name: nil, at: -1, modelContext: context)
        try insert(newVideo(nelson[2], of: channel, published: 1_500_000), at: -1, .joinInPlace)
        XCTAssertEqual(members(stack), nelson)
    }

    func testWhatASplitLeavesIsNamedAfterItsSeries() throws {
        let channel = emptyChannel()
        let parts = Array(nelson.prefix(2)) + titanic
        try queue(parts + ["Bonus"], of: channel)
        let mixed = try XCTUnwrap(QueueStackService.createStack(with: parts.map(entry), modelContext: context))
        mixed.subscription = channel
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        QueueStackService.repair(modelContext: context)
        XCTAssertEqual(members(stack(nelson[0])), Array(nelson.prefix(2)))
        XCTAssertEqual(members(stack(titanic[0])), titanic)
        XCTAssertEqual(stack(titanic[0])?.name, "Titanic")
        XCTAssertEqual(members(stack("Bonus")), ["Bonus"])
    }

    func testASeriesStackGetsItsNameBack() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)) + ["Bonus"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let stack = try XCTUnwrap(self.stack(nelson[0]))

        QueueStackService.startFilling(stack, from: channel, keepReady: 3)
        QueueStackService.stopFilling(stack, modelContext: context)
        XCTAssertEqual(stack.name, "Nelson")

        stack.rename(to: "Admiral")
        stack.rename(to: "")
        QueueStackService.nameSeriesStack(stack, modelContext: context)
        XCTAssertEqual(stack.name, "Nelson")
        XCTAssertFalse(stack.hasFixedName)

        QueueStackService.repair(modelContext: context)
        XCTAssertEqual(members(stack), Array(nelson.prefix(2)))
    }

    func testAutoFillLeavesTheOtherSeriesStacks() throws {
        let channel = emptyChannel()
        try queue(Array(nelson.prefix(2)) + titanic + ["Bonus"], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        QueueStackService.startFilling(try XCTUnwrap(stack(titanic[0])), from: channel, keepReady: 3)
        QueueStackService.repair(modelContext: context)
        XCTAssertEqual(members(stack(nelson[0])), Array(nelson.prefix(2)))
    }

    func testAnAutoFillingChannelKeepsOneStack() throws {
        let channel = emptyChannel()
        try queue(["Bonus", nelson[0]], of: channel)
        QueueStackService.setAutoStack(true, for: channel, modelContext: context)
        let stack = try XCTUnwrap(self.stack("Bonus"))
        QueueStackService.startFilling(stack, from: channel, keepReady: 3)
        try insert(newVideo(nelson[1], of: channel, published: 1_500_000), at: -1)
        XCTAssertEqual(stackCount(), 1)
        XCTAssertEqual(members(stack).count, 3)
    }

    // MARK: - Series in titles

    @MainActor func testSeriesNameIsWhatTitlesShare() {
        func name(_ titles: String...) -> String? { QueueStackNamer.seriesName(in: titles) }
        XCTAssertEqual(name("427. Titanic: The Tragedy Begins (Part 1)", "428. Titanic: Kings of the World (Part 2)"),
                       "Titanic")
        XCTAssertEqual(name("Part One: Adolf Eichmann", "Part Two: Adolf Eichmann"), "Adolf Eichmann")
        XCTAssertEqual(name("Episode 693: King Leopold II Part III - A Monopoly",
                            "Episode 694: King Leopold II Part IV - One"),
                       "King Leopold II")
        XCTAssertEqual(name("Show 71 - Mania for Subjugation", "Show 72 - Mania for Subjugation II"),
                       "Mania for Subjugation")
        XCTAssertEqual(name("Kleopatra (1/3) - Jugendjahre", "Kleopatra (2/3) – Königin"), "Kleopatra")
        XCTAssertEqual(name("The Castle | Let's Play Zelda #4", "The Desert | Let's Play Zelda #5"),
                       "Let's Play Zelda")
        XCTAssertEqual(name("The Fall of the Aztecs: Cortés (Part 1)", "The Fall of the Aztecs: Gold (Part 2)"),
                       "The Fall of the Aztecs")
        XCTAssertEqual(name("The Assassination of Martin Luther King, Jr. | Memphis | 1",
                            "The Assassination of Martin Luther King, Jr. | Manhunt | 2"),
                       "The Assassination of Martin Luther King, Jr")
        for (first, second) in [("Episode 1/3", "Episode 2/3"), ("Episode 1 of 3", "Episode 2 of 3"),
                                ("Chapter 1/3", "Chapter 2/3"), ("Part 1/3", "Part 2/3")] {
            XCTAssertEqual(name("Agentic Coding (\(first))", "Agentic Coding (\(second))"), "Agentic Coding", first)
        }
        XCTAssertNil(name("The War in Vietnam", "The War of the Roses"))
        XCTAssertNil(name("Dr. Phil", "Dr. Bob"))
        XCTAssertNil(name("The Nazis' Road to War (Part 2)", "The Nazis: Triumph (Part 3)"))
    }

    private func series(_ releases: [(day: Double, title: String)]) -> [[String]] {
        let start = Date(timeIntervalSince1970: 0)
        // newest first, like the lists
        let releases = releases.sorted { $0.day > $1.day }.map {
            SeriesFinder.Release(id: $0.title, title: $0.title, date: start.addingTimeInterval($0.day * 86400))
        }
        return SeriesFinder().series(in: releases).map(\.ids)
    }

    func testSeriesByName() {
        // up to the gap
        let crisis = ["Cuban Missile Crisis | Too Close | 1", "Cuban Missile Crisis | Exposed | 2"]
        XCTAssertEqual(
            series([(0, crisis[0]), (7, crisis[1]), (9, "Bonus"), (21, "Cuban Missile Crisis | Aftermath | 4")]),
            [crisis]
        )
        XCTAssertEqual(
            series([(0, "Twilight of the Aesir"), (30, "Twilight of the Aesir II")]),
            [["Twilight of the Aesir", "Twilight of the Aesir II"]]
        )
        // two at once
        XCTAssertEqual(
            Set(series([(0, "Nelson: Youth (Part 1)"), (1, "Titanic: Dawn (Part 1)"),
                        (2, "Nelson: The Nile (Part 2)"), (3, "Titanic: Dusk (Part 2)")])),
            [["Nelson: Youth (Part 1)", "Nelson: The Nile (Part 2)"],
             ["Titanic: Dawn (Part 1)", "Titanic: Dusk (Part 2)"]]
        )
        // a year isn't a total
        XCTAssertEqual(series([(0, "Anna Smith | Folge 5/2024"), (7, "Bob Jones | Folge 6/2024")]), [])
        // a year later
        XCTAssertEqual(series([(0, "Nelson: The Nile (Part 5)"), (400, "Nelson: Trafalgar (Part 6)")]), [])
        // a label that's on everything
        XCTAssertEqual(series((1...12).map { (Double($0), "Encore: Topic \($0)a | \($0)") }), [])
    }

    func testShowNameWithEpisodeNumberIsNoSeries() {
        let releases = (1...2000).map { (Double($0), "Joe Rogan Experience #\($0) - Guest \($0)a") }
        let start = Date()
        XCTAssertEqual(series(releases), [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testSeriesByNumber() {
        let troubles = ["Murder in Belfast (Part 1)", "The Hunger Strikes (Part 2)", "Good Friday (Part 3)"]
        XCTAssertEqual(series([(0, troubles[0]), (7, troubles[1]), (14, troubles[2])]), [troubles])
        XCTAssertEqual(series([(0, "Part 1"), (7, "Part 2")]), [["Part 1", "Part 2"]])
        // too late, too early, or two that could be it
        XCTAssertEqual(series([(0, troubles[0]), (60, troubles[1])]), [])
        XCTAssertEqual(series([(7, troubles[0]), (0, troubles[1])]), [])
        XCTAssertEqual(series([(0, troubles[0]), (7, troubles[1]), (8, "Trafalgar (Part 2)")]), [])
        // belongs to another series
        XCTAssertEqual(
            series([(0, troubles[0]), (1, "Nelson: Youth (Part 1)"), (7, "Nelson: The Nile (Part 2)")]),
            [["Nelson: Youth (Part 1)", "Nelson: The Nile (Part 2)"]]
        )
        // right after another series
        let grail = ["Raiders of the Lost Ark (Part 1)", "The Holy Grail (Part 2)"]
        XCTAssertEqual(
            Set(series([(-7, grail[0]), (-4, grail[1]), (0, troubles[0]), (3, troubles[1]), (7, troubles[2])])),
            [grail, troubles]
        )
        // two at once, so either could be the next one
        XCTAssertEqual(
            series([(0, grail[0]), (1, troubles[0]), (2, grail[1]), (3, troubles[1])]),
            []
        )
        // numbers that may not be a part's
        XCTAssertEqual(series([(0, "Murder on Route 1"), (7, "Apollo 2")]), [])
    }
}
