//
//  PlayerManager+Captions.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

extension PlayerManager {
    @MainActor
    var showsCaptionControls: Bool {
        #if os(visionOS)
        // the 3D player shows its own (SpatialCaptions)
        if SpatialVideoManager.shared.plays3D(video?.youtubeId) { return SpatialCaptions.shared.isAvailable }
        #endif
        guard captions != nil, PlayerSwitchManager.shared.activeType.usesWebPlayer, let video else { return false }
        return TranscriptDescriptionSelection.canHaveTranscript(
            video, isCurrentVideo: true, transcriptUrl: transcriptUrl
        )
    }

    @MainActor
    var captionsOn: Bool {
        #if os(visionOS)
        if SpatialVideoManager.shared.plays3D(video?.youtubeId) { return SpatialCaptions.shared.isOn }
        #endif
        return captions?.selected != nil
    }

    /// The web player's caption languages to choose from; the 3D player only turns its own on and off.
    @MainActor
    var captionLanguages: CaptionReport? {
        #if os(visionOS)
        if SpatialVideoManager.shared.plays3D(video?.youtubeId) { return nil }
        #endif
        return captions
    }

    /// Empty turns them off.
    @MainActor
    func setCaptions(_ languageCode: String) {
        WebPlayerBackend.shared.setCaptions(languageCode)
    }

    @MainActor
    @discardableResult
    func toggleCaptions() -> Bool {
        #if os(visionOS)
        if SpatialVideoManager.shared.plays3D(video?.youtubeId) {
            SpatialCaptions.shared.isOn.toggle()
            return SpatialCaptions.shared.isOn
        }
        #endif
        let isOn = !captionsOn
        WebPlayerBackend.shared.toggleCaptions()
        return isOn
    }
}
