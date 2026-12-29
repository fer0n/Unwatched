//
//  ExportableTests.swift
//  UnwatchedUITests
//

import XCTest
import SwiftData
import UnwatchedShared

// swiftlint:disable all
class ExportableTests: XCTestCase {
    private var savedSyncedSettings: [String: Any?] = [:]

    // restored backups write synced settings that outlive the process
    override func setUp() {
        super.setUp()
        savedSyncedSettings = CloudKeyValueStore.shared.snapshot(Const.syncedSettingsDefaults.keys)
    }

    override func tearDown() {
        CloudKeyValueStore.shared.restore(savedSyncedSettings)
        super.tearDown()
    }

    func testLegacyBackup() async {
        let data = (try? TestFixtures.loadFileData(for: "backup-legacy.json"))!
        await CleanupService.deleteEverything()
        UserDataService.importBackup(data)
        let context = DataProvider.newContext()

        // 3 subscriptions
        let fetch = FetchDescriptor<Subscription>()
        let subs = try? context.fetch(fetch)
        XCTAssertEqual(subs?.count, 3, "Expected 3 subscriptions in legacy backup")

        // check sub value

        let sub = subs?.first(where: { $0.title == "Marques Brownlee" })
        XCTAssertNotNil(sub, "Expected Marques Brownlee subscription in legacy backup")
        XCTAssertEqual(sub?.youtubeChannelId, "UCBJycsmduvYEL83R_U4JriQ")
        XCTAssertEqual(sub?.youtubeUserName, "mkbhd")
        XCTAssertEqual(sub?.link?.absoluteString, "https://www.youtube.com/feeds/videos.xml?channel_id=UCBJycsmduvYEL83R_U4JriQ")
        XCTAssertEqual(sub?.title, "Marques Brownlee")
        XCTAssertEqual(sub?.videoPlacement, .queueNext)
        XCTAssertGreaterThan(sub?.videos?.count ?? 0, 0)
        XCTAssertEqual(sub?.isArchived, false)
        XCTAssertEqual(sub?.thumbnailUrl?.absoluteString, "https://yt3.googleusercontent.com/PEwQfVuhh5jO7_NDDufCq349q0W6MgZeYlgeMyW3OSRMxMx9W5yre5Fgbi4Bql56L1cPwoteOA=s900-c-k-c0x00ffffff-no-rj")
    }


    func testBackup() async {
        let context = DataProvider.newContext()

        let videoDesc = """
        My video description

        0:00 Intro
        0:26 AI In A Box
        3:40 It’s Also Bad
        7:07 $200
        9:56 Large Action Model
        14:06 What Are We Doing Here?
        16:42 FUTURE
        """

        // active subscription with videos
        let video1 = Video(title: "Video 1", url: URL(string: "https://example.com/video1"), youtubeId: "video1Id", videoDescription: videoDesc)
        let video2 = Video(title: "Video 2", url: URL(string: "https://example.com/video2"), youtubeId: "video2Id")

        context.insert(video1)
        context.insert(video2)

        let activeSubscriptionWithVideos = Subscription(link: URL(string: "https://example.com/subscription1"), title: "Active Subscription")
        activeSubscriptionWithVideos.videos = [video1, video2]
        context.insert(activeSubscriptionWithVideos)

        // active subscription without videos
        let activeSubscriptionWithoutVideos = Subscription(link: URL(string: "https://example.com/subscription2"), title: "Active Subscription without Videos")
        activeSubscriptionWithoutVideos.videos = []
        activeSubscriptionWithoutVideos.isArchived = false
        context.insert(activeSubscriptionWithoutVideos)

        // inactive subscription with videos
        let inactiveSubscriptionWithVideos = Subscription(link: URL(string: "https://example.com/subscription3"), title: "Inactive Subscription with Videos")
        let video3 = Video(title: "Video 3", url: URL(string: "https://example.com/video3"), youtubeId: "video3Id")
        context.insert(video3)
        inactiveSubscriptionWithVideos.videos = [video3]
        inactiveSubscriptionWithVideos.isArchived = true
        context.insert(inactiveSubscriptionWithVideos)

        // inactive subscription without videos
        let inactiveSubscriptionWithoutVideos = Subscription(link: URL(string: "https://example.com/subscription4"), title: "Inactive Subscription without Videos")
        inactiveSubscriptionWithoutVideos.videos = []
        inactiveSubscriptionWithoutVideos.isArchived = true
        context.insert(inactiveSubscriptionWithoutVideos)

        try? context.save()

        do {
            let data = try UserDataService.exportUserData()
            await CleanupService.deleteEverything()
            UserDataService.importBackup(data)
            let fetch = FetchDescriptor<Subscription>()
            let subs = try? context.fetch(fetch)

            print("subs", subs)

            let newActiveSubscriptionWithVideos = subs?.first(where: { $0.title == activeSubscriptionWithVideos.title })
            let newActiveSubscriptionWithoutVideos = subs?.first(where: { $0.title == activeSubscriptionWithoutVideos.title })
            let newInactiveSubscriptionWithVideos = subs?.first(where: { $0.title == inactiveSubscriptionWithVideos.title })
            let newInactiveSubscriptionWithoutVideos = subs?.first(where: { $0.title == inactiveSubscriptionWithoutVideos.title })

            XCTAssertNotNil(newActiveSubscriptionWithVideos, "Active subscription with videos not found")
            XCTAssertNotNil(newActiveSubscriptionWithoutVideos, "Active subscription without videos not found")
            XCTAssertNotNil(newInactiveSubscriptionWithVideos, "Inactive subscription with videos not found")
            XCTAssertNil(newInactiveSubscriptionWithoutVideos, "Inactive subscription without videos should not be backed up")

        } catch {
            XCTFail("Decoding failed with error: \(error)")
        }
    }

    func testBackupRestoresTags() async {
        let context = DataProvider.newContext()

        let tech = Subscription(link: URL(string: "https://example.com/tech"), title: "Tech Channel", youtubeChannelId: "tech-channel")
        let music = Subscription(link: URL(string: "https://example.com/music"), title: "Music Channel", youtubePlaylistId: "music-playlist")
        let untagged = Subscription(link: URL(string: "https://example.com/untagged"), title: "Untagged Channel", youtubeChannelId: "untagged-channel")
        context.insert(tech)
        context.insert(music)
        context.insert(untagged)

        let video = Video(title: "Video", url: URL(string: "https://example.com/video"), youtubeId: "tagVideoId")
        context.insert(video)
        tech.videos = [video]

        let tag = Tag(name: "Listening", order: 3)
        context.insert(tag)
        tag.setCovers(tech, true)
        tag.setCovers(music, true)

        let rest = Tag(name: "Rest", order: 4, mode: .untagged, podcasts: .hidden)
        context.insert(rest)

        try? context.save()

        do {
            let data = try UserDataService.exportUserData()
            await CleanupService.deleteEverything()
            UserDataService.importBackup(data)

            let tags = try context.fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\Tag.order)]))
            XCTAssertEqual(tags.count, 2)
            XCTAssertEqual(tags.last?.mode, .untagged, "a tag's mode has to survive the round trip")
            XCTAssertEqual(tags.last?.podcasts, .hidden)

            let restored = try XCTUnwrap(tags.first)
            XCTAssertEqual(restored.name, "Listening")
            XCTAssertEqual(restored.mode, .include)
            XCTAssertEqual(restored.order, 3)
            XCTAssertEqual(
                Set((restored.subscriptions ?? []).compactMap(\.subscriptionKey)),
                ["tech-channel", "music-playlist"],
                "membership must be re-linked from the exported keys, a playlist by its playlist id"
            )

            let subs = try context.fetch(FetchDescriptor<Subscription>())
            XCTAssertTrue(restored.covers(subs.first { $0.title == "Tech Channel" }))
            XCTAssertTrue(restored.covers(subs.first { $0.title == "Music Channel" }))
            XCTAssertFalse(restored.covers(subs.first { $0.title == "Untagged Channel" }))
        } catch {
            XCTFail("Decoding failed with error: \(error)")
        }

        await CleanupService.deleteEverything()
    }

    func testTriage() async {
        let oneDay: TimeInterval = 60 * 60 * 24
        let date = Date(timeIntervalSince1970: 0)
        let cutOffDate = Date(timeIntervalSince1970: oneDay)
        let date3 = Date(timeIntervalSince1970: oneDay * 2)

        let repo = VideoActor()
        let sub = TestData.subscription()
        sub.videoPlacement = .defaultPlacement
        sub.mostRecentVideoDate = cutOffDate
        sub.youtubeChannelId = "channelId"

        let context = DataProvider.newContext()
        context.insert(sub)
        try? context.save()

        guard let sendableSub = sub.toExport else {
            XCTFail("No subscription for testing")
            return
        }

        let videos = [
            SendableVideo(
                youtubeId: "vid1Id",
                title: "vid1",
                url: URL(string: "vid1url"),
                publishedDate: date
            ),
            SendableVideo(
                youtubeId: "vid2Id",
                title: "vid2",
                url: URL(string: "vid2url"),
                publishedDate: cutOffDate
            ),
            SendableVideo(
                youtubeId: "vid3Id",
                title: "vid3",
                url: URL(string: "vid3url"),
                publishedDate: date3
            )
        ]

        let placement = DefaultVideoPlacement(videoPlacement: .inbox, hideShorts: false, filterVideoTitleText: "", allowOnMatch: true)
        _ = await repo.handleNewVideos(sendableSub, videos, defaultPlacement: placement)
        try? await repo.modelContext.save()

        // make sure all videos have been added
        let fetchVideos = FetchDescriptor<Video>()
        let allVideos = try? context.fetch(fetchVideos)

        print("allVideos", allVideos)

        let hasVid1 = allVideos?.contains(where: { $0.youtubeId == "vid1Id" })
        let hasVid2 = allVideos?.contains(where: { $0.youtubeId == "vid2Id" })
        let hasVid3 = allVideos?.contains(where: { $0.youtubeId == "vid3Id" })

        XCTAssert(hasVid1 == true, "vid1 not in videos")
        XCTAssert(hasVid2 == true, "vid2 not in videos")
        XCTAssert(hasVid3 == true, "vid3 not in videos")

        // make sure that videos after cutOffDate are not added to inbox
        let fetch = FetchDescriptor<InboxEntry>()
        let entries = try? context.fetch(fetch)

        print("entries", entries)

        let hasEntryVid1 = entries?.contains(where: { $0.video?.youtubeId == "vid1Id" })
        let hasEntryVid2 = entries?.contains(where: { $0.video?.youtubeId == "vid2Id" })
        let hasEntryVid3 = entries?.contains(where: { $0.video?.youtubeId == "vid3Id" })

        XCTAssert(hasEntryVid1 == false, "vid1 not in inbox")
        XCTAssert(hasEntryVid2 == false, "vid2 in inbox")
        XCTAssert(hasEntryVid3 == true, "vid3 not in inbox")

        // sub should have recentVideoDate 3
        let subFetch = FetchDescriptor<Subscription>()
        let subs = try? context.fetch(subFetch)
        let sub3 = subs?.first(where: { $0.youtubeChannelId == "channelId" })

        XCTAssert(sub3?.mostRecentVideoDate == date3, "sub3 mostRecentVideoDate not correct")
    }

    func testHandleNewVideosDoesNotResetMostRecentVideoDateOnEmptyResult() async throws {
        let existingDate = Date(timeIntervalSince1970: 1_700_000_000)

        let repo = VideoActor()
        let sub = TestData.subscription()
        sub.mostRecentVideoDate = existingDate
        sub.youtubeChannelId = "channelId-\(UUID())"

        let context = DataProvider.newContext()
        context.insert(sub)
        try context.save()
        let subId = sub.persistentModelID

        guard let sendableSub = sub.toExport else {
            XCTFail("No subscription for testing")
            return
        }

        let placement = DefaultVideoPlacement(videoPlacement: .inbox, hideShorts: false, filterVideoTitleText: "", allowOnMatch: true)

        // an empty result (failed fetch, or a feed with no entries) must not wipe out a known mostRecentVideoDate
        _ = await repo.handleNewVideos(sendableSub, [], defaultPlacement: placement)
        try await repo.modelContext.save()

        let subFetch = FetchDescriptor<Subscription>(predicate: #Predicate<Subscription> { $0.persistentModelID == subId })
        let subs = try context.fetch(subFetch)
        let updatedSub = subs.first

        XCTAssertEqual(
            updatedSub?.mostRecentVideoDate,
            existingDate,
            "mostRecentVideoDate must not be reset when a fetch returns no videos"
        )
    }

    /// The per-tag flag rides along on `Tag`, but the one slice that isn't a tag keeps its flag in
    /// the synced key-value store, which `getSettings` only reads for registered keys. The store
    /// itself can't be exercised here: writes to it are invisible without an iCloud entitlement.
    func testQuickSwitchSettingsAreBackedUp() {
        XCTAssertNotNil(
            Const.syncedSettingsDefaults[Const.quickSwitchAllVideos],
            "quickSwitchAllVideos is written with @CloudStorage, so a backup skips it unless it is registered"
        )
    }

    func testLiveStreamSettingIsBackedUp() {
        XCTAssertNotNil(Const.syncedSettingsDefaults[Const.defaultLiveStreamSetting])
    }

    func testRemovingLocalSettingsLeavesThemUnset() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: #function))
        defer { defaults.removePersistentDomain(forName: #function) }

        defaults.set(30.0, forKey: Const.doubleTapSeekDuration)
        UserDataService.removeLocalSettings(defaults: defaults)
        XCTAssertNil(defaults.persistentDomain(forName: #function)?[Const.doubleTapSeekDuration])
    }

    func testSettingsBackup() {
        do {
            UserDefaults.standard.register(defaults: Const.settingsDefaults)

            let settingsOppositeDefaults: [String: Any] = [
                // Notifications
                Const.videoAddedToInboxNotification: true,
                Const.videoAddedToQueueNotification: true,
                Const.showNotificationBadge: true,

                // Videos
                Const.defaultVideoPlacement: VideoPlacement.queueNext.rawValue,
                Const.defaultShortsSetting: ShortsSetting.hide.rawValue,
                Const.requireClearConfirmation: false,
                Const.showClearQueueButton: false,
                Const.stackSeries: false,
                Const.mergeSponsorBlockChapters: true,
                Const.useNoCookieUrl: false,
                Const.enableQueueContextMenu: true,

                // Playback
                Const.fullscreenControlsSetting: FullscreenControls.enabled.rawValue,
                Const.menuOnPlay: MenuOnPlay.nothing.rawValue,
                Const.playVideoFullscreen: true,
                Const.returnToQueue: false,
                Const.rotateOnPlay: true,

                // Appearance
                Const.showTabBarBadge: false,
                Const.themeColor: ThemeColor.red.rawValue,
                Const.browserDisplayMode: BrowserDisplayMode.external.rawValue,

                // User Data
                Const.automaticBackups: false,
                Const.includeUnimportantVideosInBackup: true,
                Const.enableIcloudSync: true,
                Const.includeWatchHistoryInBackup: false,
            ]

            // These outlive the process: a leftover `enableIcloudSync` makes every later run build
            // a CloudKit container without the entitlement, killing the runner before any test body.
            let previousValues = settingsOppositeDefaults.keys.reduce(into: [String: Any?]()) {
                $0[$1] = UserDefaults.standard.object(forKey: $1)
            }
            defer {
                for (key, value) in previousValues {
                    if let value {
                        UserDefaults.standard.setValue(value, forKey: key)
                    } else {
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                }
            }

            // set different settings to default value
            for (key, value) in settingsOppositeDefaults {
                UserDefaults.standard.setValue(value, forKey: key)
            }

            let exported = try UserDataService.exportUserData()
            let encoder = JSONEncoder()
            let data = try encoder.encode(exported)

            // set different settings to default value
            for (key, value) in settingsOppositeDefaults {
                UserDefaults.standard.setValue(value, forKey: key)
            }

            UserDataService.importBackup(data)

            // settings set correctly?
            for (key, value) in settingsOppositeDefaults
            where !UserDataService.settingsWithoutControl.contains(key) {
                let currentValue = UserDefaults.standard.value(forKey: key)
                XCTAssertEqualAny(currentValue, value, "\(key), \(value)")
            }

        } catch {
            XCTFail("Failed: \(error)")
            return
        }
    }

    func testSubscription() {
        let customAspectRatio: Double = 16/9
        let sub = TestData.subscription(customAspectRatio: customAspectRatio)
        sub.mostRecentVideoDate = Date()
        sub.shortsSetting = .hide
        sub.liveStreamSetting = .show
        sub.chapterGeneration = false
        let context = DataProvider.newContext()
        context.insert(sub)
        try? context.save()

        let exported = sub.toExport
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(exported) else {
            XCTFail("Failed to encode subscription")
            return
        }

        // import
        let importedData = data
        let decoder = JSONDecoder()
        do {
            let sendableSub = try decoder.decode(SendableSubscription.self, from: importedData)
            let importedSub = sendableSub.toModel

            XCTAssertEqual(importedSub.link, sub.link)
            XCTAssertEqual(importedSub.title, sub.title)
            XCTAssertEqual(importedSub.author, sub.author)
            XCTAssertEqual(importedSub.subscribedDate, sub.subscribedDate)
            XCTAssertEqual(importedSub.videoPlacement, sub.videoPlacement)
            XCTAssertEqual(importedSub.isArchived, sub.isArchived)
            XCTAssertEqual(importedSub.customSpeedSetting, sub.customSpeedSetting)
            XCTAssertEqual(importedSub.shortsSetting, .hide)
            XCTAssertEqual(importedSub.liveStreamSetting, .show)
            XCTAssertEqual(importedSub.chapterGeneration, false)

            XCTAssertEqual(importedSub.customAspectRatio, sub.customAspectRatio)
            XCTAssertEqual(importedSub.customAspectRatio, customAspectRatio)

            XCTAssertEqual(importedSub.mostRecentVideoDate, sub.mostRecentVideoDate)
            XCTAssertEqual(importedSub.youtubeChannelId, sub.youtubeChannelId)
            XCTAssertEqual(importedSub.youtubePlaylistId, sub.youtubePlaylistId)
            XCTAssertEqual(importedSub.youtubeUserName, sub.youtubeUserName)
            XCTAssertEqual(importedSub.thumbnailUrl, sub.thumbnailUrl)

            print("importedSub.mostRecentVideoDate", importedSub.mostRecentVideoDate)

        } catch {
            XCTFail("Decoding failed with error: \(error)")
        }
    }

    func testVideo() {
        let video = Video.getDummy()
        video.isYtShort = true
        video.elapsedSeconds = 100
        video.watchedDate = .now
        video.duration = 200
        video.bookmarkedDate = Date()

        let context = DataProvider.newContext()
        context.insert(video)
        try? context.save()

        let exported = video.toExport
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(exported) else {
            XCTFail("Failed to encode subscription")
            return
        }

        // import
        let importedData = data
        let decoder = JSONDecoder()
        do {
            let sendableVideo = try decoder.decode(SendableVideo.self, from: importedData)
            let importedVideo = sendableVideo.createVideo()

            XCTAssertEqual(importedVideo.title, video.title)
            XCTAssertEqual(importedVideo.url, video.url)
            XCTAssertEqual(importedVideo.youtubeId, video.youtubeId)
            XCTAssertEqual(importedVideo.thumbnailUrl, video.thumbnailUrl)
            XCTAssertEqual(importedVideo.publishedDate, video.publishedDate)
            XCTAssertEqual(importedVideo.duration, video.duration)
            XCTAssertEqual(importedVideo.videoDescription, video.videoDescription)
            XCTAssertEqual(importedVideo.elapsedSeconds, video.elapsedSeconds)
            XCTAssertEqual(importedVideo.isYtShort, video.isYtShort)

        } catch {
            XCTFail("Decoding failed with error: \(error)")
        }
    }

    func XCTAssertEqualAny(_ lhs: Any?, _ rhs: Any?, _ message: @autoclosure () -> String = "", file: StaticString = #file, line: UInt = #line) {
        switch (lhs, rhs) {
        case let (lhs as Int, rhs as Int):
            XCTAssertEqual(lhs, rhs, message(), file: file, line: line)
        case let (lhs as Double, rhs as Double):
            XCTAssertEqual(lhs, rhs, message(), file: file, line: line)
        case let (lhs as String, rhs as String):
            XCTAssertEqual(lhs, rhs, message(), file: file, line: line)
        case let (lhs as Bool, rhs as Bool):
            XCTAssertEqual(lhs, rhs, message(), file: file, line: line)
        case let (lhs as [Any], rhs as [Any]):
            XCTAssertEqual(lhs.count, rhs.count, message(), file: file, line: line)
            for (lhsElement, rhsElement) in zip(lhs, rhs) {
                XCTAssertEqualAny(lhsElement, rhsElement, message(), file: file, line: line)
            }
        case let (lhs as [String: Any], rhs as [String: Any]):
            XCTAssertEqual(lhs.count, rhs.count, message(), file: file, line: line)
            for (key, lhsValue) in lhs {
                XCTAssertEqualAny(lhsValue, rhs[key], message(), file: file, line: line)
            }
        default:
            XCTFail("Types do not match or are not supported: \(String(describing: lhs)) and \(String(describing: rhs))", file: file, line: line)
        }
    }

    /// #241: a video with `"url": null` made the whole backup undecodable.
    func testBackupWithBadVideoRowsDecodes() throws {
        let json = """
        {"subscriptions": [], "queueEntries": [], "inboxEntries": [], "watchEntries": [], "videos": [
            {"youtubeId": "nullUrl0001", "title": "Null", "url": null, "isNew": false},
            {"youtubeId": "noUrlKey001", "title": "Missing", "isNew": false},
            {"youtubeId": "pod-abc", "title": "Episode", "url": null,
             "mediaUrl": "https://example.com/ep.mp3", "isNew": false},
            {"youtubeId": "brokenRow01", "title": null, "isNew": false}
        ]}
        """
        let backup = try UserDataService.decodeBackup(Data(json.utf8))
        XCTAssertEqual(backup.videos.count, 3, "an unreadable row is skipped, the rest still restores")
        let urls = Dictionary(uniqueKeysWithValues: backup.videos.map { ($0.youtubeId, $0.url) })
        XCTAssertEqual(urls["nullUrl0001"]??.absoluteString, "https://www.youtube.com/watch?v=nullUrl0001")
        XCTAssertEqual(urls["noUrlKey001"]??.absoluteString, "https://www.youtube.com/watch?v=noUrlKey001")
        XCTAssertNil(urls["pod-abc"] ?? nil, "a podcast episode's url can't be derived from its id")

        let episode = try XCTUnwrap(backup.videos.first { $0.youtubeId == "pod-abc" })
        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(episode), encoding: .utf8))
        XCTAssertFalse(encoded.contains("\"url\""), "a nil url is left out rather than written as null")
    }
}

// swiftlint:enable all
