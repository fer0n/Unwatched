//
//  PlayerView+Spatial.swift
//  Unwatched
//

import SwiftUI

extension PlayerManager {
    /// A 3D video playing in 3D, which takes the player's place whatever the player type.
    @MainActor
    var plays3D: Bool {
        #if os(visionOS)
        SpatialVideoManager.shared.plays3D(video?.youtubeId)
        #else
        false
        #endif
    }

    @MainActor
    var wants3D: Bool {
        #if os(visionOS)
        SpatialVideoManager.shared.wants3D(video?.youtubeId)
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

extension View {
    /// visionOS: the tab bar, an ornament of its own outside the window's content, disappears with
    /// the window while the immersive space is open. Only a tab's own content can hide it.
    func spatialHidesTabBar() -> some View {
        #if os(visionOS)
        modifier(SpatialTabBarVisibility())
        #else
        self
        #endif
    }
}

#if os(visionOS)
private struct SpatialVideoSupport: ViewModifier {
    @Environment(PlayerManager.self) var player
    @State private var manager = SpatialVideoManager.shared

    func body(content: Content) -> some View {
        content
            .task(id: manager.prefers3D && !player.audioMode ? player.video?.youtubeId : nil) {
                if !player.audioMode, let video = player.video, video.isAudioOnly != true, !video.isPodcast {
                    manager.probe(video.youtubeId)
                }
            }
    }
}
#endif
