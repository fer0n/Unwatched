//
//  BackupRestorerTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// swiftlint:disable all
class BackupRestorerTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_700_006_400)

    override func setUp() async throws {
        await CleanupService.deleteEverything()
    }

    override func tearDown() async throws {
        await CleanupService.deleteEverything()
    }

    @discardableResult
    private func makeVideo(_ id: String, in sub: Subscription? = nil, _ context: ModelContext) -> Video {
        let video = Video(
            title: id,
            url: URL(string: "https://www.youtube.com/watch?v=\(id)"),
            youtubeId: id,
            publishedDate: .now
        )
        context.insert(video)
        video.subscription = sub
        return video
    }

    @discardableResult
    private func queue(_ video: Video, _ order: Int, _ context: ModelContext) -> QueueEntry {
        let entry = QueueEntry(video: video, order: order)
        context.insert(entry)
        video.queueEntry = entry
        return entry
    }

    private func addToInbox(_ video: Video, _ context: ModelContext) {
        let entry = InboxEntry(video)
        context.insert(entry)
        video.inboxEntry = entry
    }

    /// Two channels, one video each in the queue, the inbox and the history, a tag and a day of statistics.
    private func makeLibrary() throws {
        let context = DataProvider.newContext()
        let sub = Subscription(link: URL(string: "https://example.com/a"), title: "A", youtubeChannelId: "channelA")
        let other = Subscription(link: URL(string: "https://example.com/b"), title: "B", youtubeChannelId: "channelB")
        context.insert(sub)
        context.insert(other)
        queue(makeVideo("queued1", in: sub, context), 0, context)
        queue(makeVideo("queued2", in: other, context), 10, context)
        addToInbox(makeVideo("inbox", in: sub, context), context)
        let watched = makeVideo("watched", in: sub, context)
        watched.watchedDate = day
        watched.elapsedSeconds = 90
        watched.bookmarkedDate = day
        let tag = Tag(name: "Tag", order: 1)
        context.insert(tag)
        tag.subscriptions = [sub]
        tag.videos = [watched]
        context.insert(WatchTimeEntry(date: day, channelId: "channelA", watchTime: 60, channelName: "A", finishedCount: 1))
        try context.save()
    }

    private func makeBackup() throws -> UnwatchedBackup {
        try UserDataService.decodeBackup(UserDataService.exportUserData())
    }

    /// - Returns: whether anything was written
    @discardableResult
    private func restore(_ backup: UnwatchedBackup, mode: BackupRestorer.Mode = .replaceAll) throws -> Bool {
        let context = DataProvider.newContext()
        var didSave = false
        let observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: context, queue: nil
        ) { _ in didSave = true }
        defer { NotificationCenter.default.removeObserver(observer) }
        var restorer = BackupRestorer(context: context, mode: mode)
        try restorer.restore(backup)
        return didSave
    }

    private func video(_ id: String, _ context: ModelContext) throws -> Video? {
        try context.fetch(FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == id })).first
    }

    private func queueIds(_ context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<QueueEntry>(sortBy: [SortDescriptor(\.order)])).compactMap { $0.video?.youtubeId }
    }

    private func inboxIds(_ context: ModelContext) throws -> [String] {
        try context.fetch(FetchDescriptor<InboxEntry>()).compactMap { $0.video?.youtubeId }
    }

    private func rowIds() throws -> Set<PersistentIdentifier> {
        let context = DataProvider.newContext()
        var ids = Set(try context.fetchIdentifiers(FetchDescriptor<Video>()))
        ids.formUnion(try context.fetchIdentifiers(FetchDescriptor<Subscription>()))
        ids.formUnion(try context.fetchIdentifiers(FetchDescriptor<QueueEntry>()))
        ids.formUnion(try context.fetchIdentifiers(FetchDescriptor<InboxEntry>()))
        ids.formUnion(try context.fetchIdentifiers(FetchDescriptor<Tag>()))
        ids.formUnion(try context.fetchIdentifiers(FetchDescriptor<WatchTimeEntry>()))
        return ids
    }

    func testRestoringTheCurrentStateWritesNothing() throws {
        try makeLibrary()
        let backup = try makeBackup()
        XCTAssertFalse(try restore(backup), "every write here is one iCloud has to sync")
    }

    func testRestoreIntoEmptyLibraryThenAgainWritesNothing() async throws {
        try makeLibrary()
        let backup = try makeBackup()
        await CleanupService.deleteEverything()

        XCTAssertTrue(try restore(backup))
        let context = DataProvider.newContext()
        XCTAssertEqual(try queueIds(context), ["queued1", "queued2"])
        XCTAssertEqual(try inboxIds(context), ["inbox"])
        XCTAssertEqual(try video("watched", context)?.watchedDate, day)
        XCTAssertEqual(try video("watched", context)?.subscription?.title, "A")
        let tag = try XCTUnwrap(context.fetch(FetchDescriptor<Tag>()).first)
        XCTAssertEqual(tag.subscriptions?.map(\.title), ["A"])
        XCTAssertEqual(tag.videos?.map(\.youtubeId), ["watched"])
        XCTAssertEqual(try context.fetch(FetchDescriptor<WatchTimeEntry>()).map(\.watchTime), [60])

        XCTAssertFalse(try restore(backup))
    }

    func testRestoreRevertsChangesOnTheSameRows() throws {
        try makeLibrary()
        let backup = try makeBackup()
        let before = try rowIds()

        let context = DataProvider.newContext()
        let watched = try XCTUnwrap(video("watched", context))
        watched.watchedDate = nil
        watched.bookmarkedDate = nil
        watched.elapsedSeconds = 500
        try XCTUnwrap(video("queued1", context)?.queueEntry).order = 20
        let sub = try XCTUnwrap(context.fetch(FetchDescriptor<Subscription>()).first { $0.title == "A" })
        sub.customSpeedSetting = 2
        try XCTUnwrap(context.fetch(FetchDescriptor<Tag>()).first).subscriptions = []
        try XCTUnwrap(context.fetch(FetchDescriptor<WatchTimeEntry>()).first).watchTime = 1000
        try context.save()

        try restore(backup)

        XCTAssertEqual(try rowIds(), before, "rows must be updated, not replaced")
        let after = DataProvider.newContext()
        let restored = try XCTUnwrap(video("watched", after))
        XCTAssertEqual(restored.watchedDate, day)
        XCTAssertEqual(restored.bookmarkedDate, day)
        XCTAssertEqual(restored.elapsedSeconds, 90)
        XCTAssertEqual(try queueIds(after), ["queued1", "queued2"])
        XCTAssertNil(try after.fetch(FetchDescriptor<Subscription>()).first { $0.title == "A" }?.customSpeedSetting)
        XCTAssertEqual(try after.fetch(FetchDescriptor<Tag>()).first?.subscriptions?.map(\.title), ["A"])
        XCTAssertEqual(try after.fetch(FetchDescriptor<WatchTimeEntry>()).map(\.watchTime), [60])
    }

    func testRestoreRemovesWhatTheBackupDoesNotHaveButKeepsStatelessVideos() throws {
        try makeLibrary()
        let backup = try makeBackup()

        let context = DataProvider.newContext()
        let newSub = Subscription(link: URL(string: "https://example.com/c"), title: "C", youtubeChannelId: "channelC")
        context.insert(newSub)
        queue(makeVideo("newQueued", in: newSub, context), 5, context)
        addToInbox(makeVideo("newInbox", context), context)
        makeVideo("newWatched", context).watchedDate = .now
        makeVideo("newStateless", context)
        makeVideo("newStatelessInRemovedSub", in: newSub, context)
        context.insert(Tag(name: "New"))
        context.insert(WatchTimeEntry(date: day, channelId: "channelC", watchTime: 5))
        // back in the inbox and out of the queue since the backup
        let queued = try XCTUnwrap(video("queued2", context))
        context.delete(try XCTUnwrap(queued.queueEntry))
        addToInbox(queued, context)
        try context.save()

        try restore(backup)

        let after = DataProvider.newContext()
        XCTAssertEqual(try queueIds(after), ["queued1", "queued2"])
        XCTAssertEqual(try inboxIds(after), ["inbox"])
        XCTAssertEqual(
            Set(try after.fetch(FetchDescriptor<Video>()).map(\.youtubeId)),
            ["queued1", "queued2", "inbox", "watched", "newStateless"]
        )
        XCTAssertEqual(Set(try after.fetch(FetchDescriptor<Subscription>()).map(\.title)), ["A", "B"])
        XCTAssertEqual(try after.fetch(FetchDescriptor<Tag>()).map(\.name), ["Tag"])
        XCTAssertEqual(try after.fetch(FetchDescriptor<WatchTimeEntry>()).map(\.channelId), ["channelA"])
        XCTAssertFalse(try restore(backup))
    }

    func testRestoreLeavesOneCopyOfDuplicates() throws {
        try makeLibrary()
        let backup = try makeBackup()

        let context = DataProvider.newContext()
        let copy = Subscription(link: URL(string: "https://example.com/a"), title: "A", youtubeChannelId: "channelA")
        context.insert(copy)
        queue(makeVideo("queued1", in: copy, context), 3, context)
        makeVideo("watched", in: copy, context)
        try context.save()

        try restore(backup)

        let after = DataProvider.newContext()
        XCTAssertEqual(try after.fetchCount(FetchDescriptor<Video>()), 4)
        XCTAssertEqual(try after.fetchCount(FetchDescriptor<Subscription>()), 2)
        XCTAssertEqual(try queueIds(after), ["queued1", "queued2"])
        XCTAssertEqual(try video("queued1", after)?.subscription?.title, "A")
    }

    func testRestoreKeepsStacksAndTaggedVideosTheBackupLeftOut() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        // too old to be backed up on its own, but its tag names it
        let old = makeVideo("oldTagged", context)
        old.publishedDate = .distantPast
        let tag = try XCTUnwrap(context.fetch(FetchDescriptor<Tag>()).first)
        tag.videos = (tag.videos ?? []) + [old]
        let stack = QueueStack(name: "Stack")
        context.insert(stack)
        for id in ["queued1", "queued2"] {
            try XCTUnwrap(video(id, context)?.queueEntry).stack = stack
        }
        try context.save()

        let backup = try makeBackup()
        XCTAssertFalse(backup.videos.contains { $0.youtubeId == "oldTagged" })
        XCTAssertFalse(try restore(backup))

        let after = DataProvider.newContext()
        XCTAssertNotNil(try video("oldTagged", after))
        XCTAssertEqual(try after.fetch(FetchDescriptor<QueueStack>()).first?.entries?.count, 2)
    }

    @discardableResult
    private func makeStack(_ name: String, _ ids: [String], _ context: ModelContext) throws -> QueueStack {
        let stack = QueueStack(name: name)
        context.insert(stack)
        for id in ids {
            try XCTUnwrap(video(id, context)?.queueEntry).stack = stack
        }
        return stack
    }

    private func stacks(_ context: ModelContext) throws -> [String: [String]] {
        let stacks = try context.fetch(FetchDescriptor<QueueStack>())
        return Dictionary(uniqueKeysWithValues: stacks.map { stack in
            (stack.name ?? "", QueueStackService.members(of: stack).compactMap { $0.video?.youtubeId })
        })
    }

    func testStacksSurviveDeletingEverything() async throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        let show = Subscription(link: URL(string: "https://example.com/s"), title: "Show", isArchived: true, youtubeChannelId: "show")
        context.insert(show)
        let filling = try makeStack("Filling", [], context)
        filling.subscription = show
        filling.keepReady = 3
        filling.order = .oldestFirst
        filling.fillCursorId = "cursor"
        filling.fillCursorDate = day
        filling.remainingCount = 7
        try makeStack("Stack", ["queued1", "queued2"], context)
        try context.save()
        let backup = try makeBackup()

        await CleanupService.deleteEverything()
        XCTAssertEqual(try stacks(DataProvider.newContext()), [:])
        try restore(backup)

        let after = DataProvider.newContext()
        XCTAssertEqual(try stacks(after), ["Filling": [], "Stack": ["queued1", "queued2"]])
        let restored = try XCTUnwrap(after.fetch(FetchDescriptor<QueueStack>()).first { $0.name == "Filling" })
        XCTAssertEqual(restored.subscription?.title, "Show")
        XCTAssertTrue(restored.isAutoFilling)
        XCTAssertEqual(restored.keepReady, 3)
        XCTAssertEqual(restored.order, .oldestFirst)
        XCTAssertEqual(restored.fillCursorId, "cursor")
        XCTAssertEqual(restored.fillCursorDate, day)
        XCTAssertEqual(restored.remainingCount, 7)
        XCTAssertFalse(try restore(backup))
    }

    func testRestoreRevertsStacks() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        queue(makeVideo("queued3", context), 20, context)
        queue(makeVideo("queued4", context), 30, context)
        let stack = try makeStack("Stack", ["queued1", "queued2"], context)
        try context.save()
        let backup = try makeBackup()
        let id = stack.persistentModelID

        stack.name = "Renamed"
        try XCTUnwrap(video("queued3", context)?.queueEntry).stack = stack
        try makeStack("New", ["queued2", "queued4"], context)
        try context.save()

        try restore(backup)
        let after = DataProvider.newContext()
        XCTAssertEqual(try stacks(after), ["Stack": ["queued1", "queued2"]])
        XCTAssertEqual(try after.fetch(FetchDescriptor<QueueStack>()).first?.persistentModelID, id)
        XCTAssertEqual(try queueIds(after), ["queued1", "queued2", "queued3", "queued4"])
    }

    func testBackupFromBeforeStacksKeepsThem() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        try makeStack("Stack", ["queued1", "queued2"], context)
        try context.save()
        var backup = try makeBackup()
        backup.stacks = nil
        XCTAssertFalse(try restore(backup))
        XCTAssertEqual(try stacks(DataProvider.newContext()), ["Stack": ["queued1", "queued2"]])
    }

    func testAddMissingLeavesExistingStacksAlone() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        let stack = try makeStack("Stack", ["queued1", "queued2"], context)
        try context.save()
        let backup = try makeBackup()
        stack.name = "Renamed"
        try context.save()

        XCTAssertFalse(try restore(backup, mode: .addMissing))
        XCTAssertEqual(try stacks(DataProvider.newContext()), ["Renamed": ["queued1", "queued2"]])
    }

    func testAddMissingLeavesUnstackedVideosAlone() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        let stack = try makeStack("Stack", ["queued1", "queued2"], context)
        try context.save()
        let backup = try makeBackup()
        QueueStackService.dissolve(stack, modelContext: context)
        try context.save()

        XCTAssertFalse(try restore(backup, mode: .addMissing))
        XCTAssertEqual(try stacks(DataProvider.newContext()), [:])
    }

    func testStacksAreMatchedByShowOrVideosWithoutTheDate() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        let filling = try makeStack("Filling", [], context)
        filling.subscription = try XCTUnwrap(context.fetch(FetchDescriptor<Subscription>()).first)
        filling.keepReady = 3
        try makeStack("Stack", ["queued1", "queued2"], context)
        try context.save()
        let ids = Set(try context.fetchIdentifiers(FetchDescriptor<QueueStack>()))
        var backup = try makeBackup()
        backup.stacks = backup.stacks?.map { var stack = $0; stack.createdDate = day; return stack }

        try restore(backup)
        XCTAssertEqual(Set(try DataProvider.newContext().fetchIdentifiers(FetchDescriptor<QueueStack>())), ids)
    }

    func testRestoreRemovesShowOfAStackAddedAfterwards() throws {
        try makeLibrary()
        let backup = try makeBackup()
        let context = DataProvider.newContext()
        let show = Subscription(link: URL(string: "https://example.com/s"), title: "Show", isArchived: true, youtubeChannelId: "show")
        context.insert(show)
        let stack = try makeStack("Filling", [], context)
        stack.subscription = show
        stack.keepReady = 2
        try context.save()

        try restore(backup)
        let after = DataProvider.newContext()
        XCTAssertEqual(try stacks(after), [:])
        XCTAssertFalse(try after.fetch(FetchDescriptor<Subscription>()).contains { $0.title == "Show" })
    }

    func testRestoreKeepsTagsOfPlaylistAndChannelApart() throws {
        let context = DataProvider.newContext()
        let channel = Subscription(link: URL(string: "https://example.com/ch"), title: "Channel", youtubeChannelId: "shared")
        let playlist = Subscription(
            link: URL(string: "https://example.com/pl"), title: "Playlist", youtubeChannelId: "shared", youtubePlaylistId: "list"
        )
        for sub in [channel, playlist] { context.insert(sub) }
        for (name, subs) in [("C", [channel]), ("P", [playlist]), ("Both", [channel, playlist])] {
            let tag = Tag(name: name)
            context.insert(tag)
            tag.subscriptions = subs
        }
        try context.save()

        XCTAssertFalse(try restore(makeBackup()))
    }

    func testRestoreKeepsArchivedShowFillingAStack() throws {
        try makeLibrary()
        let context = DataProvider.newContext()
        let show = Subscription(link: URL(string: "https://example.com/s"), title: "Show", isArchived: true, youtubeChannelId: "show")
        context.insert(show)
        let stack = QueueStack(name: "Filling", keepReady: 2)
        context.insert(stack)
        stack.subscription = show
        try context.save()

        try restore(makeBackup())

        let after = DataProvider.newContext()
        XCTAssertEqual(try after.fetch(FetchDescriptor<QueueStack>()).first?.subscription?.title, "Show")
    }

    func testRestoreThroughTheSharedWriteQueue() async throws {
        try makeLibrary()
        let backup = try makeBackup()
        await CleanupService.deleteEverything()
        let previous = UserDefaults.standard.object(forKey: Const.cleanupPendingSinceRestore)
        defer { UserDefaults.standard.set(previous, forKey: Const.cleanupPendingSinceRestore) }

        try await UserDataService.restoreVideoData(from: backup, mode: .replaceAll)

        XCTAssertEqual(try queueIds(DataProvider.newContext()), ["queued1", "queued2"])
        XCTAssertNotNil(UserDefaults.standard.object(forKey: Const.cleanupPendingSinceRestore) as? Date)
    }

    func testBackupWithoutStatisticsKeepsThem() throws {
        try makeLibrary()
        var backup = try makeBackup()
        backup.channelStatistics = []
        try restore(backup)
        XCTAssertEqual(try DataProvider.newContext().fetchCount(FetchDescriptor<WatchTimeEntry>()), 1)
    }

    func testAddMissingKeepsExistingStateAndAddsTheRest() throws {
        try makeLibrary()
        let backup = try makeBackup()

        let context = DataProvider.newContext()
        try XCTUnwrap(video("watched", context)).elapsedSeconds = 500
        CleanupService.deleteVideo(try XCTUnwrap(video("inbox", context)), context)
        addToInbox(makeVideo("newInbox", context), context)
        // moved since the backup, where it's queued
        let queued = try XCTUnwrap(video("queued2", context))
        context.delete(try XCTUnwrap(queued.queueEntry))
        addToInbox(queued, context)
        try context.save()

        try restore(backup, mode: .addMissing)

        let after = DataProvider.newContext()
        XCTAssertEqual(try video("watched", after)?.elapsedSeconds, 500)
        XCTAssertEqual(Set(try inboxIds(after)), ["inbox", "newInbox", "queued2"])
        XCTAssertEqual(try queueIds(after), ["queued1"])
        XCTAssertEqual(try after.fetchCount(FetchDescriptor<Subscription>()), 2)
    }
}

// swiftlint:enable all
