import AVKit
import MediaPlayer
import OSLog
import SwiftUI
import UnwatchedShared
import WebKit

@Observable
final class AVPlayerViewModel: PlayerBackend {
    /// Shared so playback can run with no view attached (see `BackgroundPlaybackManager`).
    @MainActor static let shared = AVPlayerViewModel()

    // MARK: - View-facing state

    let avPlayer = AVPlayer()
    internal(set) var loadError: Error?

    // MARK: - Internal state

    @ObservationIgnored let player = PlayerManager.shared
    @ObservationIgnored let api = InnerTubeAPI()
    @MainActor private var prefetchManager: AVPlayerPrefetchManager { .shared }

    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var backgroundQualityUpgradeTask: Task<Void, Never>?
    /// Outlives `loadTask`: caches a WKWebView extraction that lost the `primaryRace` deadline.
    @ObservationIgnored var webViewCacheTask: Task<Void, Never>?
    @ObservationIgnored var endObserverTask: Task<Void, Never>?
    @ObservationIgnored var statusObserverTask: Task<Void, Never>?
    @ObservationIgnored var presentationSizeObserver: NSKeyValueObservation?
    @ObservationIgnored var interruptionObserverTask: Task<Void, Never>?
    @ObservationIgnored var rateObserverTask: Task<Void, Never>?
    @ObservationIgnored var timeControlStatusObserver: NSKeyValueObservation?
    @ObservationIgnored var backgroundStartTask: Task<Void, Never>?
    @ObservationIgnored var stallRecoveryTask: Task<Void, Never>?
    @ObservationIgnored var stallCheckTask: Task<Void, Never>?
    @ObservationIgnored var stallObserverTask: Task<Void, Never>?
    /// When the current item last reported a stall; see `isRecentStall`.
    @ObservationIgnored var lastStalledAt: Date?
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
    @MainActor var isOnCurrentVideo: Bool { loadedVideoId == player.video?.youtubeId }
    /// The `AVPlayerView`s driving this instance; see `cleanup(owner:)`.
    @ObservationIgnored private var liveOwners: Set<UUID> = []
    @ObservationIgnored var hasRetriedPlayback = false
    @ObservationIgnored var hasAppliedH264Cap = false
    @ObservationIgnored var originalAudioLanguage: String?
    @ObservationIgnored var commandsSetUp = false
    @ObservationIgnored var artworkImage: PlatformImage?
    /// What `artworkImage` was loaded for, so a chapter change only refetches on a real change.
    @ObservationIgnored var fetchedArtworkUrls: [URL] = []
    @ObservationIgnored var seekAnchor = SeekAnchor()
    @ObservationIgnored var currentPlayerInfo: PlayerInfo? {
        didSet {
            if let length = currentPlayerInfo?.video.duration, length > 0 { reportedLength = length }
        }
    }
    /// YouTube's length for the video. Outlives `currentPlayerInfo`, which the WKWebView paths clear.
    @ObservationIgnored var reportedLength: Double?
    /// The HLS stream turned down for being cut short, to play if no client has all of it.
    @ObservationIgnored var cutShortFallback: (videoId: String, info: PlayerInfo, client: String)?
    @ObservationIgnored var transcriptConfirmationVideoId: String?
    @ObservationIgnored var currentHLSHeaders: [String: String] = [:]
    @ObservationIgnored var isUsingComposition = false
    @ObservationIgnored var isUsingWebViewHLS = false
    /// When the 360p muxed MP4 last resort was installed; nil while playing anything else.
    /// Doubles as the "am I on the fallback" test — the only state a late WKWebView extraction
    /// is allowed to upgrade out of — and as the age the swap deadline is measured against.
    /// Deliberately not the playback position: a resumed video starts minutes in and would
    /// never qualify (see `swapInWebViewHLS`).
    @ObservationIgnored var muxedFallbackStartedAt: Date?
    @ObservationIgnored var webViewHLSMasterURL: URL?
    @ObservationIgnored var webViewHLSNSolver: (unsolved: String, solved: String)?
    @ObservationIgnored var webViewHLSPoToken: String?
    @ObservationIgnored var webViewHLSProxyLoader: YTHLSProxyLoader?
    @ObservationIgnored var webViewHLSAudioContentIDs: [String: String?] = [:]
    @ObservationIgnored var webViewHLSSelectedContentID: String?
    /// Where a newly installed item has to be repositioned to; outstanding means the player is
    /// not at the position it reports (see `resumePosition`).
    @ObservationIgnored var pendingSeekToTime: Double?

    /// `avPlayer` has no item while this is running.
    @ObservationIgnored let podcastEngine = PodcastAudioEngine()
    @ObservationIgnored private(set) var isUsingPodcastEngine = false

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
        guard isUsingPodcastEngine else {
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
        hasAppliedH264Cap = false
        loadError = nil
        seekAnchor.time = nil
        originalAudioLanguage = nil
        currentPlayerInfo = nil
        reportedLength = nil
        cutShortFallback = nil
        currentHLSHeaders = [:]
        isUsingComposition = false
        isUsingWebViewHLS = false
        muxedFallbackStartedAt = nil
        webViewHLSMasterURL = nil
        webViewHLSNSolver = nil
        webViewHLSPoToken = nil
        webViewHLSProxyLoader = nil
        webViewHLSAudioContentIDs = [:]
        webViewHLSSelectedContentID = nil
        pendingSeekToTime = nil

        statusObserverTask?.cancel()
        endObserverTask?.cancel()
        loadTask?.cancel()
        backgroundQualityUpgradeTask?.cancel()
        webViewCacheTask?.cancel()
        interruptionObserverTask?.cancel()
        rateObserverTask?.cancel()
        cancelStallHandling()
        startTimeObserver()

        interruptionObserverTask = Task {
            for await interruption in PlayerAudioSession.interruptions {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    let isCurrent = PlayerSwitchManager.shared.nativeIsCurrent
                    Log.player.info(
                        "[AVPlayerView] interruption \(String(describing: interruption)), current: \(isCurrent)"
                    )
                    // a paged player outlives a switch; the web page's audio would pause the page
                    guard isCurrent else { return }
                    switch interruption {
                    // commands, not reports: the engine has to actually stop and restart
                    case .began:
                        PlayerAudioSession.noteDeactivatedBySystem()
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
                    // the engine running out of data isn't the user pausing — and it happens while a seek
                    // out of the buffered range is still outstanding, so this comes before the anchor guard
                    if !isNowPlaying, player.isPlaying, isRecentStall {
                        recoverFromStall()
                        return
                    }
                    guard seekAnchor.time == nil,
                          player.isPlaying != isNowPlaying else { return }
                    // AVPlayer telling us what it did; commanding it back would be an echo. A rate we didn't ask
                    // for (PiP's transport, an auto-resume after a stall) skipped `syncPlayPause`, so nothing
                    // claimed the session it is playing on.
                    if isNowPlaying {
                        PlayerAudioSession.activateForReportedPlayback()
                        player.reportPlaying()
                    } else {
                        player.reportPaused()
                    }
                }
            }
        }

        timeControlStatusObserver = timeControlStatusObserver ?? avPlayer.observe(\.timeControlStatus) { avPlayer, _ in
            let status = switch avPlayer.timeControlStatus {
            case .paused: "paused"
            case .waitingToPlayAtSpecifiedRate:
                "waiting (\(avPlayer.reasonForWaitingToPlay?.rawValue ?? "no reason"))"
            case .playing: "playing"
            @unknown default: "unknown"
            }
            Log.player.info("[AVPlayerView] timeControlStatus: \(status)")
        }

        startStallObserver()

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
        podcastEngine.unload()
        setUsingPodcastEngine(false)
        // Only podcasts wait: a YouTube stream is raced, prefetched and swapped between qualities, and starting those
        // on whatever has arrived is what makes the switches feel instant.
        avPlayer.automaticallyWaitsToMinimizeStalling = player.video?.mediaUrl != nil

        // before the commands and the now playing info below, which a non-playback session gets ignored for
        PlayerAudioSession.configure()
        setupRemoteCommandsIfNeeded()
        artworkImage = nil
        fetchedArtworkUrls = []
        if player.video != nil {
            updateNowPlayingInfo()
            fetchArtwork()
        }

        #if os(iOS)
        keepAwakeWhileStarting(videoId: videoId)
        #endif

        // Use a pre-built item if the prefetch completed for this video.
        if let pre = prefetchManager.consumeResult(for: videoId) {
            loadTask = Task { await self.applyPrefetchResult(pre, videoId: videoId) }
            return
        }
        // Cancel any still-running prefetch; fetchAndPlay runs directly.
        prefetchManager.cancelAll()

        loadTask = Task { await self.fetchAndPlay(videoId: videoId, useAndroidFallback: false) }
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

    /// PiP on the native player isn't a command: `AVPlayerView` hands `player.pipEnabled` down to
    /// `AVPlayerViewController.isPipRequested`, which is declarative and belongs in the view.
    @MainActor
    func setPip(_ enabled: Bool) {}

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
            checkForStallAfterSeek()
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
        hasAppliedH264Cap = false
        player.isLoading = Date()
        loadTask?.cancel()
        loadTask = Task { await self.fetchAndPlay(videoId: videoId, useAndroidFallback: false) }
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
        prefetchManager.cancelAll()
        onVideoEnded = {}
        // The audio session is process-wide: WebKit plays the embedded player's media on this very session, so it may
        // only be given up while the native player is still the engine that plays.
        let handingOver = PlayerSwitchManager.shared.isTakingOver
            || !PlayerSwitchManager.shared.nativeIsCurrent
        if player.video == nil || !handingOver {
            PlayerAudioSession.deactivate()
        } else {
            Log.player.info("[AVPlayerView] cleanup: leaving the audio session to the player taking over")
        }
    }

    @MainActor
    private func unloadPlayback() {
        stopTimeObserver()
        loadTask?.cancel()
        backgroundQualityUpgradeTask?.cancel()
        webViewCacheTask?.cancel()
        statusObserverTask?.cancel()
        endObserverTask?.cancel()
        presentationSizeObserver?.invalidate()
        presentationSizeObserver = nil
        interruptionObserverTask?.cancel()
        rateObserverTask?.cancel()
        backgroundStartTask?.cancel()
        backgroundStartTask = nil
        cancelStallHandling()
        avPlayer.pause()
        podcastEngine.unload()
        setUsingPodcastEngine(false)
        teardownRemoteCommands()
        clearPendingReposition()
        player.precisePosition = nil
        loadedVideoId = nil
    }

    // MARK: - Pre-fetch

    @MainActor
    func prefetchNext(videoId: String) {
        prefetchManager.prefetchNext(videoId: videoId, retryIfEmpty: true)
    }

    /// Drops a prefetched/warming stream once the queue no longer has a next-up video — otherwise it would keep
    /// buffering a video that isn't coming.
    @MainActor
    func discardPrefetch(keeping videoId: String?) {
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
        originalAudioLanguage = pre.originalAudioLanguage
        currentPlayerInfo = pre.playerInfo
        currentHLSHeaders = pre.headers
        isUsingComposition = false
        isUsingWebViewHLS = pre.isWebViewHLS
        muxedFallbackStartedAt = pre.isMuxed ? Date() : nil
        webViewHLSMasterURL = pre.masterURL
        webViewHLSNSolver = pre.nSolver
        webViewHLSPoToken = pre.poToken
        webViewHLSProxyLoader = pre.proxyLoader
        webViewHLSSelectedContentID = nil
        webViewHLSAudioContentIDs = Dictionary(uniqueKeysWithValues: pre.audioTracks.map { ($0.languageCode, $0.contentID) })
        hasRetriedPlayback = false
        player.availableVideoQualities = pre.qualities
        if !pre.audioTracks.isEmpty {
            player.availableAudioLanguages = pre.audioTracks.map { (code: $0.languageCode, name: $0.name) }
            player.reportAudioLanguage(
                pre.audioTracks.first(where: \.isOriginal)?.languageCode
                    ?? pre.audioTracks.first?.languageCode ?? ""
            )
        }
        if let info = pre.playerInfo {
            applyTranscriptUrl(from: info, client: pre.client ?? "iOS")
            applyAspectRatioFromFormats(info)
        }
        // Fresh item from the warmed asset — see `PrefetchResult.asset`.
        if await attemptItem(AVPlayerItem(asset: pre.asset), videoId: videoId) { return }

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
    @MainActor private static var resetObserver: NSObjectProtocol?

    /// A media services reset wipes the session without an interruption notification, leaving `activated` stale-true.
    @MainActor
    private static func observeMediaServicesResetIfNeeded() {
        guard resetObserver == nil else { return }
        resetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Log.player.error("audio session: media services were reset")
                configured = nil
                activated = false
            }
        }
    }

    /// AirPods' Conversation Awareness pauses `.spokenAudio` when you start talking and only ducks
    /// anything else, which is worth more than `.moviePlayback`'s output processing.
    private static let wantedMode: AVAudioSession.Mode = .spokenAudio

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
            try session.setCategory(.playback, mode: mode)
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
        observeMediaServicesResetIfNeeded()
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
    static func noteDeactivatedBySystem() {
        #if !os(macOS)
        activated = false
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
