//
//  QueueStackFillTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// MARK: - Filling

extension QueueStackTests {
    func day(_ number: Int) -> Date {
        Date(timeIntervalSince1970: Double(number) * 86400)
    }

    /// Episodes ep1…ep6 of a show, one a day; none of them stored yet.
    private var showCatalogue: [QueueStackFillCandidate] {
        (1...6).map { QueueStackFillCandidate(youtubeId: "ep\($0)", publishedDate: day($0)) }
    }

    func catchUpStack(_ order: QueueStackOrder, keepReady: Int = 2) -> QueueStack {
        let show = Subscription(link: URL(string: "https://example.com/show.xml"), title: "Show", youtubeChannelId: "show")
        context.insert(show)
        let stack = QueueStack(subscription: show, order: order, keepReady: keepReady)
        context.insert(stack)
        return stack
    }

    /// Stores and applies what the plan picked, as the app's filler does.
    func fill(_ stack: QueueStack, excluding: Set<String> = []) throws {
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

    func showStack(_ numbers: [Int]) throws -> (stack: QueueStack, show: Subscription) {
        let show = Subscription(link: URL(string: "https://example.com/show.xml"), title: "Show", isPodcast: true)
        context.insert(show)
        let entries = numbers.enumerated().map { index, number in
            let entry = queue("ep\(number)", order: 1000 + index, published: day(number))
            entry.video?.subscription = show
            return entry
        }
        return (try XCTUnwrap(QueueStackService.createStack(with: entries, modelContext: context)), show)
    }

    func turnOnAutoFill(_ stack: QueueStack, keepReady: Int) throws {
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

// MARK: - Creating an auto-filling stack

extension QueueStackTests {
    @MainActor
    private func autoFillingStack(
        from number: Int,
        _ order: QueueStackOrder = .oldestFirst,
        newestFirst: Bool = false,
        ownVideo: Bool = true
    ) throws -> QueueStack {
        let show = Subscription(link: URL(string: "https://example.com/show.xml"), title: "Show", isPodcast: true)
        show.youtubePlaylistId = ownVideo ? nil : "PLshow"
        context.insert(show)
        let video = Video(title: "ep\(number)", url: nil, youtubeId: "ep\(number)")
        video.publishedDate = day(number)
        context.insert(video)
        if ownVideo {
            video.subscription = show
        }
        try context.save()
        let autoFill = QueueStackAutoFill(
            sourceId: show.persistentModelID, keepReady: 3, skipWatched: false, newestFirstInManualOrder: newestFirst
        )
        VideoService.addToStack(video, .new(.next, order: order, autoFill: autoFill), modelContext: context)
        let stack = try XCTUnwrap(video.queueEntry?.stack)
        XCTAssertTrue(stack.isAutoFilling)
        XCTAssertTrue(stack.subscription === show)
        XCTAssertFalse(stack.skipWatched)
        XCTAssertEqual(stack.keepReady, 3)
        XCTAssertEqual(stack.order, order)
        return stack
    }

    @MainActor
    func testCreatedStackFillsWithNewerVideosFromThatOneOn() throws {
        let stack = try autoFillingStack(from: 2)
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep2", "ep3", "ep4"])
        XCTAssertEqual(stack.pendingCount, 2)
        XCTAssertEqual(ids(), ["a", "ep2", "ep3", "ep4", "b", "c", "d", "e"])
    }

    @MainActor
    func testCreatedStackNewestFirstFillsWithOlderVideos() throws {
        let stack = try autoFillingStack(from: 5, .newestFirst)
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep5", "ep4", "ep3"])
    }

    @MainActor
    func testCreatedStackInManualOrderFillsTheChosenWay() throws {
        let stack = try autoFillingStack(from: 5, .manual, newestFirst: true)
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep5", "ep4", "ep3"])
        XCTAssertEqual(stack.order, .manual)
    }

    @MainActor
    func testCreatedStackFillsFromAVideoOfAnotherSubscription() throws {
        let stack = try autoFillingStack(from: 3, ownVideo: false)
        XCTAssertEqual(stack.fillCursorId, "ep3")
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep3", "ep4", "ep5"])
    }

    @MainActor
    func testReversingAPlaylistStackWalksTheOtherWay() throws {
        let stack = try autoFillingStack(from: 5, ownVideo: false)
        try fill(stack)
        XCTAssertEqual(stack.remainingCount, 0)

        QueueStackService.setOrder(.newestFirst, of: stack, modelContext: context)
        XCTAssertNil(stack.remainingCount)
        stack.keepReady = 4
        try fill(stack)
        XCTAssertEqual(members(stack), ["ep6", "ep5", "ep4", "ep3"])
    }

    @MainActor
    func testCreatingAStackFromThePlayingVideoLeavesItOnTop() throws {
        let show = Subscription(link: nil, title: "Show")
        context.insert(show)
        try context.save()
        let video = try XCTUnwrap(entry("a").video)
        let autoFill = QueueStackAutoFill(sourceId: show.persistentModelID)
        VideoService.addToStack(video, .new(.next, autoFill: autoFill), modelContext: context)
        XCTAssertEqual(ids(), ["a", "b", "c", "d", "e"])
        XCTAssertTrue(video.queueEntry?.stack?.isAutoFilling == true)
    }

    @MainActor
    func testANewReleaseJoiningTheStackDoesNotSkipWhatIsInBetween() throws {
        let stack = try autoFillingStack(from: 1)
        let show = try XCTUnwrap(stack.subscription)
        QueueStackService.setAutoStack(true, for: show, modelContext: context)
        let release = Video(title: "ep6", url: nil, youtubeId: "ep6")
        release.publishedDate = day(6)
        context.insert(release)
        release.subscription = show
        VideoService.insertQueueEntries(at: -1, videos: [release], modelContext: context)
        XCTAssertEqual(members(stack), ["ep1", "ep6"])

        try fill(stack, excluding: ["ep6"])
        XCTAssertEqual(members(stack), ["ep1", "ep6", "ep2"])
        XCTAssertEqual(stack.pendingCount, 3)
    }
}
