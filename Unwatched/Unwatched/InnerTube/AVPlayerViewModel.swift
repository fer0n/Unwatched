import AVKit
import MediaPlayer
import OSLog
import SwiftUI
import UnwatchedShared

@Observable
final class AVPlayerViewModel: PlayerBackend {
    /// Shared so playback can run with no view attached (see `BackgroundPlaybackManager`).
    @MainActor static let shared = AVPlayerViewModel()

    // MARK: - View-facing state

    let avPlayer = AVPlayer()
    internal(set) var loadError: Error? {
        didSet {
            if loadError != nil { player.endVideoTransition() }
        }
    }
    var podcastSwitch: PodcastSwitch?

    // MARK: - Internal state

    @ObservationIgnored let player = PlayerManager.shared
    @ObservationIgnored let api = InnerTubeAPI()
    @MainActor private var prefetchManager: AVPlayerPrefetchManager { .shared }

    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var backgroundQualityUpgradeTask: Task<Void, Never>?
    @ObservationIgnored var endObserverTask: Task<Void, Never>?
    @ObservationIgnored var statusObserverTask: Task<Void, Never>?
    @ObservationIgnored var presentationSizeObserver: NSKeyValueObservation?
    @ObservationIgnored var externalPlaybackObserver: NSKeyValueObservation?
    @ObservationIgnored var interruptionObserverTask: Task<Void, Never>?
    @ObservationIgnored var appLifecycleTasks: [Task<Void, Never>] = []
    /// In the background without PiP: nothing shows the video, so only its audio is fetched.
    @ObservationIgnored var isVideoHidden = false
    @ObservationIgnored var rateObserverTask: Task<Void, Never>?
    @ObservationIgnored var timeControlStatusObserver: NSKeyValueObservation?
    @ObservationIgnored var backgroundStartTask: Task<Void, Never>?
    @ObservationIgnored var podcastStart: (videoId: String, time: ContinuousClock.Instant, warmed: Bool)?
    @ObservationIgnored private var skippedPrefetch: PrefetchTarget?
    @ObservationIgnored var timeObserverToken: Any?
    @ObservationIgnored private var engineTickTask: Task<Void, Never>?
    @ObservationIgnored var timeObserverTickCount = 0
    @ObservationIgnored var statsTickCount = 0
    /// Last playback position seen by the periodic observer. Stands in for
    /// `avPlayer.currentTime()` on the play/pause path, which blocks the main thread
    /// for tens of milliseconds right after a rate change.
    @ObservationIgnored var lastObservedTime: Double?
    @ObservationIgnored var lastCaughtUpLiveEdge: (item: ObjectIdentifier, edge: Double)?

    @ObservationIgnored var loadedVideoId: String?
    @MainActor var isOnCurrentVideo: Bool { loadedVideoId != nil && loadedVideoId == player.video?.youtubeId }
    /// The `AVPlayerView`s driving this instance; see `cleanup(owner:)`.
    @ObservationIgnored private var liveOwners: Set<UUID> = []
    @ObservationIgnored var hasRetriedPlayback = false
    /// Attempts that timed out in the current load; see `quickAttempts`.
    @ObservationIgnored var timedOutAttempts = 0
    @ObservationIgnored var reloadedAfterEarlyEnd = false
    @ObservationIgnored var hasAppliedH264Cap = false
    /// The user picked a quality in the menu (or a capped one failed): the settings' cap no longer applies.
    @ObservationIgnored var qualityPicked = false
    @ObservationIgnored var appliedQualityHeight: Int?
    @ObservationIgnored var networkReloadTask: Task<Void, Never>?
    @ObservationIgnored var refusedStreamCheckTask: Task<Void, Never>?
    @ObservationIgnored var lastStreamRefetchAt: ContinuousClock.Instant?
    @ObservationIgnored var streamsExpireAt: Date?
    @ObservationIgnored var originalAudioLanguage: String?
    @ObservationIgnored var seekAnchor = SeekAnchor()
    @ObservationIgnored var currentPlayerInfo: PlayerInfo? {
        didSet {
            if let length = currentPlayerInfo?.video.duration, length > 0 { reportedLength = length }
            // an expiry already past means the device clock is off: leave it to the refused-stream check
            streamsExpireAt = currentPlayerInfo?.streamExpiry.flatMap { $0 > .now ? $0 : nil }
        }
    }
    /// YouTube's length for the video. Outlives `currentPlayerInfo`.
    @ObservationIgnored var reportedLength: Double?
    /// The HLS stream turned down for being cut short, to play if no client has all of it.
    @ObservationIgnored var cutShortFallback: (videoId: String, info: PlayerInfo, client: String)?
    @ObservationIgnored var transcriptConfirmationVideoId: String?
    @ObservationIgnored var currentHLSHeaders: [String: String] = [:]
    @ObservationIgnored var isUsingComposition = false
    /// Where a newly installed item has to be repositioned to; outstanding means the player is
    /// not at the position it reports (see `resumePosition`).
    @ObservationIgnored var pendingSeekToTime: Double?

    /// Has the transport while `isUsingPodcastEngine`.
    @ObservationIgnored let podcastEngine = PodcastAudioEngine()
    @ObservationIgnored private(set) var isUsingPodcastEngine = false
    @ObservationIgnored var engineTrimsSilence = true
    /// Episodes whose video isn't as long as their audio: handing over jumps.
    @ObservationIgnored var leadInMismatches = Set<String>()

    /// The clocks at the last tick counted toward `Const.trimSilenceSecondsSaved`, and what they've added up to
    /// since it was last written.
    @ObservationIgnored private var savedTimeAnchor: TrimSilenceStats.Reading?
    @ObservationIgnored private var pendingStats = TrimSilenceStats(saved: 0, played: 0)

    // Set by the view; called when the current video plays to end.
    @ObservationIgnored var onVideoEnded: () -> Void = {}

    // MARK: - Time tracking

    @MainActor
    private func startTimeObserver() {
        stopTimeObserver()
        timeObserverTickCount = 0
        statsTickCount = 0
        player.precisePosition = { [weak self] in
            guard let self else { return nil }
            if let pinned = seekAnchor.time { return pinned }
            let seconds = currentFileTime()
            guard !seconds.isNaN, !seconds.isInfinite else { return nil }
            return seconds
        }
        timeObserverToken = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600), queue: .main
        ) { [weak self] cmTime in
            guard let self else { return }
            guard !cmTime.seconds.isNaN, !cmTime.seconds.isInfinite else { return }
            Task { @MainActor [weak self] in
                guard let self, !isUsingPodcastEngine else { return }
                tick(episode: cmTime.seconds)
            }
        }
    }

    /// The engine has no periodic observer of its own, so it gets a ticker while it is the one playing.
    @MainActor
    func setUsingPodcastEngine(_ isUsing: Bool) {
        guard isUsing != isUsingPodcastEngine else { return }
        isUsingPodcastEngine = isUsing
        // the anchor's two times were read against the other engine's clocks
        savedTimeAnchor = nil
        engineTickTask?.cancel()
        engineTickTask = nil
        guard isUsing else { return }
        engineTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                tick(episode: podcastEngine.currentTime)
            }
        }
    }

    @MainActor
    private func tick(episode seconds: Double) {
        guard isOnCurrentVideo else { return }
        // mid-seek the clock still reports where the playhead is coming from — zero for
        // a freshly installed item; the pinned target is where playback is
        if let target = seekAnchor.time {
            lastObservedTime = target
            return
        }
        lastObservedTime = seconds
        if player.isPlaying {
            accumulateSecondsSaved()
            player.handlePlayingTick(seconds)
            statsTickCount += 1
            if statsTickCount >= Const.updateDbTimeSeconds {
                statsTickCount = 0
                if let videoId = player.video?.youtubeId {
                    StatsService.shared.handleVideoTimeUpdate(videoId: videoId, time: seconds)
                }
            }
            timeObserverTickCount += 1
            if timeObserverTickCount >= Const.elapsedTimePersistSeconds {
                timeObserverTickCount = 0
                player.updateElapsedTime(seconds)
            }
        } else {
            timeObserverTickCount = 0
            statsTickCount = 0
            stopCountingSecondsSaved()
            if player.isLoading == nil {
                if player.currentTime != seconds { player.currentTime = seconds }
            }
        }
    }

    @MainActor
    private func stopTimeObserver() {
        stopCountingSecondsSaved()
        if let token = timeObserverToken {
            avPlayer.removeTimeObserver(token)
            timeObserverToken = nil
        }
    }

    // MARK: - Time saved by trimming

    @MainActor
    private func accumulateSecondsSaved() {
        guard isUsingPodcastEngine, engineTrimsSilence else {
            savedTimeAnchor = nil
            return
        }
        let reading = podcastEngine.reading
        defer { savedTimeAnchor = reading }
        guard let previous = savedTimeAnchor,
              let tick = TrimSilenceStats.tick(from: previous, to: reading) else {
            return
        }
        pendingStats = pendingStats + tick
        // banked every ten seconds rather than every tick; the stored value keeps its fraction
        if pendingStats.played >= 10 {
            flushSecondsSaved()
        }
    }

    /// Banks what's counted so far and stops counting until playback is somewhere differenceable again — otherwise a
    /// pause, or the gap around a new item, would be counted as time saved.
    @MainActor
    func stopCountingSecondsSaved() {
        savedTimeAnchor = nil
        flushSecondsSaved()
    }

    @MainActor
    private func flushSecondsSaved() {
        guard pendingStats.played > 0 else { return }
        let stored = TrimSilenceStats.current
        let defaults = UserDefaults.standard
        defaults.set(stored.saved + pendingStats.saved, forKey: Const.trimSilenceSecondsSaved)
        defaults.set(stored.played + pendingStats.played, forKey: Const.trimSilenceSecondsPlayed)
        pendingStats = TrimSilenceStats(saved: 0, played: 0)
    }

    // MARK: - Change handlers (called from view onChange)

    @MainActor
    func loadVideoIfNeeded() {
        // a player switch still reaches here: the outgoing subtree gets one update with the new video
        guard PlayerSwitchManager.shared.nativeIsCurrent else {
            Log.player.info("loadVideo: skipped, the native player is no longer current")
            // a paged player outlives the switch
            if loadedVideoId != nil {
                unloadPlayback()
            }
            return
        }
        guard let videoId = player.video?.youtubeId, videoId != loadedVideoId else { return }
        Log.player.info("loadVideo: \(videoId)")
        loadedVideoId = videoId
        // otherwise the lock screen shows the empty player's zero for the whole load
        lastObservedTime = player.getStartPosition()
        hasRetriedPlayback = false
        timedOutAttempts = 0
        reloadedAfterEarlyEnd = false
        appliedQualityHeight = nil
        player.speedCap = nil
        hasAppliedH264Cap = false
        qualityPicked = false
        NetworkCost.warmUp()
        loadError = nil
        seekAnchor.time = nil
        originalAudioLanguage = nil
        currentPlayerInfo = nil
        reportedLength = nil
        cutShortFallback = nil
        currentHLSHeaders = [:]
        isUsingComposition = false
        pendingSeekToTime = nil

        statusObserverTask?.cancel()
        endObserverTask?.cancel()
        loadTask?.cancel()
        backgroundQualityUpgradeTask?.cancel()
        interruptionObserverTask?.cancel()
        rateObserverTask?.cancel()
        refusedStreamCheckTask?.cancel()
        refusedStreamCheckTask = nil
        lastStreamRefetchAt = nil
        startTimeObserver()

        #if !os(visionOS)
        externalPlaybackObserver = avPlayer.observe(\.isExternalPlaybackActive, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.handleExternalPlaybackChange() }
        }
        #endif

        observeAppState()

        interruptionObserverTask = Task {
            for await interruption in PlayerAudioSession.interruptions {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    let isCurrent = PlayerSwitchManager.shared.nativeIsCurrent && !player.plays3D
                    Log.player.info(
                        "[AVPlayerView] interruption \(String(describing: interruption)), current: \(isCurrent)"
                    )
                    // a paged player outlives a switch; the web page's audio would pause the page
                    guard isCurrent else { return }
                    switch interruption {
                    // commands, not reports: the engine has to actually stop and restart
                    case .began:
                        player.pause()
                    case .endedShouldResume: player.play()
                    case .ended: break
                    }
                }
            }
        }

        rateObserverTask = Task {
            for await note in NotificationCenter.default.notifications(
                named: AVPlayer.rateDidChangeNotification, object: avPlayer
            ) {
                guard !Task.isCancelled else { return }
                let isNowPlaying = avPlayer.rate != 0
                let reason = (note.userInfo?[AVPlayer.rateDidChangeReasonKey] as? AVPlayer.RateDidChangeReason)?
                    .rawValue ?? "unknown"
                await MainActor.run {
                    if reason != AVPlayer.RateDidChangeReason.setRateCalled.rawValue {
                        Log.player.info("[AVPlayerView] rate \(avPlayer.rate) (\(reason)), isPlaying: \(player.isPlaying)")
                    }
                    // `avPlayer` isn't the engine that's playing, and its rate is stale
                    guard !isUsingPodcastEngine, isOnCurrentVideo else { return }
                    // the pause `installItem` makes to reposition isn't the user's
                    guard player.isLoading == nil else { return }
                    // the item ending at a live edge isn't a pause
                    if !isNowPlaying, isAtLiveEdge { return }
                    guard seekAnchor.time == nil,
                          player.isPlaying != isNowPlaying else { return }
                    // AVPlayer telling us what it did; commanding it back would be an echo. A rate we didn't ask
                    // for (PiP's transport) skipped `syncPlayPause`, so nothing
                    // claimed the session it is playing on.
                    Log.player.info(
                        "[AVPlayerView] rate observer reports \(isNowPlaying ? "playing" : "paused") (\(reason)), "
                            + "timeControlStatus: \(avPlayer.timeControlStatus.rawValue)"
                    )
                    if isNowPlaying {
                        PlayerAudioSession.activateForReportedPlayback()
                        player.reportPlaying()
                    } else {
                        player.reportPaused()
                    }
                }
            }
        }

        timeControlStatusObserver = timeControlStatusObserver ?? avPlayer.observe(\.timeControlStatus) { [weak self] avPlayer, _ in
            let status = switch avPlayer.timeControlStatus {
            case .paused: "paused"
            case .waitingToPlayAtSpecifiedRate:
                "waiting (\(avPlayer.reasonForWaitingToPlay?.rawValue ?? "no reason"))"
            case .playing: "playing"
            @unknown default: "unknown"
            }
            Log.player.info("[AVPlayerView] timeControlStatus: \(status)")
            Task { @MainActor [weak self] in self?.checkForRefusedStream() }
        }

        player.isLoading = Date()
        // `embeddingDisabled` is a YouTube-web concept; clear any stale `true` carried over from a
        // previous non-embed YouTube session so the native player uses the full controls layout.
        player.embeddingDisabled = false
        player.availableAudioLanguages = []
        player.reportAudioLanguage("")
        player.availableVideoQualities = []
        player.reportVideoQuality(0)
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        abandonPodcastSwitch()
        podcastEngine.unload()
        setUsingPodcastEngine(false)

        // before the commands and the now playing info below, which a non-playback session gets ignored for
        PlayerAudioSession.configure()
        NowPlayingCenter.shared.activate(self)

        #if os(iOS)
        keepAwakeWhileStarting(videoId: videoId)
        #endif

        // Use a pre-built item if the prefetch completed for this video and its URLs haven't expired.
        if let pre = prefetchManager.consumeResult(for: videoId), pre.playerInfo?.streamsExpired != true {
            loadTask = Task { await self.applyPrefetchResult(pre, videoId: videoId) }
            return
        }
        // Cancel any still-running prefetch; fetchAndPlay runs directly.
        prefetchManager.cancelAll()

        loadTask = Task { await self.fetchAndPlay(videoId: videoId) }
    }

    // MARK: - PlayerBackend

    @MainActor
    func play() {
        handleIsPlayingChange()
    }

    @MainActor
    func pause() {
        handleIsPlayingChange()
    }

    @MainActor
    func stop() {
        avPlayer.pause()
        podcastEngine.pause()
    }

    @MainActor
    func setRate(_ rate: Double) {
        handlePlaybackSpeedChange()
    }

    /// `AVPlayerView` starts and stops PiP itself; here it only decides whether video is fetched.
    @MainActor
    func setPip(_ enabled: Bool) {
        updateVideoHidden()
    }

    @MainActor
    func cueVideo() {
        loadVideoIfNeeded()
    }

    /// Both `play()` and `pause()` come through here: `syncPlayPause` reads `player.isPlaying`, which the caller has
    /// already set.
    @MainActor
    func handleIsPlayingChange() {
        if player.isPlaying, loadError != nil, !APIError.isScheduled(loadError) {
            retryLoad()
            return
        }
        syncPlayPause()
        updateNowPlayingInfo()
    }

    @MainActor
    func seek(to time: Double) {
        lastObservedTime = time
        seekAnchor.time = time
        if isUsingPodcastEngine {
            // the engine moves its clocks before it returns; the renderer catches up on its own queue
            podcastEngine.seek(to: time)
            seekAnchor.time = nil
            pendingSeekToTime = nil
        } else if pendingSeekToTime != nil {
            // seeking an item that isn't repositioned yet wouldn't stick, and `handleReadyToPlay`
            // would undo it: retarget its reposition instead
            pendingSeekToTime = time
        } else {
            let anchor = seekAnchor
            avPlayer.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                          toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
                // also when unfinished: an anchor still pointing here was superseded by nothing
                if anchor.time == time { anchor.time = nil }
                guard finished else { return }
                Task { @MainActor [weak self] in self?.restoreSpeedAfterLiveSeek() }
            }
        }
        // Keep the scrubber in sync immediately (see applyRelativeSeek).
        player.currentTime = time
        updateNowPlayingInfo(elapsed: time)
    }

    @MainActor
    func handlePlaybackSpeedChange() {
        if isUsingPodcastEngine {
            podcastEngine.setRate(player.playbackSpeed)
        } else if avPlayer.rate != 0 {
            startAtCurrentSpeed()
        }
        updateNowPlayingInfo()
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .active && player.pipEnabled {
            player.reportPip(false)
        }
    }

    // MARK: - Retry

    @MainActor
    func retryLoad() {
        guard let videoId = player.video?.youtubeId else { return }
        loadError = nil
        cutShortFallback = nil
        hasRetriedPlayback = false
        timedOutAttempts = 0
        hasAppliedH264Cap = false
        qualityPicked = false
        player.isLoading = Date()
        loadTask?.cancel()
        loadTask = Task { await self.fetchAndPlay(videoId: videoId) }
    }

    // MARK: - Cleanup

    @MainActor
    func takeOwnership(_ token: UUID) {
        liveOwners.insert(token)
    }

    /// Tears down once the last live view has handed its token back: a player switch briefly has two views,
    /// and which one owns the player can't be told from the order they register in.
    @MainActor
    func cleanup(owner token: UUID? = nil) {
        if let token {
            guard liveOwners.remove(token) != nil, liveOwners.isEmpty else {
                return
            }
        } else {
            liveOwners.removeAll()
        }
        unloadPlayback()
        skippedPrefetch = nil
        prefetchManager.cancelAll()
        onVideoEnded = {}
        // The audio session is process-wide: WebKit plays the embedded player's media on this very session, so it may
        // only be given up while the native player is still the engine that plays.
        let handingOver = PlayerSwitchManager.shared.isTakingOver
            || !PlayerSwitchManager.shared.nativeIsCurrent
            || player.plays3D
        if player.video == nil || !handingOver {
            PlayerAudioSession.deactivate()
        } else {
            Log.player.info("[AVPlayerView] cleanup: leaving the audio session to the player taking over")
        }
    }

    /// The view model outlives the view, so rebuilding the view isn't enough.
    @MainActor
    func reload() {
        unloadPlayback()
        prefetchManager.cancelAll()
        loadVideoIfNeeded()
    }

    @MainActor
    private func unloadPlayback() {
        stopTimeObserver()
        networkReloadTask?.cancel()
        networkReloadTask = nil
        loadTask?.cancel()
        backgroundQualityUpgradeTask?.cancel()
        statusObserverTask?.cancel()
        endObserverTask?.cancel()
        presentationSizeObserver?.invalidate()
        presentationSizeObserver = nil
        externalPlaybackObserver?.invalidate()
        externalPlaybackObserver = nil
        interruptionObserverTask?.cancel()
        rateObserverTask?.cancel()
        backgroundStartTask?.cancel()
        backgroundStartTask = nil
        podcastStart = nil
        player.speedCap = nil
        avPlayer.pause()
        abandonPodcastSwitch()
        podcastEngine.unload()
        setUsingPodcastEngine(false)
        NowPlayingCenter.shared.deactivate(self)
        clearPendingReposition()
        if !player.plays3D {
            player.precisePosition = nil
        }
        loadedVideoId = nil
    }

    // MARK: - Pre-fetch

    @MainActor
    func prefetchNext(_ next: PrefetchTarget) {
        skippedPrefetch = nil
        guard let podcastVideo = next.podcastVideo else {
            prefetchManager.prefetchNext(videoId: next.videoId, retryIfEmpty: true)
            return
        }
        guard !isVideoHidden, podcastSwitch != .toVideo else {
            skippedPrefetch = next
            prefetchManager.discardUnlessHolding(next.videoId)
            return
        }
        prefetchManager.prefetchPodcastVideo(podcastVideo, videoId: next.videoId, at: next.startAt)
    }

    @MainActor
    func resumeSkippedPrefetch() {
        guard !isVideoHidden, podcastSwitch != .toVideo, let skippedPrefetch else { return }
        prefetchNext(skippedPrefetch)
    }

    /// Drops a prefetched/warming stream once the queue no longer has a next-up video — otherwise it would keep
    /// buffering a video that isn't coming.
    @MainActor
    func discardPrefetch(keeping videoId: String?) {
        skippedPrefetch = nil
        prefetchManager.discardUnlessHolding(videoId)
    }

    /// Adopts a prefetched item. Goes through `attemptItem` rather than `startObservingItem`
    /// so the prefetched path gets the same terminal-status timeout as every other stream —
    /// otherwise an item that never reaches `.readyToPlay` or `.failed` would leave
    /// `player.isLoading` set forever. On failure it falls back to the full load.
    @MainActor
    private func applyPrefetchResult(_ pre: AVPlayerPrefetchManager.PrefetchResult, videoId: String) async {
        guard !Task.isCancelled else { return }
        Log.player.info("[AVPlayerView] using prefetched item for \(videoId)")
        if let video = player.video, video.isPodcast, let audioUrl = PodcastDownloadStore.audioUrl(for: video) {
            await playPodcast(video, audioUrl: audioUrl, videoId: videoId, warmed: pre.asset)
            return
        }
        originalAudioLanguage = pre.originalAudioLanguage
        currentPlayerInfo = pre.playerInfo
        currentHLSHeaders = pre.headers
        isUsingComposition = false
        hasRetriedPlayback = false
        player.availableVideoQualities = pre.qualities
        if let info = pre.playerInfo {
            applyTranscriptUrl(from: info, client: pre.client ?? "iOS")
            applyAspectRatioFromFormats(info)
        }
        // Fresh item from the warmed asset — see `PrefetchResult.asset`.
        var asset = pre.asset
        #if os(iOS)
        // a warmed asset often never gets ready on a receiver
        if AirPlayRoute.isActive, let hlsURL = pre.playerInfo?.hlsURL, HLSMasterLoader.streamURL(of: asset) == hlsURL {
            asset = HLSAsset.make(master: hlsURL, headers: pre.headers)
        }
        #endif
        if await attemptItem(AVPlayerItem(asset: asset), videoId: videoId) { return }

        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        Log.player.info("[AVPlayerView] prefetched item did not become ready — falling back to full load: \(videoId)")
        await fetchAndPlay(videoId: videoId)
    }
}

enum PlayerAudioSession {
    enum Interruption {
        case began
        case endedShouldResume
        case ended
    }

    #if !os(macOS)
    /// What the session was last *successfully* put into: reading the live category back can't tell one we set from
    /// one we failed to set, since a throwing `setCategory` leaves the previous one in place.
    @MainActor private static var configured: (category: AVAudioSession.Category, mode: AVAudioSession.Mode)?
    @MainActor private static var activated = false
    @MainActor private static var isObserving = false

    @MainActor
    private static func observeSessionIfNeeded() {
        guard !isObserving else { return }
        isObserving = true
        let center = NotificationCenter.default
        // wipes the session without an interruption notification
        center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Log.player.error("audio session: media services were reset")
                configured = nil
                activated = false
            }
        }
        center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began else { return }
            MainActor.assumeIsolated { activated = false }
        }
    }

    /// AirPods' Conversation Awareness pauses `.spokenAudio` when you start talking and only ducks
    /// anything else, which is worth more than `.moviePlayback`'s output processing.
    private static let wantedMode: AVAudioSession.Mode = .spokenAudio

    private static func setPlaybackCategory(_ session: AVAudioSession, mode: AVAudioSession.Mode) throws {
        #if os(iOS)
        // WebKit's policy; with another one, its AirPlay route isn't reported to the app
        do {
            try session.setCategory(.playback, mode: mode, policy: .longFormAudio)
            return
        } catch {
            Log.player.error("audio session: long-form policy refused: \(error.localizedDescription)")
        }
        #endif
        try session.setCategory(.playback, mode: mode)
    }

    private static func describe(_ session: AVAudioSession) -> String {
        "category: \(session.category.rawValue), mode: \(session.mode.rawValue)"
    }
    #endif

    /// Puts the session into the category playback needs without claiming it. Runs before the remote commands and
    /// `MPNowPlayingInfoCenter` are written: what an app on `.soloAmbient` — where every app starts — publishes there
    /// is dropped, its audio doesn't survive backgrounding, and nothing holds off the idle timer.
    @MainActor
    @discardableResult
    static func configure() -> Bool {
        #if os(macOS)
        return true
        #else
        let session = AVAudioSession.sharedInstance()
        let mode = wantedMode
        // `setCategory` is a cross-process call costing milliseconds
        guard configured?.category != .playback || configured?.mode != mode else {
            return true
        }
        do {
            try setPlaybackCategory(session, mode: mode)
        } catch {
            configured = nil
            activated = false
            Log.player.error("audio session setCategory FAILED: \(error.localizedDescription), on \(describe(session))")
            return false
        }
        // an unsupported mode falls back without throwing
        guard session.category == .playback, session.mode == mode else {
            configured = nil
            activated = false
            Log.player.error("audio session did not take \(mode.rawValue), now \(describe(session))")
            return false
        }
        configured = (.playback, mode)
        activated = false
        observeSessionIfNeeded()
        Log.player.info("audio session configured: \(describe(session))")
        return true
        #endif
    }

    /// Configures and claims the session. Must succeed before the engine is told to play.
    @MainActor
    @discardableResult
    static func activate() -> Bool {
        #if os(macOS)
        return true
        #else
        guard configure() else { return false }
        guard !activated else { return true }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setActive(true)
        } catch {
            activated = false
            Log.player.error("audio session setActive(true) FAILED: \(error.localizedDescription), \(describe(session))")
            return false
        }
        activated = true
        Log.player.info("audio session active: \(describe(session))")
        return true
        #endif
    }

    /// Claims the session for a rate the engine started on its own, which never went through `syncPlayPause`.
    @MainActor
    static func activateForReportedPlayback() {
        #if !os(macOS)
        guard !activated else { return }
        Log.player.info("audio session: playback started without a command, activating late")
        activate()
        #endif
    }

    @MainActor
    static func deactivate() {
        #if !os(macOS)
        activated = false
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            Log.player.info("audio session deactivated")
        } catch {
            Log.player.error("audio session setActive(false) failed: \(error.localizedDescription)")
        }
        #endif
    }

    /// macOS has no `AVAudioSession`; the system never interrupts playback there, so the stream
    /// simply never yields.
    static var interruptions: AsyncStream<Interruption> {
        AsyncStream { continuation in
            #if os(macOS)
            continuation.finish()
            #else
            let task = Task {
                for await note in NotificationCenter.default.notifications(
                    named: AVAudioSession.interruptionNotification
                ) {
                    guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                          let type = AVAudioSession.InterruptionType(rawValue: raw) else { continue }
                    switch type {
                    case .began:
                        continuation.yield(.began)
                    case .ended:
                        let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                        let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
                        continuation.yield(options.contains(.shouldResume) ? .endedShouldResume : .ended)
                    @unknown default:
                        continue
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
            #endif
        }
    }
}
