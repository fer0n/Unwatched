//
//  WatchAudioPlayer+AudioSession.swift
//  UnwatchedWatch
//

import AVFoundation
import UnwatchedShared

extension WatchAudioPlayer {
    /// watchOS routes long-form audio itself — to whatever the wearer is listening on, or to the
    /// watch's own speaker — but only through `activate(options:)`. `setActive(true)` is documented
    /// as the wrong call under `.longFormAudio`: it skips the route picker the system puts up when
    /// it cannot choose an output on its own, and background audio is granted on the strength of
    /// that activation, so playing without it means silence as soon as the wrist drops.
    ///
    /// Activation is therefore also a point where the user can say no — by dismissing the picker —
    /// which is why this reports back rather than firing and forgetting.
    func activateSession() async -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            // `.spokenAudio` is what makes AirPods' Conversation Awareness duck this rather than
            // pause it, and it is the right description of the content either way.
            try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
            return try await session.activate()
        } catch {
            Log.player.error("audio session failed: \(error)")
            errorMessage = String(localized: "watchNoAudioRoute")
            return false
        }
    }
}
