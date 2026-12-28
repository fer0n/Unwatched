//
//  BackgroundMonitor.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

#if os(iOS)
/// Manages the playback behavior of media when the app transitions
/// between foreground and background states.
///
/// ## Prevent auto play when re-opening the app
/// Workaround for YouTube player automatically starting playback when play/pause
/// was used while the app was in the background.
///
/// ## Enable background audio
///  Resumes a video when leaving the app or locking the screen, or stops it, according to user preference.
///
@MainActor
class BackgroundMonitor {
    static var inBackground = true
    static var forcePlay = false
    static var forcePlayResetTask: Task<Void, Never>?
    static var forcePause = false
    static var stopTask: Task<Void, Never>?

    /// AVKit may only report PiP after the app was backgrounded.
    private static let pipStartTimeout: Double = 1

    static var isEnabled: Bool {
        Const.backgroundPlayback.bool ?? true
    }

    static func handleActive() {
        stopTask?.cancel()
        stopTask = nil
        forcePause = false
        forcePlay = false
        inBackground = false
    }

    static func handleInactive() {
        if inBackground {
            forcePause = true
        }
    }

    static func handleBackground() {
        let leftForeground = !inBackground
        inBackground = true
        guard isEnabled else {
            if leftForeground {
                stopPlayback()
            }
            return
        }
        forcePlay = true
        forcePlayResetTask?.cancel()
        forcePlayResetTask = Task {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {}
            Log.refresh.info("BackgroundMonitor: forcePlay false")
            forcePlay = false
        }
    }

    static func handlePlay() {
        if forcePause {
            Log.refresh.info("BackgroundMonitor: pause()")
            PlayerManager.shared.pause()
        }
    }

    static func handlePause() {
        if forcePlay && isEnabled {
            Log.refresh.info("BackgroundMonitor: play()")
            Task {
                PlayerManager.shared.play()
            }
        }
    }

    static func stopPlayback(_ player: PlayerManager = .shared) {
        stopTask?.cancel()
        let isForListening = player.video?.isPodcast == true || player.isAudioOnly
        guard !isForListening else { return }
        guard Const.pipAutoEnable.bool ?? true else {
            pauseUnlessShownElsewhere(player)
            return
        }
        stopTask = Task {
            try? await Task.sleep(for: .seconds(pipStartTimeout))
            guard !Task.isCancelled else { return }
            pauseUnlessShownElsewhere(player)
        }
    }

    private static func pauseUnlessShownElsewhere(_ player: PlayerManager) {
        guard player.isPlaying || player.isLoading != nil,
              !player.pipEnabled,
              !AirPlayRoute.isActive,
              !NowPlayingCenter.shared.isCarPlayActive else { return }
        Log.player.info("BackgroundMonitor: background playback is off, pausing")
        player.pause()
    }

    // # Force play: close app into background/Lock screen with app open
    // - scenePhase: background
    // → forcePlay = true
    // - >pause
    // → forcePlay = false (timeout)
    // - PLAY
    //
    // # Force pause: unlock screen with paused video/Open app from background
    // - scenePhase: inactive
    // → forcePause = true
    // - >play
    // - scenePhase: active
    // → forcePause = false
}
#endif
