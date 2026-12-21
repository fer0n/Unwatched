//
//  SpatialPlayerBackend.swift
//  Unwatched
//

#if os(visionOS)
import SwiftUI
import OSLog
import UnwatchedShared
import UnwatchedSpatial

/// Plays a 3D video in stereo (see `UnwatchedSpatial`), driven by `PlayerManager` like the native
/// and the web player. It reports back the way `AVPlayerViewModel` does: loading, position,
/// playing and paused, the end.
@MainActor
@Observable
final class SpatialPlayerBackend: PlayerBackend {
    static let shared = SpatialPlayerBackend()

    /// The current video's playback, for the view to show.
    private(set) var playback: SpatialPlayback?

    @ObservationIgnored private let player = PlayerManager.shared
    @ObservationIgnored private let manager = SpatialVideoManager.shared
    @ObservationIgnored private var loadedVideoId: String?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var interruptionTask: Task<Void, Never>?
    @ObservationIgnored private var resumesAfterInterruption = false
    @ObservationIgnored private var endReported = false
    @ObservationIgnored private var failureReported = false
    @ObservationIgnored private var hasOpened = false
    @ObservationIgnored private var pendingSeek: Double?
    /// The incoming view of a rebuilt player appears before the outgoing one goes.
    @ObservationIgnored private var liveOwners: Set<UUID> = []
    /// The video whose refused streams were fetched anew once already.
    @ObservationIgnored private var renewedVideoId: String?
    /// A quality picked in the player menu, for that video only; else the setting's.
    @ObservationIgnored private var pickedQuality: (videoId: String, height: Int)?
    /// Set by the view; called when the current video plays to the end.
    @ObservationIgnored var onVideoEnded: () -> Void = {}

    private static let ticksPerSecond = 4

    private init() {}

    // MARK: - PlayerBackend

    func cueVideo() {
        guard let videoId = player.video?.youtubeId, manager.plays3D(videoId), videoId != loadedVideoId else {
            return
        }
        unload()
        Log.player.info("spatial: loading \(videoId)")
        SpatialCaptions.shared.load(videoId)
        // Taking over from the regular player mid-video starts where that one was; a new video
        // where it was left.
        let startAt = player.isLoading != nil
            ? player.getStartPosition()
            : player.precisePosition?() ?? player.currentTime ?? player.getStartPosition()
        let playback = SpatialPlayback(for: manager.availability(videoId) ?? .stereo)
        playback.rate = Float(player.playbackSpeed)
        loadedVideoId = videoId
        endReported = false
        failureReported = false
        hasOpened = false
        self.playback = playback
        player.availableVideoQualities = []
        player.availableAudioLanguages = []
        player.isLoading = Date()
        player.precisePosition = { [weak playback] in playback?.position }
        start(playback, videoId: videoId, at: startAt, shouldPlay: false)
        startTicking(videoId: videoId)
        observeInterruptions()
        PlayerAudioSession.configure()
        NowPlayingCenter.shared.activate(self)
    }

    private func start(_ playback: SpatialPlayback, videoId: String, at position: Double, shouldPlay: Bool) {
        let manager = manager
        playback.start(videoID: videoId, startAt: position, shouldPlay: shouldPlay, maxHeight: maxHeight(videoId)) {
            try await manager.response(for: videoId)
        }
    }

    private func maxHeight(_ videoId: String) -> Int {
        if let pickedQuality, pickedQuality.videoId == videoId {
            return pickedQuality.height
        }
        return StreamQualityHelper.preferredCap
    }

    func play() {
        guard let playback, playback.phase != .loading else { return }
        if playback.player.needsRefeed {
            Log.player.info("spatial: play feeds the video anew after an interruption")
        }
        PlayerAudioSession.activate()
        playback.play()
        NowPlayingCenter.shared.update(for: self)
    }

    func pause() {
        guard let playback else { return }
        playback.pause()
        persistPosition()
        NowPlayingCenter.shared.update(for: self)
    }

    func stop() {
        guard let playback else { return }
        player.currentTime = playback.position
        unload()
    }

    func seek(to time: Double) {
        guard let playback else { return }
        if playback.phase == .loading {
            pendingSeek = time
            player.currentTime = time
            return
        }
        endReported = false
        playback.seek(to: time)
        player.currentTime = time
        NowPlayingCenter.shared.update(for: self, elapsed: time)
    }

    func setRate(_ rate: Double) {
        playback?.rate = Float(player.playbackSpeed)
        NowPlayingCenter.shared.update(for: self)
    }

    func handleChapterChanged() {
        NowPlayingCenter.shared.handleChapterChanged(for: self)
    }

    /// RealityKit's surface has no picture in picture.
    func setPip(_ enabled: Bool) {}

    /// The stream at `height` (0 for automatic) from where it is, in place of the current one.
    func setVideoQuality(_ height: Int) {
        guard let playback, let videoId = loadedVideoId, playback.phase != .loading else { return }
        Log.player.info("spatial: \(videoId) quality \(height)p picked")
        pickedQuality = (videoId, height)
        persistPosition()
        endReported = false
        failureReported = false
        resumeAfterReload()
        player.isLoading = Date()
        start(playback, videoId: videoId, at: playback.position, shouldPlay: false)
    }

    // MARK: - Lifecycle

    func takeOwnership(_ token: UUID) {
        liveOwners.insert(token)
    }

    func releaseOwnership(_ token: UUID) {
        guard liveOwners.remove(token) != nil, liveOwners.isEmpty else { return }
        unload()
        if player.video == nil {
            PlayerAudioSession.deactivate()
        }
    }

    private func unload() {
        tickTask?.cancel()
        tickTask = nil
        interruptionTask?.cancel()
        interruptionTask = nil
        resumesAfterInterruption = false
        pendingSeek = nil
        NowPlayingCenter.shared.deactivate(self)
        guard let playback else { return }
        persistPosition()
        playback.stop()
        self.playback = nil
        loadedVideoId = nil
        if player.backend !== AVPlayerViewModel.shared {
            player.precisePosition = nil
        }
    }

    /// A handover during the reload picks up the play state from here.
    private func resumeAfterReload() {
        guard player.isLoading == nil else { return }
        player.previousIsPlaying = player.isPlaying
        player.videoSource = .hotSwap
    }

    /// RealityKit never showed the picture in stereo.
    func presentationTimedOut() {
        guard let loadedVideoId else { return }
        manager.playbackFailed(loadedVideoId, reason: "stereo never showed up")
    }

    // MARK: - Ticking

    private func startTicking(videoId: String) {
        tickTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.0 / Double(Self.ticksPerSecond)))
                guard let self, !Task.isCancelled, self.loadedVideoId == videoId else { return }
                tick += 1
                self.tick(videoId: videoId, fullSecond: tick % Self.ticksPerSecond == 0, count: tick)
            }
        }
    }

    private func tick(videoId: String, fullSecond: Bool, count: Int) {
        guard let playback, player.video?.youtubeId == videoId else { return }
        playback.forwardPlayerState()
        switch playback.phase {
        case .idle, .loading:
            break
        case .failed:
            guard !failureReported else { return }
            failureReported = true
            handleFailure(of: playback, videoId: videoId)
        case .ended:
            guard !endReported else { return }
            endReported = true
            persistPosition()
            onVideoEnded()
        case .playing, .paused:
            if let time = pendingSeek {
                pendingSeek = nil
                seek(to: time)
            }
            if player.isLoading != nil {
                handOverToPlayback(playback)
            }
            if player.isPlaying, playback.phase == .paused, !playback.isInterrupted {
                play()
            }
            guard fullSecond else { return }
            reportPosition(playback.position, videoId: videoId, elapsedSeconds: count / Self.ticksPerSecond)
        }
    }

    /// Loaded: the same steps the native player takes once its item is ready. A quality pick's
    /// reload only resumes.
    private func handOverToPlayback(_ playback: SpatialPlayback) {
        Log.player.info("spatial: playing \(playback.summary)")
        let isReload = hasOpened
        hasOpened = true
        reportQualities(of: playback)
        player.isLoading = nil
        if isReload {
            player.videoSource = nil
        } else {
            // a projection keeps the player's shape: the window looks into it
            if let ratio = playback.eyeAspectRatio {
                player.handleAspectRatio(ratio)
            }
            withAnimation { player.unstarted = false }
            player.endVideoTransition()
            player.handleAutoStart(nil)
            if let video = player.video, let duration = playback.duration, duration > 0 {
                VideoService.updateDurationAndChapters(video, duration: duration)
            }
            player.handleChapterRefresh()
        }
        if player.isPlaying {
            play()
        } else {
            NowPlayingCenter.shared.update(for: self)
        }
    }

    /// For the player menu, like the native player's: Auto, then each quality the device plays.
    private func reportQualities(of playback: SpatialPlayback) {
        player.availableVideoQualities = StreamQualityHelper.menuOptions(playback.session.qualities)
        let height = loadedVideoId.map(maxHeight) ?? 0
        player.reportVideoQuality(StreamQualityHelper.menuHeight(forCap: height, in: player.availableVideoQualities))
    }

    private func reportPosition(_ time: Double, videoId: String, elapsedSeconds: Int) {
        if player.isPlaying {
            player.handlePlayingTick(time)
            if elapsedSeconds % Const.updateDbTimeSeconds == 0 {
                StatsService.shared.handleVideoTimeUpdate(videoId: videoId, time: time)
            }
            if elapsedSeconds % Const.elapsedTimePersistSeconds == 0 {
                player.updateElapsedTime(time)
            }
        } else if player.currentTime != time {
            player.currentTime = time
        }
    }

    private func persistPosition() {
        guard let playback, let videoId = loadedVideoId, hasOpened else { return }
        let seconds = playback.position
        player.updateElapsedTime(seconds, videoId: videoId)
        StatsService.shared.handleVideoTimeUpdate(videoId: videoId, time: seconds, isPause: true)
    }
}

// MARK: - Interruptions and failures

extension SpatialPlayerBackend {
    private func observeInterruptions() {
        interruptionTask = Task { [weak self] in
            for await interruption in PlayerAudioSession.interruptions {
                guard let self, !Task.isCancelled else { return }
                Log.player.info("spatial: interruption \(String(describing: interruption))")
                switch interruption {
                case .began:
                    resumesAfterInterruption = player.isPlaying
                    PlayerAudioSession.noteDeactivatedBySystem()
                    player.pause()
                case .endedShouldResume:
                    if resumesAfterInterruption { player.play() }
                    resumesAfterInterruption = false
                case .ended:
                    resumesAfterInterruption = false
                }
            }
        }
    }

    private func handleFailure(of playback: SpatialPlayback, videoId: String) {
        // what each stream that was tried ran into, not only that none played
        let reasons = [playback.session.error ?? "no stream played"] + playback.session.attempts
        let reason = reasons.joined(separator: "; ")
        if reason.contains("status(403)"), renewedVideoId != videoId {
            renewStreams(videoId, reason: reason)
        } else {
            manager.playbackFailed(videoId, reason: reason)
        }
    }

    /// Refused streams (403) can come with the visitor ID of the response: once per video, a new
    /// response with a new one, from where it was, before falling back to 2D.
    private func renewStreams(_ videoId: String, reason: String) {
        Log.player.info("spatial: \(videoId) streams refused, fetching them anew: \(reason)")
        renewedVideoId = videoId
        resumeAfterReload()
        unload()
        player.isLoading = Date()
        let manager = manager
        Task {
            await manager.renewStreams(videoId)
            guard player.video?.youtubeId == videoId, manager.plays3D(videoId) else { return }
            player.isLoading = nil
            cueVideo()
        }
    }
}

// MARK: - Now Playing

extension SpatialPlayerBackend: NowPlayingSource {
    var nowPlayingElapsed: Double { nowPlayingPlayhead }
    var nowPlayingPlayhead: Double { playback?.position ?? player.currentTime ?? 0 }
    var nowPlayingSpeed: Double { player.playbackSpeed }

    func remoteSeek(to time: Double) {
        Log.player.info("spatial: remote seek to \(Int(time))s")
        seek(to: time)
    }
}
#endif
