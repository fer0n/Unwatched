//
//  WatchQueueSelectionTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

final class WatchQueueSelectionTests: XCTestCase {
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
    }

    override func tearDownWithError() throws {
        context = nil
        container = nil
    }

    /// One row per size; sizes above 1 are stacks.
    private func queue(_ sizes: [Int]) -> [QueueEntry] {
        var entries = [QueueEntry]()
        for size in sizes {
            let stack = size > 1 ? QueueStack() : nil
            if let stack { context.insert(stack) }
            for _ in 0..<size {
                let entry = QueueEntry(video: nil, order: entries.count)
                context.insert(entry)
                entry.stack = stack
                entries.append(entry)
            }
        }
        return entries
    }

    private func select(_ sizes: [Int], maxRows: Int = 30, maxItems: Int = 50) -> [WatchQueueSelection] {
        WatchQueueSelection.select(from: queue(sizes), maxRows: maxRows, maxItems: maxItems)
    }

    func testLongStackLeavesRoomForTheRestOfTheQueue() {
        let selection = select([100] + Array(repeating: 1, count: 40))
        XCTAssertEqual(selection.count, 30)
        XCTAssertEqual(selection[0].sentCount, 21)
        XCTAssertEqual(selection[0].unsentCount, 79)
        XCTAssertEqual(selection.dropFirst().map(\.sentCount), Array(repeating: 1, count: 29))
    }

    func testStacksShareTheRoomEvenly() {
        XCTAssertEqual(select([10, 1, 10, 2], maxItems: 10).map(\.sentCount), [4, 1, 3, 2])
    }

    func testShortQueueIsSentWhole() {
        let selection = select([3, 1])
        XCTAssertEqual(selection.map(\.sentCount), [3, 1])
        XCTAssertEqual(selection.map(\.unsentCount), [0, 0])
    }

    func testUnsentCountIncludesVideosStillToBeFilledIn() {
        let entries = queue([3])
        let subscription = Subscription(link: nil, title: "Channel")
        context.insert(subscription)
        let stack = entries[0].stack!
        stack.subscription = subscription
        stack.keepReady = 3
        stack.remainingCount = 12
        let selection = WatchQueueSelection.select(from: entries, maxRows: 30, maxItems: 2)
        XCTAssertEqual(selection[0].unsentCount, 13)
    }

    func testEmptyQueue() {
        XCTAssertTrue(select([]).isEmpty)
    }
}
