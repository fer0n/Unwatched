//
//  NowPlayingWidgetPublisher.swift
//  Unwatched
//

#if os(iOS)
import Observation
import UIKit
import UnwatchedShared
import WidgetKit

@MainActor
enum NowPlayingWidgetPublisher {
    private static var pendingPublish: Task<Void, Never>?
    /// The system reloads after an intent; a second reload would delay it.
    private static var runningActions = 0
    private static var publishedPremium: Bool?

    static func setup() {
        guard Device.isIphone else { return }
        NowPlayingWidgetAction.handler = { try await perform($0, inForeground: $1) }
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
    }

    static func schedulePublish() {
        guard Device.isIphone else { return }
        pendingPublish?.cancel()
        pendingPublish = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            publish()
        }
    }

    static func publish(isLeavingApp: Bool = false, isTerminating: Bool = false) {
        pendingPublish?.cancel()
        let previous = NowPlayingWidgetStore.load()
        let hasPremium = CloudKeyValueStore.hasPremium
        let premiumChanged = hasPremium != publishedPremium
        publishedPremium = hasPremium
        guard hasPremium, let video = PlayerManager.shared.video else {
            if previous != nil || premiumChanged {
                NowPlayingWidgetStore.save(nil)
                reload()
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
            reload()
        }
        NowPlayingWidgetImages.load(for: video, needsColor: state.channelColor == nil, isLeavingApp: isLeavingApp)
    }

    static func reload() {
        guard runningActions == 0 else { return }
        WidgetCenter.shared.reloadTimelines(ofKind: NowPlayingWidgetStore.kind)
    }

    private static func observe() {
        withObservationTracking {
            let player = PlayerManager.shared
            _ = player.isPlaying
            _ = player.playbackSpeed
            _ = player.speedCap
            _ = player.video?.youtubeId
            _ = player.video?.title
            _ = player.video?.duration
            _ = player.video?.subscription?._tint
            _ = player.video?.chapterRevision
            _ = player.currentChapter?.startTime
            _ = player.currentChapter?.imageUrl
        } onChange: {
            Task { @MainActor in
                schedulePublish()
                observe()
            }
        }
    }

    private static func currentState(of video: Video) -> NowPlayingWidgetState {
        let player = PlayerManager.shared
        return NowPlayingWidgetState(
            title: video.title,
            channelTitle: video.sourceName,
            isPlaying: player.isPlaying,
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
            theme: UserDefaults.standard.object(forKey: Const.themeColor) as? Int ?? ThemeColor.defaultTheme.rawValue
        )
    }

    // MARK: - Actions

    private static func perform(_ action: NowPlayingWidgetAction, inForeground: Bool) async throws {
        Signal.log("Widget.\(action.rawValue)", throttle: .weekly)
        runningActions += 1
        // must be saved before the intent returns
        defer {
            publish()
            runningActions -= 1
        }
        guard CloudKeyValueStore.hasPremium else { return }

        let player = PlayerManager.shared
        if player.video == nil {
            guard let video = player.topVideoInQueue() else { return }
            player.setVideoWithoutFade(video, .restore)
        }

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

    private static func play(inForeground: Bool) async throws {
        let player = PlayerManager.shared
        guard !player.isPlayingOrStarting else { return }
        if inForeground || UIApplication.shared.applicationState != .background {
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
