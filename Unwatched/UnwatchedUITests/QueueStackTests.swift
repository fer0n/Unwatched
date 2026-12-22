//
//  QueueStackTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

/// A stack's entries always sit next to each other in the queue, whatever moves them.
final class QueueStackTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUpWithError() throws {
        let schema = DataProvider.schema
        container = try ModelContainer(
            for: schema,
            configurations: [
                ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            ]
        )
        context = ModelContext(container)
        for (index, id) in ["a", "b", "c", "d", "e"].enumerated() {
            queue(id, order: (index + 1) * 100, published: Date(timeIntervalSince1970: Double(10 - index) * 1000))
        }
        try context.save()
    }

    override func tearDownWithError() throws {
        context = nil
        container = nil
    }

    @discardableResult
    private func queue(_ youtubeId: String, order: Int, published: Date? = nil) -> QueueEntry {
        let video = Video(title: youtubeId, url: nil, youtubeId: youtubeId)
        video.publishedDate = published
        context.insert(video)
        let entry = QueueEntry(video: video, order: order)
        context.insert(entry)
        video.queueEntry = entry
        return entry
    }

    private func entry(_ youtubeId: String) -> QueueEntry {
        QueueFilter.all.entries(context).first { $0.video?.youtubeId == youtubeId }!
    }

    private func ids() -> [String] {
        QueueFilter.all.entries(context).compactMap(\.video?.youtubeId)
    }

    private func members(_ stack: QueueStack?) -> [String] {
        guard let stack else { return [] }
        return QueueStackService.members(of: stack).compactMap(\.video?.youtubeId)
    }

    private func stackCount() -> Int {
        (try? context.fetchCount(FetchDescriptor<QueueStack>())) ?? -1
    }

    func testCreateGathersEntriesWhereTheTopOneIs() throws {
        let stack = QueueStackService.createStack(with: [entry("d"), entry("b")], modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "d", "c", "e"])
        XCTAssertEqual(members(stack), ["b", "d"])
    }

    func testDropOntoLooseEntryStartsStackWithTargetOnTop() throws {
        let stack = QueueStackService.stack([entry("a")], onto: entry("c"), modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["b", "c", "a", "d", "e"])
        XCTAssertEqual(members(stack), ["c", "a"])
    }

    func testDropOntoStackedEntryJoinsBelowIt() throws {
        let stack = QueueStackService.createStack(with: [entry("b"), entry("c")], modelContext: context)
        QueueStackService.stack([entry("e")], onto: entry("b"), modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "e", "c", "d"])
        XCTAssertEqual(members(stack), ["b", "e", "c"])
        XCTAssertEqual(stackCount(), 1)
    }

    func testRemoveFromMiddleMovesBelowStack() throws {
        let stack = QueueStackService.createStack(with: [entry("a"), entry("b"), entry("c")], modelContext: context)
        QueueStackService.remove(entry("b"), modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "c", "b", "d", "e"])
        XCTAssertEqual(members(stack), ["a", "c"])
    }

    func testRemovingLastEntryDeletesManualStack() throws {
        QueueStackService.createStack(with: [entry("a")], modelContext: context)
        QueueStackService.remove(entry("a"), modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 0)
    }

    func testMovingEntryIntoAnotherStackDeletesTheEmptyOne() throws {
        QueueStackService.createStack(with: [entry("a")], modelContext: context)
        let target = QueueStackService.createStack(with: [entry("c"), entry("d")], modelContext: context)
        QueueStackService.stack([entry("a")], onto: entry("d"), modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 1)
        XCTAssertEqual(members(target), ["c", "d", "a"])
    }

    func testMoveStackKeepsItTogether() throws {
        let stack = QueueStackService.createStack(with: [entry("b"), entry("c")], modelContext: context)
        QueueStackService.move(stack!, to: 3, modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "d", "e", "b", "c"])
    }

    func testDateOrderResortsInPlace() throws {
        // published dates descend a→e, so oldest first reverses them
        let stack = QueueStackService.createStack(with: [entry("b"), entry("c"), entry("d")], modelContext: context)
        QueueStackService.setOrder(.oldestFirst, of: stack!, modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "d", "c", "b", "e"])
        XCTAssertEqual(stack?.order, .oldestFirst)
    }

    func testRepairPullsSplitStackBackTogether() throws {
        let stack = QueueStackService.createStack(with: [entry("a"), entry("b")], modelContext: context)
        try context.save()
        // what a sync merge can leave behind: a stacked entry moved away on another device
        entry("b").order = 450
        try context.save()
        XCTAssertFalse(QueueStackService.isContiguous(QueueStackService.members(of: stack!), in: QueueFilter.all.entries(context)))

        XCTAssertTrue(QueueStackService.repair(modelContext: context))
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e"])
        XCTAssertFalse(QueueStackService.repair(modelContext: context))
    }

    func testPlayingAStackedVideoTakesItsStackToTheTop() throws {
        QueueStackService.createStack(with: [entry("c"), entry("d")], modelContext: context)
        QueueInsertionService.insertQueueEntries(at: 0, videos: [entry("d").video!], modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["d", "c", "a", "b", "e"])
    }

    func testQueueingNextDoesNotSplitAStackOnTop() throws {
        QueueStackService.createStack(with: [entry("a"), entry("b")], modelContext: context)
        let video = Video(title: "new", url: nil, youtubeId: "new")
        context.insert(video)
        QueueInsertionService.insertQueueEntries(at: 1, videos: [video], modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "new", "c", "d", "e"])
    }

    func testDeletingAnEntryLeavesTheStack() throws {
        let stack = QueueStackService.createStack(with: [entry("a"), entry("b")], modelContext: context)
        try context.save()
        context.delete(entry("a"))
        try context.save()
        XCTAssertEqual(members(stack), ["b"])
    }

    func testAddingAnUnqueuedVideoPutsItAtTheStacksBottom() throws {
        let stack = QueueStackService.createStack(with: [entry("b"), entry("c")], modelContext: context)
        let video = Video(title: "new", url: nil, youtubeId: "new")
        context.insert(video)
        context.insert(InboxEntry(video))
        try context.save()
        QueueStackService.add(video, to: stack!, modelContext: context)
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "c", "new", "d", "e"])
        XCTAssertEqual(members(stack), ["b", "c", "new"])
        XCTAssertNil(video.inboxEntry)
    }

    func testQueuedPlaylistBecomesAStackAndTakesItsVideosOutOfOthers() throws {
        let other = try XCTUnwrap(QueueStackService.createStack(with: [entry("b"), entry("c"), entry("d")], modelContext: context))
        let new = Video(title: "new", url: nil, youtubeId: "new")
        context.insert(new)
        let video = try XCTUnwrap(entry("c").video)

        let stack = QueueStackService.queueAsStack([new, video, new], name: "Trip", at: 1, modelContext: context)
        try context.save()

        XCTAssertEqual(ids(), ["a", "new", "c", "b", "d", "e"])
        XCTAssertEqual(members(stack), ["new", "c"])
        XCTAssertEqual(members(other), ["b", "d"])
        XCTAssertEqual(stack?.displayName, "Trip")
    }

    func testPlaylistWithOneVideoIsNoStack() throws {
        let new = Video(title: "new", url: nil, youtubeId: "new")
        context.insert(new)

        XCTAssertNil(QueueStackService.queueAsStack([new], name: "Trip", at: 1, modelContext: context))
        try context.save()

        XCTAssertEqual(ids(), ["a", "new", "b", "c", "d", "e"])
        XCTAssertEqual(stackCount(), 0)
    }

    func testOnlyATypedNameSurvivesNewEntries() throws {
        let stack = try XCTUnwrap(QueueStackService.createStack(with: [entry("a"), entry("b")], modelContext: context))
        stack.name = "Generated"
        QueueStackService.add([entry("c")], to: stack, modelContext: context)
        XCTAssertNil(stack.name)

        stack.rename(to: " Mine ")
        QueueStackService.add([entry("d")], to: stack, modelContext: context)
        XCTAssertEqual(stack.name, "Mine")

        stack.rename(to: "  ")
        XCTAssertNil(stack.name)
        XCTAssertFalse(stack.hasFixedName)
    }

    func testStackGoesByItsChannelsUntilNamed() throws {
        for (id, channel) in ["a": "One", "b": "One", "c": "Two", "d": "Three"] {
            entry(id).video?.channelTitle = channel
        }
        let stack = QueueStackService.createStack(with: [entry("a"), entry("b")], modelContext: context)!
        XCTAssertEqual(stack.displayName, "One")
        QueueStackService.add([entry("c")], to: stack, modelContext: context)
        XCTAssertEqual(stack.displayName, "One, Two")
        stack.name = "Topic"
        XCTAssertEqual(stack.displayName, "Topic")

        QueueStackService.remove(entry("b"), modelContext: context)
        XCTAssertEqual(stack.displayName, "Topic")
        QueueStackService.add([entry("d")], to: stack, modelContext: context)
        XCTAssertEqual(stack.displayName, "One, Two…", "a new entry asks for a new name")
    }

    // MARK: - Auto-fill

    private func day(_ number: Int) -> Date {
        Date(timeIntervalSince1970: Double(number) * 86400)
    }

    /// Episodes ep1…ep6 of a show, one a day; none of them stored yet.
    private var showCatalogue: [QueueStackFillCandidate] {
        (1...6).map { QueueStackFillCandidate(youtubeId: "ep\($0)", publishedDate: day($0)) }
    }

    private func catchUpStack(_ order: QueueStackOrder, keepReady: Int = 2) -> QueueStack {
        let show = Subscription(link: URL(string: "https://example.com/show.xml"), title: "Show", youtubeChannelId: "show")
        context.insert(show)
        let stack = QueueStack(subscription: show, order: order, keepReady: keepReady)
        context.insert(stack)
        return stack
    }

    /// Stores and applies what the plan picked, as the app's filler does.
    private func fill(_ stack: QueueStack, excluding: Set<String> = []) throws {
        let plan = QueueStackFill.plan(showCatalogue, for: stack, excluding: excluding)
        let videos = plan.picked.map { candidate in
            let video = Video(title: candidate.youtubeId, url: nil, youtubeId: candidate.youtubeId)
            video.publishedDate = candidate.publishedDate
            context.insert(video)
            return video
        }
        QueueStackFill.apply(videos, remaining: plan.remaining, complete: true, to: stack, modelContext: context)
        try context.save()
    }

    func testOldestFirstPicksFromTheStartAndSkipsExcluded() throws {
        let stack = catchUpStack(.oldestFirst)
        let plan = QueueStackFill.plan(showCatalogue, for: stack, excluding: ["ep1"])
        XCTAssertEqual(plan.picked.map(\.youtubeId), ["ep2", "ep3"])
        XCTAssertEqual(plan.remaining, 3)
    }

    func testNewestFirstWalksBackFromTheCursor() throws {
        let stack = catchUpStack(.newestFirst)
        stack.fillCursorId = "ep5"
        let plan = QueueStackFill.plan(showCatalogue, for: stack, excluding: [])
        XCTAssertEqual(plan.picked.map(\.youtubeId), ["ep4", "ep3"])
        XCTAssertEqual(plan.remaining, 2)
    }

    func testStartDateIncludesThatDaysVideo() throws {
        let stack = catchUpStack(.oldestFirst)
        stack.fillCursorDate = day(4)
        let plan = QueueStackFill.plan(showCatalogue, for: stack, excluding: [])
        XCTAssertEqual(plan.picked.map(\.youtubeId), ["ep4", "ep5"])
    }

    func testWalkFollowsListOrderNotRoughDates() throws {
        // a channel list's "1 year ago" dates can tie; the list order still holds
        let stack = catchUpStack(.oldestFirst)
        stack.fillCursorId = "x2"
        let catalogue = ["x1", "x2", "x3", "x4"].map { QueueStackFillCandidate(youtubeId: $0, publishedDate: day(1)) }
        XCTAssertEqual(QueueStackFill.plan(catalogue, for: stack, excluding: []).picked.map(\.youtubeId), ["x3", "x4"])
    }

    func testFillGoesBelowTheTopOfTheQueueThenRefillsAtTheStacksBottom() throws {
        let stack = catchUpStack(.oldestFirst)
        try fill(stack)
        XCTAssertEqual(ids(), ["a", "ep1", "ep2", "b", "c", "d", "e"])
        XCTAssertEqual(stack.remainingCount, 4)

        // watching ep1 leaves one; the next fill tops it back up below ep2
        context.delete(entry("ep1"))
        try context.save()
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep2", "ep3"])
        XCTAssertTrue(QueueStackService.isContiguous(QueueStackService.members(of: stack), in: QueueFilter.all.entries(context)))
    }

    func testEmptiedStackCarriesOnFromWhereItLeftOff() throws {
        let stack = catchUpStack(.oldestFirst)
        try fill(stack)
        context.delete(entry("ep1"))
        context.delete(entry("ep2"))
        try context.save()
        XCTAssertEqual(stackCount(), 1, "an auto-filling stack with episodes left survives running empty")

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep3", "ep4"])
    }

    func testFinishedCatchUpIsDeleted() throws {
        let stack = catchUpStack(.oldestFirst, keepReady: 6)
        try fill(stack)
        XCTAssertEqual(stack.remainingCount, 0)
        for number in 1...6 {
            context.delete(entry("ep\(number)"))
        }
        try context.save()
        QueueStackService.deleteIfEmpty(stack, modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 0)
    }

    func testEpisodeLimitLeavesStackedVideosAlone() throws {
        let channel = Subscription(link: URL(string: "https://example.com/c.xml"), title: "C", youtubeChannelId: "c")
        context.insert(channel)
        for id in ["a", "b", "c", "d", "e"] {
            entry(id).video?.subscription = channel
        }
        QueueStackService.createStack(with: [entry("d"), entry("e")], modelContext: context)
        try context.save()

        let over = EpisodeLimitService.videosOverLimit(1, of: channel, exempt: nil, in: context)
        XCTAssertEqual(Set(over.map(\.youtubeId)), ["b", "c"], "a is the newest; d and e are stacked")
    }
}

// MARK: - Auto-fill

extension QueueStackTests {
    private func showStack(_ numbers: [Int]) throws -> (stack: QueueStack, show: Subscription) {
        let show = Subscription(link: URL(string: "https://example.com/show.xml"), title: "Show", isPodcast: true)
        context.insert(show)
        let entries = numbers.enumerated().map { index, number in
            let entry = queue("ep\(number)", order: 1000 + index, published: day(number))
            entry.video?.subscription = show
            return entry
        }
        return (try XCTUnwrap(QueueStackService.createStack(with: entries, modelContext: context)), show)
    }

    private func turnOnAutoFill(_ stack: QueueStack, keepReady: Int) throws {
        let source = try XCTUnwrap(stack.autoFillSource)
        QueueStackService.startFilling(stack, from: source, keepReady: keepReady)
        try context.save()
    }

    func testAutoFillContinuesPastTheFurthestHandPickedVideo() throws {
        let (stack, show) = try showStack([1, 4])
        stack.name = "Generated"
        try turnOnAutoFill(stack, keepReady: 3)
        XCTAssertTrue(stack.isAutoFilling)
        XCTAssertTrue(stack.subscription === show)
        XCTAssertEqual(stack.order, .manual)
        XCTAssertFalse(stack.fillsNewestFirst)
        XCTAssertEqual(stack.displayName, "Show")

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep1", "ep4", "ep5"])
        XCTAssertEqual(stack.pendingCount, 1)
    }

    func testAutoFillTakesItsDirectionFromMyOrderWithoutResorting() throws {
        let (stack, _) = try showStack([5, 3, 4])
        try turnOnAutoFill(stack, keepReady: 4)
        XCTAssertEqual(stack.order, .manual)
        XCTAssertTrue(stack.fillsNewestFirst)
        XCTAssertEqual(members(stack), ["ep5", "ep3", "ep4"])

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep5", "ep3", "ep4", "ep2"])
    }

    func testAutoFillContinuesAfterRunningEmptyBeforeItsFirstFill() throws {
        let (stack, _) = try showStack([3, 4])
        try turnOnAutoFill(stack, keepReady: 2)
        context.delete(entry("ep3"))
        context.delete(entry("ep4"))
        try context.save()

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep5", "ep6"])
    }

    func testTurningTheOrderAroundMovesTheWalkToTheOtherEnd() throws {
        let (stack, _) = try showStack([3, 4])
        try turnOnAutoFill(stack, keepReady: 3)
        QueueStackService.setOrder(.newestFirst, of: stack, modelContext: context)
        XCTAssertEqual(stack.fillCursorId, "ep3")

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep4", "ep3", "ep2"])
    }

    func testAutoFillInMyOrderWalksTheWayItIsSet() throws {
        let (stack, _) = try showStack([3, 4])
        try turnOnAutoFill(stack, keepReady: 3)
        QueueStackService.setFillDirection(newestFirst: true, of: stack)
        XCTAssertEqual(stack.order, .manual)
        XCTAssertEqual(stack.fillCursorId, "ep3")

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep3", "ep4", "ep2"], "fills at the bottom without resorting")
    }

    func testSortingAnAutoFillingStackAndBackToMyOrderKeepsTheWalk() throws {
        let (stack, _) = try showStack([3, 4])
        try turnOnAutoFill(stack, keepReady: 3)
        QueueStackService.setOrder(.newestFirst, of: stack, modelContext: context)
        QueueStackService.setOrder(.manual, of: stack, modelContext: context)
        XCTAssertTrue(stack.fillsNewestFirst)

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep4", "ep3", "ep2"])
    }

    func testTurningAutoFillOffMakesANormalStackThatCanFillAgain() throws {
        let (stack, _) = try showStack([1, 2])
        stack.rename(to: "Trip")
        try turnOnAutoFill(stack, keepReady: 3)
        try fill(stack)

        QueueStackService.stopFilling(stack, modelContext: context)
        try context.save()
        XCTAssertFalse(stack.isAutoFilling)
        XCTAssertNil(stack.subscription)
        XCTAssertNil(stack.fillCursorId)
        XCTAssertNil(stack.fillCursorDate)
        XCTAssertEqual(stack.pendingCount, 0)
        XCTAssertEqual(stack.displayName, "Trip")
        XCTAssertEqual(stack.order, .manual)
        XCTAssertEqual(members(stack), ["ep1", "ep2", "ep3"])
        XCTAssertEqual(QueueStackFill.needed(stack), 0)

        for id in members(stack).dropFirst() {
            context.delete(entry(id))
        }
        try context.save()
        try turnOnAutoFill(stack, keepReady: 2)
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep1", "ep2"])
    }

    func testTurningAutoFillOffKeepsAnUnsortedStackInMyOrder() throws {
        let (stack, _) = try showStack([1, 4, 2])
        try turnOnAutoFill(stack, keepReady: 2)
        XCTAssertEqual(stack.order, .manual)
        QueueStackService.stopFilling(stack, modelContext: context)
        XCTAssertEqual(stack.order, .manual)
        XCTAssertEqual(members(stack), ["ep1", "ep4", "ep2"])
    }

    func testMixedStacksHaveNoAutoFill() throws {
        let (stack, _) = try showStack([1, 2])
        QueueStackService.add([entry("a")], to: stack, modelContext: context)
        XCTAssertNil(stack.autoFillSource)

        let other = Subscription(link: URL(string: "https://example.com/o.xml"), title: "Other", isPodcast: true)
        context.insert(other)
        entry("a").video?.subscription = other
        XCTAssertNil(stack.autoFillSource)

        QueueStackService.remove(entry("a"), modelContext: context)
        XCTAssertNotNil(stack.autoFillSource)
    }

    func testVideoFromAnotherChannelLeavesAutoFillOnUntilTurnedOff() throws {
        let (stack, show) = try showStack([1, 2])
        try turnOnAutoFill(stack, keepReady: 4)
        QueueStackService.add([entry("a")], to: stack, modelContext: context)
        try context.save()
        XCTAssertTrue(stack.autoFillSource === show)

        try fill(stack)
        XCTAssertEqual(members(stack), ["ep1", "ep2", "a", "ep3"])

        QueueStackService.stopFilling(stack, modelContext: context)
        XCTAssertNil(stack.autoFillSource)
    }
}

// MARK: - Clearing

extension QueueStackTests {
    private func clear(_ stack: QueueStack) throws -> QueueStackSnapshot {
        let entries = QueueStackService.members(of: stack)
        let snapshot = QueueStackSnapshot(stack, entries: entries)
        QueueStackService.clear(entries, of: stack, modelContext: context)
        try context.save()
        return snapshot
    }

    private var onlyStack: QueueStack? {
        try? context.fetch(FetchDescriptor<QueueStack>()).first
    }

    func testClearingAStackTakesAllItsVideosAndUndoBringsItBack() throws {
        let stack = try XCTUnwrap(
            QueueStackService.createStack(with: [entry("b"), entry("c"), entry("d")], modelContext: context)
        )
        stack.rename(to: "Trip")
        try context.save()

        let snapshot = try clear(stack)
        XCTAssertEqual(ids(), ["a", "e"])
        XCTAssertEqual(stackCount(), 0)
        XCTAssertTrue(stack.isGone)

        XCTAssertEqual(QueueStackService.restore(snapshot, modelContext: context), 1)
        try context.save()
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e"])
        XCTAssertEqual(stackCount(), 1)
        XCTAssertEqual(members(onlyStack), ["b", "c", "d"])
        XCTAssertEqual(onlyStack?.displayName, "Trip")
    }

    func testClearingAnAutoFillingStackDoesNotRefillAndUndoCarriesOn() throws {
        let (stack, show) = try showStack([1, 2])
        try turnOnAutoFill(stack, keepReady: 3)
        try fill(stack)
        XCTAssertEqual(stack.pendingCount, 3)

        let snapshot = try clear(stack)
        XCTAssertEqual(stackCount(), 0)

        QueueStackService.restore(snapshot, modelContext: context)
        try context.save()
        let restored = try XCTUnwrap(onlyStack)
        XCTAssertTrue(restored.subscription === show)
        XCTAssertEqual(restored.pendingCount, 3)
        context.delete(entry("ep1"))
        try context.save()
        try fill(restored)
        XCTAssertEqual(members(restored), ["ep2", "ep3", "ep4"])
    }

    func testClearingLeavesMembersTheFilterHides() throws {
        let stack = try XCTUnwrap(
            QueueStackService.createStack(with: [entry("b"), entry("c"), entry("d")], modelContext: context)
        )
        try context.save()
        let visible = [entry("b"), entry("d")]
        let snapshot = QueueStackSnapshot(stack, entries: visible)
        QueueStackService.clear(visible, of: stack, modelContext: context)
        try context.save()
        XCTAssertEqual(members(stack), ["c"])

        QueueStackService.restore(snapshot, modelContext: context)
        try context.save()
        XCTAssertEqual(stackCount(), 1)
        XCTAssertEqual(Set(members(stack)), ["b", "c", "d"])
        XCTAssertTrue(QueueStackService.isContiguous(
            QueueStackService.members(of: stack), in: QueueFilter.all.entries(context)
        ))
    }
}

// MARK: - Creating

extension QueueStackTests {
    @MainActor
    func testCreatingAStackPutsTheVideoNextOrLastOnItsOwn() throws {
        let next = try XCTUnwrap(entry("d").video)
        VideoService.addToStack(next, .new(.next), modelContext: context)
        XCTAssertEqual(ids(), ["a", "d", "b", "c", "e"])
        XCTAssertEqual(members(entry("d").stack), ["d"])

        let last = Video(title: "f", url: nil, youtubeId: "f")
        context.insert(last)
        VideoService.addToStack(last, .new(.last), modelContext: context)
        XCTAssertEqual(ids(), ["a", "d", "b", "c", "e", "f"])
        XCTAssertEqual(members(entry("f").stack), ["f"])
        XCTAssertEqual(stackCount(), 2)
    }

    @MainActor
    func testCreatingAStackNextLeavesATopStackWhole() throws {
        let stack = QueueStackService.createStack(with: [entry("a"), entry("b")], modelContext: context)
        let video = try XCTUnwrap(entry("e").video)
        VideoService.addToStack(video, .new(.next), modelContext: context)
        XCTAssertEqual(ids(), ["a", "b", "e", "c", "d"])
        XCTAssertEqual(members(stack), ["a", "b"])
        XCTAssertEqual(members(entry("e").stack), ["e"])
    }
}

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
        let stack = try XCTUnwrap(QueueStackService.autoStack(of: channel))
        XCTAssertTrue(stack.isAutoStack)
        XCTAssertEqual(ids(), ["a", "b", "d", "c", "e"])
        XCTAssertEqual(members(stack), ["b", "d"])
    }

    func testQueueingNextTakesTheStackAlongAndJoinsByDate() throws {
        let channel = try autoStackedChannel()
        try insert(newVideo("x", of: channel, published: 8500), at: 1)
        XCTAssertEqual(ids(), ["a", "b", "x", "d", "c", "e"])
        XCTAssertEqual(members(QueueStackService.autoStack(of: channel)), ["b", "x", "d"])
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
        let stack = try XCTUnwrap(QueueStackService.autoStack(of: channel))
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
        let stack = try XCTUnwrap(QueueStackService.autoStack(of: channel))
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
        XCTAssertNil(QueueStackService.autoStack(of: channel))
        try insert(newVideo("x", of: channel, published: 1000), at: -1, .joinInPlace)
        try insert(newVideo("y", of: channel, published: 2000), at: 1, .joinInPlace)
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e", "x", "y"])
        XCTAssertEqual(members(QueueStackService.autoStack(of: channel)), ["x", "y"])
    }

    func testAVideoTakenOutStaysOutUntilQueuedAgain() throws {
        let channel = try autoStackedChannel()
        QueueStackService.remove(entry("b"), modelContext: context)
        QueueStackService.repair(modelContext: context)
        try context.save()
        XCTAssertNil(entry("b").stack)

        let video = try XCTUnwrap(entry("b").video)
        try insert(video, at: 1)
        XCTAssertTrue(entry("b").stack === QueueStackService.autoStack(of: channel))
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
        let stack = try XCTUnwrap(QueueStackService.autoStack(of: channel))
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
        XCTAssertEqual(members(QueueStackService.autoStack(of: channel)), ["b", "d", "e"])
        XCTAssertEqual(ids(), ["a", "b", "d", "e", "c"])
    }

    func testTurningAutoFillOffKeepsTheAutoStack() throws {
        let channel = try autoStackedChannel()
        let stack = try XCTUnwrap(QueueStackService.autoStack(of: channel))
        QueueStackService.startFilling(stack, from: channel, keepReady: 3)
        QueueStackService.stopFilling(stack, modelContext: context)
        XCTAssertTrue(stack.isAutoStack)
        XCTAssertFalse(stack.isAutoFilling)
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
