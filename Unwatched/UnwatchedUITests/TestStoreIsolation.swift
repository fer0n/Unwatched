//
//  TestStoreIsolation.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

@objc(TestStoreIsolation)
final class TestStoreIsolation: NSObject, XCTestObservation {
    override init() {
        super.init()
        XCTestObservationCenter.shared.addTestObserver(self)
    }

    func testCaseWillStart(_ testCase: XCTestCase) {
        MainActor.assumeIsolated {
            DataProvider.mainContext.rollback()
        }
        let rolledBack = DispatchSemaphore(value: 0)
        Task.detached {
            await SharedContextRollback().run()
            rolledBack.signal()
        }
        guard rolledBack.wait(timeout: .now() + 10) == .success else {
            fatalError("the shared write context did not roll back before \(testCase.name)")
        }
        do {
            try wipeStore()
        } catch {
            fatalError("could not empty the store before \(testCase.name): \(error)")
        }
    }
}

private actor SharedContextRollback: SharedContextActor {
    func run() {
        modelContext.rollback()
    }
}

func wipeStore() throws {
    let context = DataProvider.newContext()
    try context.delete(model: QueueEntry.self)
    try context.delete(model: QueueStack.self)
    try context.delete(model: InboxEntry.self)
    try context.delete(model: Chapter.self)
    try context.delete(model: ChapterSet.self)
    try context.delete(model: Video.self)
    try context.delete(model: Subscription.self)
    try context.delete(model: Tag.self)
    try context.delete(model: WatchTimeEntry.self)
    try context.delete(model: WatchTimeMonth.self)
    try context.save()
}

func requireNetworkTests() throws {
    try XCTSkipUnless(
        ProcessInfo.processInfo.environment["NETWORK_TESTS"] == "1",
        "uses live servers: run with TEST_RUNNER_NETWORK_TESTS=1"
    )
}
