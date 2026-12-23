//
//  QueueStackWalkTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// MARK: - Turning it off or around, and back

extension QueueStackTests {
    /// Filling onwards from ep1, with ep6 already in the stack.
    private func stackWithAGap() throws -> (stack: QueueStack, show: Subscription) {
        let (stack, show) = try showStack([1, 6])
        try turnOnAutoFill(stack, keepReady: 4)
        stack.fillCursorId = "ep1"
        stack.fillCursorDate = day(1)
        return (stack, show)
    }

    func testTurningTheOrderAroundAndBackStillFillsTheGap() throws {
        let (stack, _) = try stackWithAGap()
        var memory = QueueStackFillMemory()
        for order in [QueueStackOrder.newestFirst, .oldestFirst] {
            memory.change(stack) {
                QueueStackService.setOrder(order, of: stack, modelContext: context)
            }
        }
        try fill(stack, excluding: ["ep1", "ep6"])
        XCTAssertEqual(Set(members(stack)), ["ep1", "ep2", "ep3", "ep6"])
    }

    func testTurningAutoFillOffAndOnCarriesOn() throws {
        let (stack, show) = try stackWithAGap()
        var memory = QueueStackFillMemory()
        memory.change(stack) {
            QueueStackService.stopFilling(stack, modelContext: context)
        }
        XCTAssertNil(stack.subscription)
        XCTAssertTrue(memory.source(context) === show)
        XCTAssertEqual(memory.keepReady, 4)

        memory.change(stack) {
            QueueStackService.startFilling(stack, from: show, keepReady: 4, newestFirst: false)
        }
        try fill(stack, excluding: ["ep1", "ep6"])
        XCTAssertEqual(members(stack), ["ep1", "ep6", "ep2", "ep3"])
    }

    func testAnotherSourceDoesNotGetTheOldCursor() throws {
        let (stack, _) = try stackWithAGap()
        let other = Subscription(link: nil, title: "Other", youtubeChannelId: "other")
        context.insert(other)
        try context.save()
        var memory = QueueStackFillMemory()
        memory.change(stack) {
            QueueStackService.stopFilling(stack, modelContext: context)
        }
        memory.change(stack) {
            QueueStackService.startFilling(stack, from: other, keepReady: 4, newestFirst: false)
        }
        XCTAssertEqual(stack.fillCursorId, "ep6")
    }
}

// MARK: - Where the walk is

extension QueueStackTests {
    func testAForeignVideoDoesNotBecomeTheCursorOfAChannel() throws {
        let (stack, _) = try showStack([1, 2])
        try turnOnAutoFill(stack, keepReady: 4)
        QueueStackService.add([entry("a")], to: stack, modelContext: context)
        context.delete(entry("ep1"))
        context.delete(entry("ep2"))
        try context.save()
        QueueStackService.setFillDirection(newestFirst: true, of: stack)
        XCTAssertEqual(stack.fillCursorId, "ep2")
    }

    func testACursorIsOnlyGivenUpWellPastItsDate() {
        let stack = catchUpStack(.oldestFirst)
        stack.fillCursorDate = day(90)
        XCTAssertFalse(QueueStackFill.isPastCursor(nil, of: stack, now: day(100)))
        XCTAssertFalse(QueueStackFill.isPastCursor(day(80), of: stack, now: day(100)))
        XCTAssertTrue(QueueStackFill.isPastCursor(day(70), of: stack, now: day(100)))
        stack.fillsNewestFirst = true
        XCTAssertFalse(QueueStackFill.isPastCursor(day(70), of: stack, now: day(100)))
    }

    func testFillingMovesTheCursorDateAlong() throws {
        let stack = catchUpStack(.oldestFirst)
        try fill(stack)
        XCTAssertEqual(stack.fillCursorDate, day(2))
    }

    @MainActor
    func testWatchedVideosAreSkippedWhereverTheyBelong() throws {
        let stack = catchUpStack(.oldestFirst)
        let created = try XCTUnwrap(stack.createdDate)
        for (id, watched) in ["before": created - 60, "after": created + 60] {
            let video = Video(title: id, url: nil, youtubeId: id)
            video.watchedDate = watched
            context.insert(video)
        }
        try context.save()
        func excluded() -> Set<String> {
            QueueStackFiller.shared.excludedIds(for: stack, in: ["before", "after", "new"], modelContext: context)
        }
        let queued: Set = ["a", "b", "c", "d", "e"]
        XCTAssertEqual(excluded(), queued.union(["before", "after"]))
        stack.skipWatched = false
        XCTAssertEqual(excluded(), queued.union(["after"]), "not again what was watched from this stack")
    }
}

final class QueueStackSourceTests: XCTestCase {
    private func playlist(filling: Bool) throws -> PersistentIdentifier {
        let context = DataProvider.newContext()
        let playlist = Subscription(link: nil, title: "Playlist", youtubePlaylistId: "PL\(filling)")
        playlist.isArchived = true
        context.insert(playlist)
        if filling {
            context.insert(QueueStack(subscription: playlist, keepReady: 3))
        }
        try context.save()
        return playlist.persistentModelID
    }

    private func subscriptionIds() throws -> [PersistentIdentifier] {
        try DataProvider.newContext().fetch(FetchDescriptor<Subscription>()).map(\.persistentModelID)
    }

    func testUnsubscribingKeepsAPlaylistAStackFillsFrom() async throws {
        let used = try playlist(filling: true)
        let unused = try playlist(filling: false)
        try await SubscriptionActor().deleteSubscriptions([used, unused])
        XCTAssertEqual(try subscriptionIds(), [used])
    }

    func testCleanupKeepsAPlaylistAStackFillsFrom() async throws {
        let used = try playlist(filling: true)
        _ = try playlist(filling: false)
        await CleanupActor().removeEmptySubscriptionsAndSave()
        XCTAssertEqual(try subscriptionIds(), [used])
    }
}

private extension CleanupActor {
    func removeEmptySubscriptionsAndSave() {
        removeEmptySubscriptions()
        try? modelContext.save()
    }
}
