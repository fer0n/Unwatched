//
//  PlayerSwitchManager.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

/// Keeps the outgoing player playing while the incoming one loads, so switching between the native and the web player
/// doesn't leave a gap.
@MainActor
@Observable
final class PlayerSwitchManager {
    static let shared = PlayerSwitchManager()

    /// How long to keep the outgoing player before switching anyway; past this the incoming player
    /// shows its own loading state.
    private static let warmupTimeout: Double = 5

    /// How long the adopted page may stay covered while it gets going.
    private static let takeOverTimeout: Double = 3

    /// What the setting resolves to, once a warming switch has committed.
    private(set) var selectedType: PlayerTypeSetting
    private(set) var target: PlayerTypeSetting?
    /// A warmed web page is taking over from the native player: it covers itself with the
    /// thumbnail until it plays, and the outgoing player leaves the audio session alone.
    private(set) var isTakingOver = false

    @ObservationIgnored private var warmupTask: Task<Void, Never>?
    /// The tag whose player type was last applied, so a manual switch sticks for the rest of that tag's videos.
    @ObservationIgnored private var playerTypeTagId: PersistentIdentifier?
    @ObservationIgnored private var takeOverTask: Task<Void, Never>?

    /// What's on screen: a podcast episode has no YouTube page to embed and always plays natively.
    var activeType: PlayerTypeSetting {
        PlayerManager.shared.video?.isPodcast == true ? .native : selectedType
    }

    var isSwitching: Bool {
        target != nil
    }

    /// The native player owns playback: on screen, or warming up to take over.
    var nativeIsCurrent: Bool {
        activeType.playsNatively || target?.playsNatively == true
    }

    private init() {
        selectedType = PlayerTypeSetting.stored
    }

    /// Entry point for every `Const.playerType` change, and for catching up on one that was made
    /// while no player view was around to notice it.
    func handleSettingChanged() {
        let type = PlayerTypeSetting.stored
        guard type != target, target != nil || type != selectedType else {
            return
        }
        stopWarmup()

        let player = PlayerManager.shared
        guard type.usesWebPlayer != selectedType.usesWebPlayer,
              !player.wants3D,
              player.video?.isPodcast == false,
              player.isPlaying,
              player.isLoading == nil else {
            settle(on: type)
            return
        }

        Log.player.info("playerSwitch: warming up \(type.rawValue)")
        target = type
        warmupTask = Task { [weak self] in
            let ready = await Self.warmUp(for: type)
            guard !Task.isCancelled else {
                return
            }
            await self?.captureExactPosition()
            guard !Task.isCancelled else {
                return
            }
            Log.player.info("playerSwitch: committing \(type.rawValue), warm: \(ready)")
            self?.commit(type)
        }
    }

    /// Aborts a warming switch and puts the setting back to what's actually playing.
    func cancel() {
        guard let target else {
            return
        }
        Log.player.info("playerSwitch: cancelled \(target.rawValue)")
        stopWarmup()
        UserDefaults.standard.set(selectedType.rawValue, forKey: Const.playerType)
    }

    /// Uncovering is driven by `player.unstarted`; the timeout is only there for a takeover that
    /// never gets going.
    private func beginTakeOver() {
        takeOverTask?.cancel()
        isTakingOver = true
        takeOverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.takeOverTimeout))
            guard !Task.isCancelled else {
                return
            }
            self?.isTakingOver = false
        }
    }

    /// Like `applyTagContinuousPlay`; run before `handleVideoChanged`.
    func applyTagPlayerType(for video: Video?) {
        guard let video, !video.isPodcast else { return }
        guard let tag = Tag.playerTypeTag(for: video), let type = tag.playerType else {
            playerTypeTagId = nil
            return
        }
        // a stand-in for a failed embed or for background playback holds until it reverts
        guard tag.persistentModelID != playerTypeTagId, !PlayerManager.shared.nativeFallbackActive else { return }
        if type.playsNatively, !PlayerTypeSetting.stored.playsNatively, YoutubeBlockStore.shared.isActive {
            playerTypeTagId = nil
            Log.player.info("playerSwitch: YouTube is blocking the native player, ignoring the tag's \(type.rawValue)")
            return
        }
        playerTypeTagId = tag.persistentModelID
        guard type != PlayerTypeSetting.stored else { return }
        Log.player.info("playerSwitch: tag picks \(type.rawValue)")
        PlayerTypeSetting.select(type)
        handleSettingChanged()
    }

    /// A new video reloads either player anyway: nothing left to warm up for or hand over.
    func handleVideoChanged() {
        guard let target else {
            return
        }
        stopWarmup()
        setSelected(target)
    }

    private func commit(_ type: PlayerTypeSetting) {
        if PlayerManager.shared.wants3D {
            stopWarmup()
            settle(on: type)
            return
        }
        warmupTask = nil
        target = nil
        if type.usesWebPlayer {
            // before the swap, so the outgoing player knows not to tear the audio session down
            beginTakeOver()
        }
        let player = PlayerManager.shared
        // A warmed page starting takes the audio session, which pauses the outgoing player — that
        // pause is the switch's own doing. Any other one is the user's and stands, which means
        // handing over paused rather than letting the warmed page resume behind them.
        let handoverPause = WebPlayerWarmup.shared.startedWhileLivePlaying
        if !player.isPlaying && !handoverPause {
            WebPlayerWarmup.shared.pauseWarmed()
        }
        player.handleHotSwap()
        if handoverPause {
            player.previousIsPlaying = true
        }
        settle(on: type)
    }

    /// Puts `type` on screen and points it at the current video. The cue is the only trigger a
    /// switch that lands *after* the video was set gets — the incoming player's `onChange` already
    /// fired and was skipped for not being current. Both engines drop it if they're on the video.
    private func settle(on type: PlayerTypeSetting) {
        #if os(visionOS)
        let manager = SpatialVideoManager.shared
        let videoId = PlayerManager.shared.video?.youtubeId
        manager.handOver(videoId, playing3D: manager.wants3D(videoId), audioMode: type == .audio) { setSelected(type) }
        #else
        setSelected(type)
        #endif
        PlayerManager.shared.backend.cueVideo()
    }

    /// Going to or from the audio changes the layout.
    private func setSelected(_ type: PlayerTypeSetting) {
        guard (type == .audio) != (selectedType == .audio) else {
            selectedType = type
            return
        }
        withAnimation {
            selectedType = type
        }
        PlayerManager.shared.handleAudioModeChanged()
    }

    /// Both engines only report `currentTime` once a second.
    private func captureExactPosition() async {
        let player = PlayerManager.shared
        let exact = selectedType.usesWebPlayer
            ? await WebPlayerBackend.shared.readPosition()
            : player.precisePosition?()
        if let exact {
            player.currentTime = exact
        }
    }

    private func stopWarmup() {
        let abandonedTarget = target
        target = nil
        takeOverTask?.cancel()
        isTakingOver = false
        warmupTask?.cancel()
        warmupTask = nil
        WebPlayerWarmup.shared.cancel()
        // only what this warm-up put there: otherwise it would throw away the next-up video the
        // native player is prefetching
        if abandonedTarget?.playsNatively == true {
            AVPlayerPrefetchManager.shared.cancelAll()
        }
    }

    /// Loads the incoming player far enough that taking over won't stall. What it warmed up stays
    /// around to be adopted either way; the result only says whether it got there in time.
    private static func warmUp(for type: PlayerTypeSetting) async -> Bool {
        let player = PlayerManager.shared
        guard let videoId = player.video?.youtubeId else {
            return false
        }
        let startAt = player.currentTime ?? player.getStartPosition()

        if type.playsNatively {
            return await AVPlayerPrefetchManager.shared.warmUp(
                videoId: videoId,
                at: startAt,
                timeout: warmupTimeout
            )
        }
        return await WebPlayerWarmup.shared.warmUp(
            videoId: videoId,
            startAt: startAt,
            setting: type,
            timeout: warmupTimeout
        )
    }
}
