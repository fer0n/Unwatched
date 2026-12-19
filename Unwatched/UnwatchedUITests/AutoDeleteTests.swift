//
//  AutoDeleteTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

final class AutoDeleteTests: XCTestCase {
    private let context = DataProvider.newContext()

    private func daysAgo(_ days: Double) -> Date {
        .now.addingTimeInterval(-days * 24 * 60 * 60)
    }

    @discardableResult
    private func video(_ id: String, created: Double = 100, watched: Double? = nil) -> Video {
        let video = Video(
            title: id,
            url: URL(string: "https://youtu.be/\(id)"),
            youtubeId: id,
            publishedDate: daysAgo(created),
            watchedDate: watched.map(daysAgo),
            createdDate: daysAgo(created)
        )
        context.insert(video)
        return video
    }

    private func remaining() throws -> Set<String> {
        Set(try DataProvider.newContext().fetch(FetchDescriptor<Video>()).map(\.youtubeId))
    }

    private func queue(_ video: Video, order: Int = 100) {
        context.insert(QueueEntry(video: video, order: order))
    }

    func testOldWatchedVideosGoButUsedOnesStay() async throws {
        video("old", watched: 40)
        video("recent", watched: 10)
        video("unwatched")
        video("bookmarked", watched: 40).bookmarkedDate = .now
        queue(video("queued", watched: 40))
        context.insert(InboxEntry(video("inboxed", watched: 40)))
        try context.save()

        await CleanupActor().deleteOldWatchedVideos(olderThan: 30)

        XCTAssertEqual(try remaining(), ["recent", "unwatched", "bookmarked", "queued", "inboxed"])
    }

    func testOldLeftoverVideosGoButUsedOnesStay() async throws {
        video("old", created: 40)
        video("young", created: 10)
        video("watched", created: 40, watched: 40)
        video("bookmarked", created: 40).bookmarkedDate = .now
        video("deferred", created: 40).deferDate = .now.addingTimeInterval(24 * 60 * 60)
        queue(video("queued", created: 40))
        context.insert(InboxEntry(video("inboxed", created: 40)))
        try context.save()

        await CleanupActor().deleteOrphanedVideos(olderThan: 30)

        XCTAssertEqual(try remaining(), ["young", "watched", "bookmarked", "deferred", "queued", "inboxed"])
    }

    func testNewestVideosOfASubscribedChannelStay() async throws {
        let active = Subscription(link: URL(string: "https://example.com/active"), title: "active")
        let archived = Subscription(
            link: URL(string: "https://example.com/archived"),
            title: "archived",
            isArchived: true
        )
        context.insert(active)
        context.insert(archived)
        for index in 0..<17 {
            let kept = video("active\(index)", created: 100 + Double(index), watched: 60)
            kept.subscription = active
            video("archived\(index)", created: 100 + Double(index), watched: 60).subscription = archived
        }
        try context.save()

        await CleanupActor().deleteOldWatchedVideos(olderThan: 30)

        XCTAssertEqual(try remaining(), Set((0..<15).map { "active\($0)" }))
    }

    func testInboxLimitKeepsTheNewestEntries() async throws {
        for index in 0..<5 {
            context.insert(InboxEntry(video("inbox\(index)", created: Double(index))))
        }
        try context.save()

        let removed = await CleanupActor().clearOldInboxEntries(keep: 2)

        XCTAssertEqual(removed, 3)
        let entries = try DataProvider.newContext().fetch(FetchDescriptor<InboxEntry>())
        XCTAssertEqual(Set(entries.compactMap { $0.video?.youtubeId }), ["inbox0", "inbox1"])
        XCTAssertEqual(try remaining().count, 5, "only the entries go, not the videos")
    }

    func testRepairingTheQueueKeepsItsOrder() async throws {
        for (index, order) in [10, 20, 20, 30].enumerated() {
            queue(video("queue\(index)"), order: order)
        }
        try context.save()

        await CleanupActor().repairQueueOrder()

        let entries = try DataProvider.newContext().fetch(
            FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)])
        )
        let ids = entries.compactMap { $0.video?.youtubeId }
        XCTAssertTrue(QueueOrder.isValid(entries.map(\.order)))
        XCTAssertEqual(ids.first, "queue0")
        XCTAssertEqual(ids.last, "queue3")
        XCTAssertEqual(Set(ids).count, 4)
    }
}
