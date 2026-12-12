//
//  PlayerView+Spatial.swift
//  Unwatched
//

import SwiftUI

extension PlayerView {
    /// A 3D video playing in 3D, which takes the player's place whatever the player type.
    var plays3D: Bool {
        #if os(visionOS)
        SpatialVideoManager.shared.plays3D(player.video?.youtubeId)
        #else
        false
        #endif
    }
}

extension View {
    /// visionOS: finds out whether the current video is 3D, while the regular player starts
    /// loading it.
    func spatialVideoSupport() -> some View {
        #if os(visionOS)
        modifier(SpatialVideoSupport())
        #else
        self
        #endif
    }
}

#if os(visionOS)
private struct SpatialVideoSupport: ViewModifier {
    @Environment(PlayerManager.self) var player

    func body(content: Content) -> some View {
        content
            .task(id: player.video?.youtubeId) {
                if let videoId = player.video?.youtubeId, player.video?.isAudioOnly != true {
                    SpatialVideoManager.shared.probe(videoId)
                }
            }
    }
}
#endif
