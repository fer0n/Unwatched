//
//  MigrationTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

/// Cover for the SwiftData migration chain.
///
/// The failure this guards against isn't a crash in one stage, it's the chain failing to resolve
/// at all: a historical `VersionedSchema` whose shape no longer matches what shipped can't be
/// matched to the store's stamped version, so every user still on that version hits a hard
/// failure at launch. `UnwatchedSchemaV1p13` did exactly that — it had no model definitions of
/// its own, so it silently tracked whatever the live models happened to be.
///
/// Each test opens real stores on disk in a temp directory; nothing here touches the app's store.
final class MigrationTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL.temporaryDirectory.appending(path: "migration-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        directory = nil
    }

    // MARK: - Helpers

    private func storeURL(_ name: String = "store") -> URL {
        directory.appending(path: "\(name).sqlite")
    }

    private func container(
        _ version: any VersionedSchema.Type,
        at url: URL
    ) throws -> ModelContainer {
        let schema = Schema(versionedSchema: version)
        return try ModelContainer(
            for: schema,
            configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
        )
    }

    /// Opens `url` the way the app does: current schema, full migration plan, no CloudKit.
    private func migrate(_ url: URL) throws -> ModelContainer {
        try ModelContainer(
            for: DataProvider.schema,
            migrationPlan: UnwatchedMigrationPlan.self,
            configurations: [
                ModelConfiguration(schema: DataProvider.schema, url: url, cloudKitDatabase: .none)
            ]
        )
    }

    /// `name: [propertyName]` for every entity, order-independent so property reordering
    /// (which doesn't change the store) doesn't fail the test.
    private func shape(of version: any VersionedSchema.Type) -> [String: [String]] {
        Dictionary(
            uniqueKeysWithValues: Schema(versionedSchema: version).entities.map {
                ($0.name, $0.properties.map(\.name).sorted())
            }
        )
    }

    // MARK: - Schema shape

    private func assertShapesUnchanged(
        _ schemas: [any VersionedSchema.Type],
        against recorded: [String: [String: [String]]],
        line: UInt = #line
    ) {
        for version in schemas {
            let identifier = "\(Schema(versionedSchema: version).version)"
            guard let expected = recorded[identifier] else {
                XCTFail("No recorded shape for schema \(identifier)", line: line)
                continue
            }
            XCTAssertEqual(shape(of: version), expected, "schema \(identifier) changed shape", line: line)
        }
    }

    /// A historical version's shape is a fact about stores already on disk, so it must never
    /// change once shipped. Anything that edits a legacy schema — including editing a live model
    /// that a legacy schema still points at — fails here.
    func testHistoricSchemaShapesAreUnchanged() {
        assertShapesUnchanged(UnwatchedMigrationPlan.schemas, against: Self.expectedShapes)
    }

    func testHistoricCacheSchemaShapesAreUnchanged() {
        assertShapesUnchanged(CachedImageMigrationPlan.schemas, against: Self.expectedCacheShapes)
    }

    /// The current models and the newest versioned schema are the same thing by definition; if
    /// they drift, new stores are stamped with a version whose shape doesn't describe them.
    func testNewestSchemaMatchesLiveModels() throws {
        let newest = try XCTUnwrap(UnwatchedMigrationPlan.schemas.last)
        let live = Dictionary(
            uniqueKeysWithValues: DataProvider.schema.entities.map {
                ($0.name, $0.properties.map(\.name).sorted())
            }
        )
        XCTAssertEqual(shape(of: newest), live, "newest versioned schema is out of sync with the live models")
    }

    func testVersionsAreOrderedAndUnique() {
        let versions = UnwatchedMigrationPlan.schemas.map { Schema(versionedSchema: $0).version }
        XCTAssertEqual(versions, versions.sorted(), "schemas must be listed oldest first")
        XCTAssertEqual(Set(versions).count, versions.count, "duplicate schema version identifier")
    }

    // MARK: - Chain

    /// The real regression test: a store stamped at any shipped version still opens. Runs the
    /// whole chain from every starting point, which is what an old install actually does.
    func testMigratesFromEveryHistoricVersion() throws {
        for version in UnwatchedMigrationPlan.schemas {
            let identifier = "\(Schema(versionedSchema: version).version)"
            let url = storeURL(identifier)
            try autoreleasepool {
                _ = try container(version, at: url)
            }
            try autoreleasepool {
                let migrated = try migrate(url)
                let context = ModelContext(migrated)
                XCTAssertNoThrow(
                    try context.fetch(FetchDescriptor<Video>()),
                    "store from \(identifier) migrated but is not queryable"
                )
            }
        }
    }

    /// Migrating an already-current store must be a no-op rather than an error.
    func testMigratingCurrentStoreIsIdempotent() throws {
        let url = storeURL()
        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            context.insert(Video(title: "kept", url: nil, youtubeId: "kept-id"))
            try context.save()
        }
        for _ in 0..<2 {
            try autoreleasepool {
                let context = ModelContext(try migrate(url))
                XCTAssertEqual(try context.fetch(FetchDescriptor<Video>()).count, 1)
            }
        }
    }

    // MARK: - Data-carrying stages

    /// V1 -> current with a populated store: the rows themselves have to come through, not just
    /// the schema. V1's `CachedImage` is dropped on purpose by the first stage.
    func testDataSurvivesMigrationFromV1() throws {
        let url = storeURL()
        try autoreleasepool {
            let context = ModelContext(try container(UnwatchedSchemaV1.self, at: url))
            let subscription = UnwatchedSchemaV1.Subscription(
                link: URL(string: "https://youtube.com/feed"),
                title: "Channel",
                youtubeChannelId: "channel-1"
            )
            context.insert(subscription)

            let video = UnwatchedSchemaV1.Video(
                title: "Video",
                url: URL(string: "https://youtu.be/abc"),
                youtubeId: "abc",
                duration: 120
            )
            video.subscription = subscription
            context.insert(video)

            context.insert(UnwatchedSchemaV1.QueueEntry(video: video, order: 0))
            context.insert(UnwatchedSchemaV1.Chapter(title: "Intro", time: 0))
            context.insert(UnwatchedSchemaV1.CachedImage(
                URL(string: "https://img.example/1")!,
                imageData: Data([0x01])
            ))
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let videos = try context.fetch(FetchDescriptor<Video>())
            XCTAssertEqual(videos.count, 1)
            XCTAssertEqual(videos.first?.title, "Video")
            XCTAssertEqual(videos.first?.youtubeId, "abc")
            XCTAssertEqual(videos.first?.duration, 120)
            XCTAssertEqual(videos.first?.subscription?.title, "Channel")

            XCTAssertEqual(try context.fetch(FetchDescriptor<Subscription>()).count, 1)
            XCTAssertEqual(try context.fetch(FetchDescriptor<QueueEntry>()).count, 1)
            XCTAssertEqual(try context.fetch(FetchDescriptor<Chapter>()).count, 1)
        }
    }

    /// V1p1 -> V1p2 replaces the `WatchEntry` table with a single `watchedDate`, taken from the
    /// most recent entry. Losing this silently marks watched videos unwatched.
    func testWatchedDateIsCarriedOverFromWatchEntries() throws {
        let url = storeURL()
        let newest = Date(timeIntervalSince1970: 1_700_000_000)
        let older = newest.addingTimeInterval(-86_400)

        try autoreleasepool {
            let context = ModelContext(try container(UnwatchedSchemaV1p1.self, at: url))
            let watched = UnwatchedSchemaV1p1.Video(title: "Watched", url: nil, youtubeId: "watched")
            watched.watched = true
            context.insert(watched)
            context.insert(UnwatchedSchemaV1p1.WatchEntry(video: watched, date: older))
            context.insert(UnwatchedSchemaV1p1.WatchEntry(video: watched, date: newest))

            let unwatched = UnwatchedSchemaV1p1.Video(title: "Unwatched", url: nil, youtubeId: "unwatched")
            context.insert(unwatched)
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let videos = try context.fetch(FetchDescriptor<Video>())
            XCTAssertEqual(videos.count, 2)
            XCTAssertEqual(videos.first { $0.youtubeId == "watched" }?.watchedDate, newest)
            XCTAssertNil(videos.first { $0.youtubeId == "unwatched" }?.watchedDate)
        }
    }

    /// V1p6 -> V1p7 moves `placeVideosIn` onto the `_videoPlacement` raw column. The stage keys
    /// the carried-over values by channel id, so a subscription without one is the edge case.
    func testVideoPlacementIsCarriedOver() throws {
        let url = storeURL()
        try autoreleasepool {
            let context = ModelContext(try container(UnwatchedSchemaV1p6.self, at: url))
            context.insert(UnwatchedSchemaV1p6.Subscription(
                link: nil,
                title: "Queued",
                placeVideosIn: .queueNext,
                youtubeChannelId: "queued-channel"
            ))
            context.insert(UnwatchedSchemaV1p6.Subscription(
                link: nil,
                title: "Inbox",
                placeVideosIn: .inbox,
                youtubeChannelId: "inbox-channel"
            ))
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let subscriptions = try context.fetch(FetchDescriptor<Subscription>())
            XCTAssertEqual(subscriptions.count, 2)
            XCTAssertEqual(
                subscriptions.first { $0.youtubeChannelId == "queued-channel" }?.videoPlacement,
                .queueNext
            )
            XCTAssertEqual(
                subscriptions.first { $0.youtubeChannelId == "inbox-channel" }?.videoPlacement,
                .inbox
            )
        }
    }

    /// V1p14 -> V1p15 adds `Tag`. Existing subscriptions must come through untagged and still be
    /// taggable afterwards.
    func testSubscriptionsAreTaggableAfterMigrationFromV1p14() throws {
        let url = storeURL()
        try autoreleasepool {
            let context = ModelContext(try container(UnwatchedSchemaV1p14.self, at: url))
            context.insert(UnwatchedSchemaV1p14.Subscription(
                link: nil,
                title: "Channel",
                youtubeChannelId: "channel-1"
            ))
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let subscription = try XCTUnwrap(try context.fetch(FetchDescriptor<Subscription>()).first)

            let tag = Tag(name: "Tech", order: 0)
            context.insert(tag)
            tag.setCovers(subscription, true)
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let tag = try XCTUnwrap(try context.fetch(FetchDescriptor<Tag>()).first)
            let subscription = try XCTUnwrap(try context.fetch(FetchDescriptor<Subscription>()).first)
            XCTAssertEqual(tag.name, "Tech")
            XCTAssertEqual(
                (tag.subscriptions ?? []).map(\.youtubeChannelId),
                ["channel-1"],
                "the membership relationship must survive the store"
            )
            XCTAssertTrue(tag.covers(subscription))
        }
    }

    /// V1p14 -> V1p15 also adds the podcast columns to `Video`/`Subscription` and `skipIntroSeconds` to
    /// `Subscription`.
    func testDataSurvivesMigrationFromV1p14() throws {
        let url = storeURL()
        try autoreleasepool {
            let context = ModelContext(try container(UnwatchedSchemaV1p14.self, at: url))
            let subscription = UnwatchedSchemaV1p14.Subscription(
                link: URL(string: "https://youtube.com/feed"),
                title: "Channel",
                youtubeChannelId: "channel-1"
            )
            context.insert(subscription)

            let video = UnwatchedSchemaV1p14.Video(
                title: "Video",
                url: URL(string: "https://youtu.be/abc"),
                youtubeId: "abc",
                duration: 120
            )
            video.subscription = subscription
            context.insert(video)
            context.insert(UnwatchedSchemaV1p14.QueueEntry(video: video, order: 0))
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let video = try XCTUnwrap(try context.fetch(FetchDescriptor<Video>()).first)
            XCTAssertEqual(video.youtubeId, "abc")
            XCTAssertEqual(video.subscription?.title, "Channel")
            XCTAssertNil(video.mediaUrl)
            XCTAssertNil(video.chaptersUrl)
            XCTAssertNil(video.keepIntro)
            XCTAssertEqual(try context.fetch(FetchDescriptor<QueueEntry>()).count, 1)

            let subscription = try XCTUnwrap(try context.fetch(FetchDescriptor<Subscription>()).first)
            XCTAssertNotEqual(subscription.isPodcast, true)
            XCTAssertNil(subscription.skipIntroSeconds)
            XCTAssertEqual(try context.fetch(FetchDescriptor<Tag>()).count, 0)
        }
    }

    /// V1p20 -> V1p21 adds the packed records. What was stored one by one has to stay readable until it is packed.
    func testChaptersAndWatchTimeSurviveMigrationFromV1p20() throws {
        let url = storeURL()
        let day = Date(timeIntervalSince1970: 1_780_012_800)
        try autoreleasepool {
            let context = ModelContext(try container(UnwatchedSchemaV1p20.self, at: url))
            let video = UnwatchedSchemaV1p20.Video()
            video.youtubeId = "abc"
            context.insert(video)
            for index in 0..<3 {
                let chapter = UnwatchedSchemaV1p20.Chapter()
                chapter.title = "\(index)"
                chapter.startTime = Double(index) * 60
                chapter.isActive = index != 1
                context.insert(chapter)
                chapter.mergedChapterVideo = video
            }
            let entry = UnwatchedSchemaV1p20.WatchTimeEntry()
            entry.date = day
            entry.channelId = "channel"
            entry.watchTime = 60
            entry.finishedCount = 2
            context.insert(entry)
            let stack = UnwatchedSchemaV1p20.QueueStack()
            stack.name = "Stack"
            context.insert(stack)
            try context.save()
        }

        try autoreleasepool {
            let context = ModelContext(try migrate(url))
            let video = try XCTUnwrap(try context.fetch(FetchDescriptor<Video>()).first)
            XCTAssertEqual(video.sortedChapters.map(\.title), ["0", "1", "2"])
            XCTAssertTrue(video.storeChapters())
            try context.save()
            XCTAssertEqual(try WatchTimeMonth.allEntries(in: context).map(\.finishedCount), [2])
            XCTAssertEqual(try context.fetch(FetchDescriptor<QueueStack>()).map(\.name), ["Stack"])
        }

        try autoreleasepool {
            let video = try XCTUnwrap(ModelContext(try migrate(url)).fetch(FetchDescriptor<Video>()).first)
            XCTAssertEqual(video.chapterSet?.merged.map(\.isActive), [true, false, true])
        }
    }

    // MARK: - Image cache store

    func testCachedImageMigratesFromEveryHistoricVersion() throws {
        for version in CachedImageMigrationPlan.schemas {
            let identifier = "\(Schema(versionedSchema: version).version)"
            let url = storeURL("cache-\(identifier)")
            try autoreleasepool {
                _ = try container(version, at: url)
            }
            try autoreleasepool {
                let schema = Schema(DataProvider.cacheEntries)
                let migrated = try ModelContainer(
                    for: schema,
                    migrationPlan: CachedImageMigrationPlan.self,
                    configurations: [
                        ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
                    ]
                )
                let context = ModelContext(migrated)
                XCTAssertNoThrow(
                    try context.fetch(FetchDescriptor<CachedImage>()),
                    "image cache from \(identifier) migrated but is not queryable"
                )
            }
        }
    }
}

final class DroppedCacheSchemaTests: XCTestCase {
    enum PreTwoCacheSchema: VersionedSchema {
        static let versionIdentifier = Schema.Version(1, 0, 0)
        static var models: [any PersistentModel.Type] { [CachedImage.self] }

        @Model final class CachedImage {
            @Attribute(.unique) var imageUrl: URL?
            @Attribute(.externalStorage) var imageData: Data?
            var createdOn: Date?

            init(_ imageUrl: URL) {
                self.imageUrl = imageUrl
                self.createdOn = .now
            }
        }
    }

    func testPreTwoCacheStoreFailsToOpen() throws {
        let directory = URL.temporaryDirectory.appending(path: "dropped-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "cache.sqlite")

        try autoreleasepool {
            let old = Schema(versionedSchema: PreTwoCacheSchema.self)
            let container = try ModelContainer(
                for: old,
                configurations: [ModelConfiguration(schema: old, url: url, cloudKitDatabase: .none)]
            )
            let context = ModelContext(container)
            context.insert(PreTwoCacheSchema.CachedImage(URL(string: "https://example.com/a.jpg")!))
            try context.save()
        }

        let schema = Schema(DataProvider.cacheEntries)
        XCTAssertThrowsError(
            try ModelContainer(
                for: schema,
                migrationPlan: CachedImageMigrationPlan.self,
                configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
            )
        )
    }
}

final class StoreRecoveryTests: XCTestCase {
    enum UnknownSchema: VersionedSchema {
        static let versionIdentifier = Schema.Version(0, 9, 0)
        static var models: [any PersistentModel.Type] { [Video.self] }

        @Model final class Video {
            var youtubeId: String = ""
            init() {}
        }
    }

    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL.temporaryDirectory.appending(path: "store-recovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
        directory = nil
    }

    private func makeStore(_ version: any VersionedSchema.Type, name: String) throws -> URL {
        let url = directory.appending(path: "\(name).sqlite")
        try autoreleasepool {
            let schema = Schema(versionedSchema: version)
            let container = try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)]
            )
            try ModelContext(container).save()
        }
        return url
    }

    func testUnknownSchemaIsRecoverable() throws {
        let store = try makeStore(UnknownSchema.self, name: "unknown")
        XCTAssertEqual(StoreRecovery.check(store), .unknownSchema)
    }

    func testEveryListedVersionIsKnown() throws {
        for version in UnwatchedMigrationPlan.schemas {
            let identifier = "\(Schema(versionedSchema: version).version)"
            let store = try makeStore(version, name: identifier)
            XCTAssertEqual(StoreRecovery.check(store), .knownSchema, "schema \(identifier)")
        }
    }

    func testCorruptStoreIsLeftAlone() throws {
        let store = directory.appending(path: "corrupt.sqlite")
        try Data("not a database".utf8).write(to: store)
        XCTAssertEqual(StoreRecovery.check(store), .unreadable)
    }

    func testUnreadableStoreIsLeftAlone() throws {
        let store = try makeStore(UnwatchedSchemaV1p19.self, name: "locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: store.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: store.path) }
        XCTAssertEqual(StoreRecovery.check(store), .unreadable)
    }

    func testMissingStoreIsLeftAlone() {
        XCTAssertEqual(StoreRecovery.check(directory.appending(path: "missing.sqlite")), .unreadable)
    }

    func testMoveAsideKeepsTheStoreAndFreesItsPlace() throws {
        let store = try makeStore(UnknownSchema.self, name: "default")
        let other = directory.appending(path: "imageCache.sqlite")
        try Data().write(to: other)

        let movedTo = StoreRecovery.asideFolder(for: store)
        try StoreRecovery.moveAside(store, into: movedTo)

        let fileManager = FileManager.default
        XCTAssertFalse(fileManager.fileExists(atPath: store.path))
        XCTAssertTrue(fileManager.fileExists(atPath: other.path), "only the store's own files move")
        let moved = movedTo.appending(path: store.lastPathComponent)
        XCTAssertEqual(StoreRecovery.check(moved), .unknownSchema, "the moved store is intact")

        let schema = Schema(versionedSchema: UnwatchedSchemaV1p19.self)
        XCTAssertNoThrow(try ModelContainer(
            for: schema,
            migrationPlan: UnwatchedMigrationPlan.self,
            configurations: [ModelConfiguration(schema: schema, url: store, cloudKitDatabase: .none)]
        ), "a fresh store opens in its place")
    }

    private func scratchDefaults() throws -> UserDefaults {
        let name = "StoreRecoveryTests-\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return try XCTUnwrap(UserDefaults(suiteName: name))
    }

    func testRecordWithoutSyncReopensOnboarding() throws {
        let defaults = try scratchDefaults()
        defaults.set(true, forKey: Const.onboardingCompleted)
        defaults.set(true, forKey: Const.onboardingStarted)
        defaults.set(true, forKey: Const.welcomeBackHandled)

        StoreRecovery.record(syncWasOn: false, defaults: defaults)

        XCTAssertFalse(defaults.bool(forKey: Const.onboardingCompleted))
        XCTAssertFalse(defaults.bool(forKey: Const.onboardingStarted))
        XCTAssertFalse(defaults.bool(forKey: Const.welcomeBackHandled))
        XCTAssertEqual(StoreRecovery.takeReport(defaults: defaults), "syncOff")
        XCTAssertNil(StoreRecovery.takeReport(defaults: defaults), "reported once")
    }

    func testRecordWithSyncKeepsOnboardingDone() throws {
        let defaults = try scratchDefaults()
        defaults.set(true, forKey: Const.onboardingCompleted)

        StoreRecovery.record(syncWasOn: true, defaults: defaults)

        XCTAssertTrue(defaults.bool(forKey: Const.onboardingCompleted))
        XCTAssertEqual(StoreRecovery.takeReport(defaults: defaults), "syncOn")
    }

    func testRecordForgetsThatTheOldStoreHadCaughtUp() throws {
        for syncWasOn in [true, false] {
            let defaults = try scratchDefaults()
            defaults.set(true, forKey: Const.syncTotalsCaughtUp)

            StoreRecovery.record(syncWasOn: syncWasOn, defaults: defaults)

            XCTAssertFalse(defaults.bool(forKey: Const.syncTotalsCaughtUp))
        }
    }

    func testDescribeNamesTheUnderlyingErrors() {
        let sqlite = NSError(domain: "NSSQLiteErrorDomain", code: 11)
        let coreData = NSError(domain: NSCocoaErrorDomain, code: 259, userInfo: [NSUnderlyingErrorKey: sqlite])

        let description = StoreRecovery.describe(coreData)

        XCTAssertTrue(description.hasPrefix("NSCocoaErrorDomain 259 > NSSQLiteErrorDomain 11: "), description)
    }

    func testDescribeFindsCocoaErrorsNamedOnlyInTheText() {
        struct Wrapper: Error, CustomStringConvertible {
            var description: String { "Wrapper(Error Domain=NSCocoaErrorDomain Code=257 \"No access\")" }
        }

        XCTAssertTrue(StoreRecovery.describe(Wrapper()).contains(" > NSCocoaErrorDomain 257: "))
    }

    func testFailureIsReportedOnce() throws {
        let defaults = try scratchDefaults()
        let failure = StoreRecovery.Failure(error: "NSCocoaErrorDomain 257: /Users/someone/default.store", store: .unreadable)

        StoreRecovery.recordFailure(failure, outcome: .errorScreen, defaults: defaults)

        let report = try XCTUnwrap(StoreRecovery.takeFailureReport(defaults: defaults))
        XCTAssertEqual(report["store"], "unreadable")
        XCTAssertEqual(report["outcome"], "errorScreen")
        XCTAssertEqual(report["error"], "NSCocoaErrorDomain 257", "no paths leave the device")
        XCTAssertNil(StoreRecovery.takeFailureReport(defaults: defaults))
    }
}
