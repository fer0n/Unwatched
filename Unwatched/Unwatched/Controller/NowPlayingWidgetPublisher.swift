//
//  NowPlayingWidgetPublisher.swift
//  Unwatched
//

#if os(iOS)
import Observation
import SwiftData
import UIKit
import UnwatchedShared
import WidgetKit

@MainActor
enum NowPlayingWidgetPublisher {
    private static var pendingPublish: Task<Void, Never>?
    /// The system reloads after an intent; a second reload would delay it.
    private static var runningActions = 0
    private static var publishedPremium: Bool?
    private static var publishedIsPlaying: Bool?
    private static var repeatedReload: Task<Void, Never>?
    private static var publishHold: BackgroundTaskHold?

    static func setup() {
        guard Device.isIphone else { return }
        NowPlayingWidgetAction.handler = { try await perform($0, videoId: $1, inForeground: $2) }
        observe()
        schedulePublish()

        let center = NotificationCenter.default
        // catches what isn't observed, like the theme
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { publish(isLeavingApp: true) }
        }
        center.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { publish(isTerminating: true) }
        }
        center.addObserver(forName: ModelContext.didSave, object: nil, queue: nil) { notification in
            guard ChapterAutomation.changesQueue(notification) else { return }
            Task { @MainActor in schedulePublish() }
        }
    }

    static func schedulePublish() {
        guard Device.isIphone else { return }
        pendingPublish?.cancel()
        if publishHold?.isHeld != true {
            publishHold = BackgroundTaskHold(name: "PublishWidget")
        }
        pendingPublish = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            publish()
        }
    }

    static func publish(isLeavingApp: Bool = false, isTerminating: Bool = false, isActionResult: Bool = false) {
        pendingPublish?.cancel()
        defer { publishHold?.end() }
        let previous = NowPlayingWidgetStore.load()
        let hasPremium = CloudKeyValueStore.hasPremium
        let premiumChanged = hasPremium != publishedPremium
        publishedPremium = hasPremium
        publishedIsPlaying = PlayerManager.shared.isPlayingOrStarting
        guard hasPremium, let video = PlayerManager.shared.video else {
            if previous != nil || premiumChanged {
                NowPlayingWidgetStore.save(nil)
                reload()
                repeatReload()
            }
            return
        }
        var state = currentState(of: video)
        state.channelColor = NowPlayingWidgetImages.knownColor(for: video, stored: previous?.channelColor)
        if isTerminating {
            state.isPlaying = false
        }
        if previous.map({ state.isEquivalent(to: $0) }) != true {
            NowPlayingWidgetStore.save(state)
            let duringAction = previous?.isPlaying == true && !state.isPlaying && !isActionResult
            Log.player.info("now playing widget: saved, isPlaying: \(state.isPlaying), actions: \(runningActions)")
            reload(duringAction: duringAction)
            if previous?.isPlaying != state.isPlaying {
                repeatReload(duringAction: duringAction)
            }
        } else if isLeavingApp {
            reload()
        }
        NowPlayingWidgetImages.load(for: video, needsColor: state.channelColor == nil, isLeavingApp: isLeavingApp)
        NowPlayingWidgetImages.loadQueueArtwork(state.queue ?? [], isLeavingApp: isLeavingApp)
    }

    static func reload(duringAction: Bool = false) {
        guard duringAction || runningActions == 0 else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingWidgetStore.kind)
    }

    /// iOS drops a reload requested during a draw.
    private static func repeatReload(duringAction: Bool = false) {
        repeatedReload?.cancel()
        let hold = BackgroundTaskHold(name: "RepeatWidgetReload")
        repeatedReload = Task {
            defer { hold.end() }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            reload(duringAction: duringAction)
        }
    }

    /// iOS redraws the widget right after playback changes.
    private static func playerChanged() {
        if PlayerManager.shared.isPlayingOrStarting != publishedIsPlaying {
            publish()
        } else {
            schedulePublish()
        }
    }

    private static func observe() {
        withObservationTracking {
            let player = PlayerManager.shared
            _ = player.isPlayingOrStarting
            _ = player.playbackSpeed
            _ = player.speedCap
            _ = player.playbackTag
            _ = player.video?.youtubeId
            _ = player.video?.title
            _ = player.video?.duration
            _ = player.video?.subscription?._tint
            _ = player.video?.chapterRevision
            _ = player.currentChapter?.startTime
            _ = player.currentChapter?.imageUrl
        } onChange: {
            Task { @MainActor in
                playerChanged()
                observe()
            }
        }
    }

    private static func currentState(of video: Video) -> NowPlayingWidgetState {
        let player = PlayerManager.shared
        return NowPlayingWidgetState(
            title: video.title,
            channelTitle: video.sourceName,
            isPlaying: player.isPlayingOrStarting,
            position: player.currentTime ?? video.elapsedSeconds ?? 0,
            speed: min(player.playbackSpeed, player.speedCap ?? .infinity),
            duration: video.duration,
            chapters: video.sortedChapterData.map {
                .init(title: $0.titleText, startTime: $0.startTime, isActive: $0.isActive)
            },
            seekSeconds: player.userSeekSeconds,
            seekButtonsShowNumber: UserDefaults.standard.object(forKey: Const.seekButtonsShowNumber) as? Bool
                ?? Const.seekButtonsShowNumberDefault,
            hasSquareArtwork: video.isPodcast,
            playOpensApp: !BackgroundPlaybackManager.shared.canStart(video),
            artworkUrl: player.displayArtworkUrls.first,
            theme: UserDefaults.standard.object(forKey: Const.themeColor) as? Int ?? ThemeColor.defaultTheme.rawValue,
            queue: queue(after: video, player: player, DataProvider.mainContext)
        )
    }

    /// The slice that plays, as that's what comes next.
    static func queue(
        after video: Video,
        player: PlayerManager,
        _ context: ModelContext
    ) -> [NowPlayingWidgetState.QueueItem] {
        let limit = NowPlayingWidgetState.maxQueueItems
        var seen: Set = [video.youtubeId]
        return player.queueFilter(context)
            // more than needed, as a video can be queued twice
            .videos(context, limit: 2 * limit + 1)
            .filter { seen.insert($0.youtubeId).inserted }
            .prefix(limit)
            .map { video in
                .init(
                    id: video.youtubeId,
                    title: video.title,
                    channelTitle: video.sourceName,
                    remaining: video.duration.map { max(0, $0 - PlayerManager.startPosition(for: video)) },
                    hasSquareArtwork: video.isAudioOnly == true,
                    playOpensApp: !BackgroundPlaybackManager.shared.canStart(video),
                    artworkUrl: CarPlayArtwork.url(for: video)
                )
            }
    }

    // MARK: - Actions

    /// - Parameter videoId: what to play from the queue, `nil` for the current video.
    private static func perform(
        _ action: NowPlayingWidgetAction,
        videoId: String?,
        inForeground: Bool
    ) async throws {
        Signal.log("Widget.\(action.rawValue)", throttle: .weekly)
        runningActions += 1
        // must be saved before the intent returns
        defer {
            publish(isActionResult: true)
            runningActions -= 1
        }
        guard CloudKeyValueStore.hasPremium else { return }

        let player = PlayerManager.shared
        if let videoId, videoId != player.video?.youtubeId {
            try await play(videoId, inForeground: inForeground)
            return
        }
        guard loadTopVideoIfNeeded() else { return }

        switch action {
        case .play:
            try await play(inForeground: inForeground)
        case .pause:
            pause()
        case .previousChapter:
            _ = player.goToPreviousChapter()
        case .nextChapter:
            _ = player.goToNextChapter()
        case .seekBackward:
            _ = player.seekBackward()
        case .seekForward:
            _ = player.seekForward()
        }
        if !player.isPlaying {
            // the app may be suspended before a debounced save
            player.updateElapsedTime(immediate: true)
        }
    }

    private static func loadTopVideoIfNeeded() -> Bool {
        let player = PlayerManager.shared
        guard player.video == nil else { return true }
        guard let video = player.topVideoInQueue() else { return false }
        player.setVideoWithoutFade(video, .restore)
        return true
    }

    private static func play(_ videoId: String, inForeground: Bool) async throws {
        guard let video = VideoService.getVideo(for: videoId, modelContext: DataProvider.mainContext) else { return }
        if startsInApp(inForeground) {
            PlayerManager.shared.playVideo(video)
        } else {
            try await BackgroundPlaybackManager.shared.start(video: video)
        }
    }

    private static func startsInApp(_ inForeground: Bool) -> Bool {
        inForeground || UIApplication.shared.applicationState != .background
    }

    private static func play(inForeground: Bool) async throws {
        let player = PlayerManager.shared
        guard !player.isPlayingOrStarting else { return }
        if startsInApp(inForeground) {
            player.handlePlayButton()
        } else {
            try await BackgroundPlaybackManager.shared.start()
        }
    }

    private static func pause() {
        guard PlayerManager.shared.isPlayingOrStarting else { return }
        PlayerManager.shared.handlePlayButton()
    }
}
#endif
