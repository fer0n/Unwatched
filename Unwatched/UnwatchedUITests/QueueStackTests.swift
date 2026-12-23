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
    var context: ModelContext!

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
    func queue(_ youtubeId: String, order: Int, published: Date? = nil) -> QueueEntry {
        let video = Video(title: youtubeId, url: nil, youtubeId: youtubeId)
        video.publishedDate = published
        context.insert(video)
        let entry = QueueEntry(video: video, order: order)
        context.insert(entry)
        video.queueEntry = entry
        return entry
    }

    func entry(_ youtubeId: String) -> QueueEntry {
        QueueFilter.all.entries(context).first { $0.video?.youtubeId == youtubeId }!
    }

    func ids() -> [String] {
        QueueFilter.all.entries(context).compactMap(\.video?.youtubeId)
    }

    func members(_ stack: QueueStack?) -> [String] {
        guard let stack else { return [] }
        return QueueStackService.members(of: stack).compactMap(\.video?.youtubeId)
    }

    func stackCount() -> Int {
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
