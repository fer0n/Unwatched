//
//  PlayerManager+Fallback.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Standing in for an embed that refused to play, and putting things back afterwards.
extension PlayerManager {

    /// Marks that `Const.playerType` holds a fallback pick rather than the user's own. Kept in
    /// `UserDefaults` rather than in memory because the restore only runs on the next video: a
    /// session killed before then would otherwise strand the setting on `.native` for good.
    /// Transient state, so it stays out of the `Codable` representation.
    var nativeFallbackActive: Bool {
        get { UserDefaults.standard.bool(forKey: Const.nativeFallbackActive) }
        set { UserDefaults.standard.set(newValue, forKey: Const.nativeFallbackActive) }
    }

    /// Master switch for every stand-in below; off means never moving off the picked player.
    static var nativeFallbackEnabled: Bool {
        Const.nativePlayerFallback.bool ?? true
    }

    /// Swaps the embedded iframe for the full youtube.com watch page, staying on the web player.
    /// `resetVideoIndependentValues` clears `embeddingDisabled` again on the next video.
    ///
    /// `forceResume` starts the page even though nothing was playing, for a caller whose own
    /// playback attempt this continues.
    @MainActor
    func swapToWebsitePlayer(forceResume: Bool = false) {
        isLoading = Date()
        previousIsPlaying = forceResume || videoSource == .userInteraction ? true : isPlaying
        videoSource = .errorSwap
        withAnimation {
            pause()
            embeddingDisabled = true
        }
    }

    #if os(iOS)
    /// Puts the player type back to what the user picked after the native player stood in for a
    /// failed embed. Returns whether it actually swapped the player back.
    @MainActor
    @discardableResult
    func revertNativeFallback() -> Bool {
        guard nativeFallbackActive else { return false }
        // still needed there, so it holds until the first video change back in the foreground
        guard !BackgroundMonitor.inBackground else { return false }
        nativeFallbackActive = false
        // a player the user picked since stands
        guard PlayerTypeSetting.stored == .native else { return false }
        restorePickedPlayer()
        return true
    }

    /// Switches back to the player type the fallback replaced.
    @MainActor
    func restorePickedPlayer() {
        UserDefaults.standard.set(PlayerTypeSetting.storedPrevious.rawValue, forKey: Const.playerType)
        PlayerSwitchManager.shared.handleSettingChanged()
        // after the switch, so the audio session is handed over; podcasts stay native
        if !PlayerSwitchManager.shared.nativeIsCurrent {
            AVPlayerViewModel.shared.cleanup()
        }
    }

    /// The same revert at launch, where there is no player to swap yet and no `PlayerSwitchManager`
    /// to notify — it reads the restored setting when it first comes up. Run before the video is.
    @MainActor
    static func revertNativeFallbackOnLaunch() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Const.nativeFallbackActive) else { return }
        defaults.set(false, forKey: Const.nativeFallbackActive)
        guard PlayerTypeSetting.stored == .native else { return }
        Log.player.info("nativeFallback: reverting on launch")
        defaults.set(PlayerTypeSetting.storedPrevious.rawValue, forKey: Const.playerType)
    }

    @MainActor
    func startNativeFallback() {
        PlayerTypeSetting.select(.native)
        nativeFallbackActive = true
        PlayerSwitchManager.shared.handleSettingChanged()
    }

    /// Returns whether the native player took over, or already had.
    @MainActor
    func standInWithNativePlayer(evenIfBlocked: Bool = false) -> Bool {
        guard !PlayerTypeSetting.stored.playsNatively else { return true }
        guard Self.nativeFallbackEnabled else { return false }
        let canUsePage = !evenIfBlocked && !BackgroundMonitor.inBackground
        if canUsePage, YoutubeBlockStore.shared.isActive {
            Log.player.info("nativeFallback: YouTube is blocking the native player, not switching to it")
            return false
        }
        Log.player.info("nativeFallback: the web player failed, switching to the native player")
        startNativeFallback()
        return true
    }

    /// Hands a video set in the background to the native player: the web player is a `WKWebView`
    /// and can't load a new one without a screen, so continuous play would go quiet.
    /// `.playWhenReady` is left out — `BackgroundPlaybackManager` switches itself.
    @MainActor
    func switchToNativeForBackgroundPlayback(_ source: VideoSource?) {
        guard BackgroundMonitor.inBackground,
              Self.nativeFallbackEnabled,
              source == .continuousPlay || source == .nextUp || source == .userInteraction,
              !PlayerTypeSetting.stored.playsNatively,
              video?.isPodcast != true else {
            return
        }
        Log.player.info("nativeFallback: background video change, switching to the native player")
        startNativeFallback()
    }
    #endif
}
