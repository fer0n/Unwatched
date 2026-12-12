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
    @ObservationIgnored private var endReported = false
    @ObservationIgnored private var failureReported = false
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
        self.playback = playback
        player.isLoading = Date()
        player.precisePosition = { [weak playback] in playback?.position }
        let manager = manager
        playback.start(videoID: videoId, startAt: startAt, shouldPlay: false) {
            try await manager.response(for: videoId)
        }
        startTicking(videoId: videoId)
    }

    func play() {
        guard let playback, playback.phase != .loading else { return }
        PlayerAudioSession.activate()
        playback.play()
    }

    func pause() {
        guard let playback else { return }
        playback.pause()
        persistPosition()
    }

    func stop() {
        playback?.pause()
    }

    func seek(to time: Double) {
        guard let playback else { return }
        endReported = false
        playback.seek(to: time)
        player.currentTime = time
    }

    func setRate(_ rate: Double) {
        playback?.rate = Float(player.playbackSpeed)
    }

    /// RealityKit's surface has no picture in picture.
    func setPip(_ enabled: Bool) {}

    // MARK: - Lifecycle

    /// The view is gone: the 3D video stops here, whoever plays next loads on their own.
    func unload() {
        tickTask?.cancel()
        tickTask = nil
        guard let playback else { return }
        persistPosition()
        playback.stop()
        self.playback = nil
        loadedVideoId = nil
        player.precisePosition = nil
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
            // what each stream that was tried ran into, not only that none played
            let reasons = [playback.session.error ?? "no stream played"] + playback.session.attempts
            manager.playbackFailed(videoId, reason: reasons.joined(separator: "; "))
        case .ended:
            guard !endReported else { return }
            endReported = true
            persistPosition()
            onVideoEnded()
        case .playing, .paused:
            if player.isLoading != nil {
                handOverToPlayback(playback)
            }
            if playback.isInterrupted, player.isPlaying {
                player.reportPaused()
            }
            guard fullSecond else { return }
            reportPosition(playback.position, videoId: videoId, elapsedSeconds: count / Self.ticksPerSecond)
        }
    }

    /// Loaded: the same steps the native player takes once its item is ready.
    private func handOverToPlayback(_ playback: SpatialPlayback) {
        Log.player.info("spatial: playing \(playback.summary)")
        // a projection keeps the player's shape: the window looks into it
        if let ratio = playback.eyeAspectRatio {
            player.handleAspectRatio(ratio)
        }
        player.isLoading = nil
        withAnimation { player.unstarted = false }
        player.handleAutoStart(nil)
        if player.isPlaying {
            play()
        }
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
        guard let playback, let videoId = loadedVideoId, playback.phase != .loading else { return }
        let seconds = playback.position
        player.updateElapsedTime(seconds, videoId: videoId)
        StatsService.shared.handleVideoTimeUpdate(videoId: videoId, time: seconds, isPause: true)
    }
}
#endif
