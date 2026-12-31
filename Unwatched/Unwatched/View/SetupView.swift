//
//  SetupView.swift
//  Unwatched
//

import SwiftUI
import BackgroundTasks
import SwiftData
import OSLog
import UnwatchedShared

struct SetupView: View {
    @Environment(\.scenePhase) var scenePhase
    @Environment(RefreshManager.self) var refresher
    @Environment(\.colorScheme) var colorScheme
    @Environment(PlayerManager.self) var player
    @Environment(\.openWindow) var openWindow

    @State var browserManager = BrowserManager.shared
    @State var imageCacheManager = ImageCacheManager.shared
    @State var sheetPos = SheetPositionReader.shared
    @State var navManager = NavigationManager.shared
    @State var undoManager = TinyUndoManager.shared
    #if os(macOS)
    @AppStorage(Const.isFakePip) var isFakePip = false
    #endif

    var body: some View {
        ContentView()
            // not at the end of the chain: navManager is only readable inside the .environment below
            .onboardingOnLaunch()
            #if os(visionOS)
            .modifier(UpdateWindowSizeModifier())
            #endif
            .myTint()
            .environment(sheetPos)
            .watchNotificationHandler()
            .playbackHandoff()
            .priorityKeyCommands()
            .environment(navManager)
            #if os(macOS)
            .environment(\.originalColorScheme, SystemAppearance.shared.colorScheme)
            #else
            .environment(\.originalColorScheme, colorScheme)
            #endif
            .environment(imageCacheManager)
            .environment(undoManager)
            .environment(browserManager)
            .provideRowMenuData()
            .modifier(CustomAlerter())
            .handleDeepLinks()
            #if os(macOS)
            .onReceive(NotificationCenter.default.publisher(for: .pasteUrl)) { _ in
                SearchVM.shared.openOrSearchClipboard(navManager)
            }
            .appNotificationOverlay()
            // not in MacOSSplitView: ContentView's GeometryReader keeps it from the window
            .frame(minWidth: isFakePip
                    ? nil
                    : MacOSSplitView.minWindowWidth(sidebarHidden: navManager.isSidebarHidden))
            #endif
            #if os(iOS) || os(visionOS)
            .onChange(of: scenePhase, initial: true) {
                switch scenePhase {
                case .active:
                    LaunchTrace.mark(LaunchTrace.Phase.sceneActive)
                    Log.info("scenePhase: active")
                    #if os(iOS)
                    BackgroundMonitor.handleActive()
                    #endif
                    NotificationManager.handleNotifications(checkDeferred: true)

                    Task {
                        refresher.handleAutoBackup()
                        await refresher.handleBecameActive()
                    }
                    Task {
                        checkVideoHealth()
                    }
                    Task {
                        await browserManager.checkYoutubeLogin()
                    }
                case .inactive:
                    Log.info("scenePhase: inactive")
                    #if os(iOS)
                    BackgroundMonitor.handleInactive()
                    #endif
                case .background:
                    Log.info("scenePhase: background")
                    SetupView.handleAppClosed()
                    #if os(iOS)
                    BackgroundMonitor.handleBackground()
                    #endif
                    Signal.flushOnBackground()
                default:
                    break
                }
            }
            #endif
            #if os(macOS)
            .macOSActiveStateChange {
                Log.info("macOSActive: active")
                Task {
                    refresher.handleAutoBackup()
                    await refresher.handleBecameActive()
                }
                Task {
                    await browserManager.checkYoutubeLogin()
                }
            } handleResignActive: {
                Log.info("macOSActive: inActive")
                SetupView.handleAppClosed()
                Signal.flushOnBackground()
            }
            #endif
            .onAppear {
                navManager.openWindow = openWindow
                Task {
                    await BrowserManager.shared.logYoutubeCookies("launch")
                }
            }
            #if os(iOS) || os(visionOS)
            // `.active` is the first point at which the app is on screen — `sceneDidBecomeActive`
            // still runs a few hundred ms ahead of the first frame — and the task defers the
            // warm-up past the runloop turn that draws it.
            .onChange(of: scenePhase) {
                guard scenePhase == .active else { return }
                Task { WebViewWarmup.runOnce() }
            }
            .overlay(alignment: .topLeading) {
                if LaunchTrace.isEnabled {
                    LaunchTraceReporter()
                        .frame(width: 1, height: 1)
                }
            }
        #endif
    }

    func checkVideoHealth() {
        // The native player resolves its own stream and recovers from a failed item on its own
        // (see AVPlayerViewModel.handleItemFailure). A reload here would be counterproductive:
        // PlayerView keys the player on `reloadVideoId`, so it discards AVPlayerView's view model
        // and re-runs the whole InnerTube fetch — including for a load that is merely slow.
        // `activeType` rather than the setting: they differ while a switch warms up.
        guard !PlayerSwitchManager.shared.activeType.playsNatively, !player.plays3D else { return }

        let secondsSinceLoading = player.isLoading?.distance(to: Date()) ?? 0
        Log.info("videoHealth: loading for \(secondsSinceLoading)s")
        if secondsSinceLoading > 30 {
            player.repairReload(force: true)
            return
        }
        if player.isLoading != nil || player.unstarted {
            return
        }
        Log.info("videoHealth: check ready state")
        PlayerWebView.repairVideo {
            player.repairReload()
        }
    }

    @discardableResult
    static func handleAppClosed() -> Task<Void, Never> {
        Log.info("handleAppClosed")
        // Playback continues in the background, so this may be the last chance to write before the
        // app is suspended — and, if it never comes back, killed.
        PlayerManager.shared.updateElapsedTime(immediate: true)
        VideoService.commitPendingVideoUpdates()
        let statsTask = StatsService.shared.flush()
        #if os(iOS) || os(visionOS)
        NotificationManager.handleNotifications()
        #endif
        let saveTask = Task {
            await SuspensionGuard.run("saveOnClose") {
                await saveData()
                if DataProvider.mainContext.hasChanges {
                    try? DataProvider.mainContext.save()
                }
                await statsTask?.value
            }
        }
        RefreshManager.shared.handleBecameInactive()

        #if os(iOS)
        RefreshManager.shared.scheduleVideoRefresh()
        // the queue as it stands now is what the system should offer while the app is away
        MediaSuggestionService.refreshSuggestions()
        #endif
        return saveTask
    }

    static func saveData() async {
        NavigationManager.shared.save()
        SheetPositionReader.shared.save()
        PlayerManager.shared.save()
        await ImageCacheManager.shared.persistCache()
        let shouldCleanup = UserDefaults.standard.shouldPerform(Const.cleanupImageCache, interval: .fortNightly)
        if shouldCleanup {
            ImageService.cleanupImages(olderThanDays: Const.cleanupCacheDays)
            ChapterService.cleanupDerivedChapters(olderThanDays: Const.cleanupCacheDays)
        }

        if UserDefaults.standard.shouldPerform(Const.purgeLegacyUrlCache, interval: .monthly) {
            URLSession.purgeLegacyDiskCache()
        }

        CleanupService.runScheduledCleanup(
            deleteWatchedOlderThan: dueCleanupSetting(Const.autoDeleteWatchedVideos) {
                cleanupInterval(forDays: $0)
            },
            deleteOrphanedOlderThan: dueCleanupSetting(Const.autoDeleteOrphanedVideos) {
                cleanupInterval(forDays: $0)
            },
            inboxLimit: dueCleanupSetting(Const.autoDeleteInboxVideosLimit) { _ in .weekly },
            deleteStatelessPodcastEpisodes: UserDefaults.standard.shouldPerform(
                Const.cleanupPodcastEpisodes, interval: .weekly
            ),
            protecting: PlayerManager.shared.video?.persistentId
        )

        HistoryMaintenance.pruneConsumedHistoryIfDue()

        Log.info("saved state")
    }

    private static func cleanupInterval(forDays days: Int) -> SignalInterval {
        days < 7 ? .daily : .weekly
    }

    /// Returns the setting's value if the feature is enabled and due, marking it performed
    private static func dueCleanupSetting(
        _ key: String,
        interval: (Int) -> SignalInterval
    ) -> Int? {
        let value = CloudKeyValueStore.shared.object(forKey: key) as? Int
            ?? Const.syncedSettingsDefaults[key] as? Int ?? 0
        guard value > 0,
              Const.settingsSplashShown.bool == true,
              UserDefaults.standard.shouldPerform(key, interval: interval(value)) else {
            return nil
        }
        return value
    }

    static func onLaunch() {
        Log.info("setupVideo")
        DiagnosticReports.start()
        NetworkCost.warmUp()
        #if os(iOS)
        PlayerManager.revertNativeFallbackOnLaunch()
        #endif
        PlaybackPositionBackup.applyToStore()
        PlayerManager.shared.restoreNowPlayingVideo()
        prefetchAudioArtworkIfNeeded()
        setupPodcastDownloads()
        VideoService.fetchVideoDurationsQueueInbox()
        sendSettings()
    }

    /// Starts decoding the restored podcast's cover art immediately after launch, ahead of `PodcastArtwork`
    /// mounting its `CachedImageView` — otherwise `ImageService.decodedImageCache` is still cold from the fresh
    /// process and the placeholder shows a moment longer than necessary before the art swaps in.
    @MainActor
    static func prefetchAudioArtworkIfNeeded() {
        guard PlayerManager.shared.isAudioOnly else { return }
        let urls = PlayerManager.shared.displayArtworkUrls
        Task {
            for url in urls {
                let task = ImageService.getImage(url, ImageCacheManager.shared,
                                                 maxPixelSize: Const.maxDecodedImagePixelSize)
                if let (image, _) = try? await task.value, image != nil { return }
            }
        }
    }

    static func sendSettings() {
        let signalType = "SettingsSnapshot"
        if isSnapshotDue(signalType) {
            var params = UserDataService.getNonDefaultSettings(prefixValue: "Unwatched.Setting.")
            params["device"] = Signal.deviceCategory
            params["deviceModel"] = Signal.deviceModel
            params["os"] = Signal.osVersion
            // Free-text settings are never sent verbatim (see getNonDefaultSettings).
            params["hasCustomApiKey"] = "Unwatched.Setting.\(Self.isSyncedSettingSet(Const.customYoutubeApiKey))"
            params["hasSkipText"] = "Unwatched.Setting.\(Self.isSyncedSettingSet(Const.skipChapterText))"
            // Absent rather than defaulted: only set once the watch app has actually reported
            // in (WatchRemoteCommand.reportSyncMode), so a phone with no paired watch doesn't
            // read as "full sync off".
            if UserDefaults.standard.object(forKey: Const.watchFullSync) != nil {
                params["watchFullSync"] = Signal.onOff(UserDefaults.standard.bool(forKey: Const.watchFullSync))
            }
            Signal.log(signalType, parameters: params)
            signalSubscriptionCount()
        }
    }

    /// Whether a synced free-text setting has a non-empty value. Used to report the
    /// *presence* of settings like the custom API key without ever transmitting the value.
    static func isSyncedSettingSet(_ key: String) -> Bool {
        let value = CloudKeyValueStore.shared.string(forKey: key) ?? ""
        return !value.isEmpty
    }

    static func signalSubscriptionCount() {
        let subscriptions = SubscriptionService.getActiveSubscriptionCount()
        let podcasts = SubscriptionService.getActivePodcastSubscriptionCount()
        let settingCounts = SubscriptionService.getSubscriptionSettingCounts()
        Task {
            guard let count = await subscriptions.value else { return }
            var params = ["SubscriptionCount.Value": Signal.bucket(count)]
            if let podcastCount = await podcasts.value {
                params["PodcastCount.Value"] = Signal.bucket(podcastCount)
            }
            // The marker tells "none changed" apart from builds that don't report these
            if let settingCounts = await settingCounts.value {
                params["SubSettings"] = "1"
                for (key, value) in settingCounts {
                    params["SubSetting.\(key).Value"] = Signal.bucket(value)
                }
            }
            Signal.log("SubscriptionCount", parameters: params)
        }
    }
}

extension SetupView {
    static func setupPodcastDownloads() {
        PodcastDownloadManager.shared.onEpisodeDownloaded = { youtubeId in
            Task {
                await VideoService.fillPodcastDurationFromDownload(youtubeId: youtubeId)
                ChapterService.loadPodcastChapters(youtubeId: youtubeId)
                ChapterAutomation.scheduleRun()
            }
        }
        PodcastDownloadManager.shared.onEpisodeDownloadFailed = {
            Signal.error("podcastDownloadFailed")
            ChapterAutomation.scheduleRun()
        }
        Task { await VideoService.fillPodcastDurationsFromDownloads() }
    }

    static func isSnapshotDue(_ signalType: String) -> Bool {
        let defaults = UserDefaults.standard
        let followUpKey = "\(signalType).followUpPending"
        let isFirst = !defaults.hasPerformed(signalType)
        let interval: SignalInterval = defaults.bool(forKey: followUpKey) ? .custom(60 * 60 * 24 * 3) : .fortNightly
        guard defaults.shouldPerform(signalType, interval: interval) else { return false }
        defaults.set(isFirst, forKey: followUpKey)
        return true
    }
}

#Preview {
    #if os(iOS)
    SetupView()
        .modelContainer(DataProvider.previewContainer)
    #else
    SetupView()
        .modelContainer(DataProvider.previewContainer)
    #endif
}
