//
//  FeedRefreshTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

final class FeedRefreshTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: "feeds-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func writeFeed(_ name: String, videoIds: [String]) throws {
        let entries = videoIds.enumerated().map { index, id in
            """
            <entry>
             <yt:videoId>\(id)</yt:videoId>
             <title>Video \(id)</title>
             <link rel="alternate" href="https://www.youtube.com/watch?v=\(id)"/>
             <media:group>
              <media:thumbnail url="file:///nonexistent/\(id).jpg" width="480" height="360"/>
              <media:description>Video \(id)</media:description>
             </media:group>
             <published>2024-08-\(10 + index)T17:00:36+00:00</published>
             <updated>2024-08-\(10 + index)T17:16:10+00:00</updated>
            </entry>
            """
        }
        let feed = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015"
         xmlns:media="http://search.yahoo.com/mrss/"
         xmlns="http://www.w3.org/2005/Atom">
        <title>\(name)</title>
        \(entries.joined(separator: "\n"))
        </feed>
        """
        try Data(feed.utf8).write(to: directory.appending(path: name))
    }

    private func subscribe(to names: [String]) throws -> [String: PersistentIdentifier] {
        let context = DataProvider.newContext()
        let subs = names.map { Subscription(link: directory.appending(path: $0), title: $0) }
        subs.forEach(context.insert)
        try context.save()
        return Dictionary(uniqueKeysWithValues: zip(names, subs.map(\.persistentModelID)))
    }

    private func subscription(_ id: PersistentIdentifier?) throws -> Subscription {
        try XCTUnwrap(DataProvider.newContext().model(for: XCTUnwrap(id)) as? Subscription)
    }

    private func storedVideoIds() throws -> [String] {
        try DataProvider.newContext().fetch(FetchDescriptor<Video>()).map(\.youtubeId).sorted()
    }

    func testOneBrokenFeedDoesNotStopTheOthers() async throws {
        try writeFeed("working", videoIds: ["refreshA", "refreshB"])
        let ids = try subscribe(to: ["working", "broken"])

        let info = try await VideoActor().loadVideos(nil, fetchDurations: false)

        XCTAssertEqual(try storedVideoIds(), ["refreshA", "refreshB"])
        XCTAssertEqual(info.failedYoutubeFeedsCount, 1)
        XCTAssertEqual(info.totalYoutubeFeedsCount, 2)
        XCTAssertEqual(Set(try subscription(ids["working"]).videos?.map(\.youtubeId) ?? []), ["refreshA", "refreshB"])
    }

    func testEveryFeedFailingIsReportedInsteadOfThrown() async throws {
        let ids = try subscribe(to: ["broken1", "broken2"])

        let info = try await VideoActor().loadVideos(nil, fetchDurations: false)

        XCTAssertEqual(info.failedYoutubeFeedsCount, 2)
        XCTAssertEqual(info.totalYoutubeFeedsCount, 2)
        XCTAssertEqual(try subscription(ids["broken1"]).failedFetchCount, 0, "an outage isn't the channel's fault")
        XCTAssertEqual(try storedVideoIds(), [])
    }

    func testASingleFailingFeedIsRecordedAndClearedOnceItLoads() async throws {
        let ids = try subscribe(to: ["flaky"])

        _ = try await VideoActor().loadVideos(nil, fetchDurations: false)
        XCTAssertEqual(try subscription(ids["flaky"]).failedFetchCount, 1)
        XCTAssertNotNil(try subscription(ids["flaky"]).lastFetchErrorMessage)

        try writeFeed("flaky", videoIds: ["refreshC"])
        _ = try await VideoActor().loadVideos(nil, fetchDurations: false, ignoreCache: true)
        XCTAssertEqual(try subscription(ids["flaky"]).failedFetchCount, 0)
        XCTAssertNil(try subscription(ids["flaky"]).lastFetchErrorMessage)
        XCTAssertEqual(try storedVideoIds(), ["refreshC"])
    }

    func testRepeatedRefreshesDoNotDuplicateVideos() async throws {
        let names = (0..<6).map { "channel\($0)" }
        for name in names {
            try writeFeed(name, videoIds: (0..<5).map { "\(name)-\($0)" })
        }
        _ = try subscribe(to: names)

        _ = try await VideoActor().loadVideos(nil, fetchDurations: false)
        _ = try await VideoActor().loadVideos(nil, fetchDurations: false, ignoreCache: true)

        let stored = try storedVideoIds()
        XCTAssertEqual(stored.count, 30)
        XCTAssertEqual(Set(stored).count, 30)
    }
}
