//
//  PlayerTransitionCover.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

extension View {
    /// The next video's artwork, shown over the player until that video plays.
    func transitionCover(isMiniPlayer: Bool) -> some View {
        modifier(TransitionCover(isMiniPlayer: isMiniPlayer))
    }

    /// Covers the player from outside, since switching between a podcast and a video rebuilds it elsewhere.
    func playerRebuildCover(isMiniPlayer: Bool, isEnabled: Bool) -> some View {
        modifier(PlayerRebuildCover(isMiniPlayer: isMiniPlayer, isEnabled: isEnabled))
    }
}

private struct TransitionCover: ViewModifier {
    @Environment(PlayerManager.self) private var player
    let isMiniPlayer: Bool

    func body(content: Content) -> some View {
        content
            .overlay {
                TransitionFade(isShown: player.transitionCovered, isMiniPlayer: isMiniPlayer) {
                    SurfaceArtwork(isMiniPlayer: isMiniPlayer)
                }
            }
            .anchorPreference(key: PlayerSurfaceBounds.self, value: .bounds) { $0 }
    }
}

private struct PlayerRebuildCover: ViewModifier {
    /// Until the rebuilt player has settled, its own cover shows the same from there on.
    private static let rebuildDuration = PlayerManager.videoTransitionFade + 0.8

    @Environment(PlayerManager.self) private var player
    let isMiniPlayer: Bool
    let isEnabled: Bool

    @State private var hidesSurfaceRebuild = false

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(PlayerSurfaceBounds.self) { bounds in
                if !isMiniPlayer {
                    TransitionFade(isShown: hidesSurfaceRebuild && bounds != nil, isMiniPlayer: false) {
                        GeometryReader { proxy in
                            if let frame = bounds.map({ proxy[$0] }) {
                                SurfaceArtwork(isMiniPlayer: false)
                                    .frame(width: frame.width, height: frame.height)
                                    .offset(x: frame.minX, y: frame.minY)
                            }
                        }
                    }
                    .transition(.identity)
                }
            }
            .overlay(alignment: .top) {
                ZStack {
                    if isEnabled, isMiniPlayer {
                        TransitionFade(isShown: player.transitionCovered, isMiniPlayer: true) {
                            InlineMiniPlayer(video: player.displayedVideo) { }
                                .background(Color.playerBackgroundColor.ignoresSafeArea(edges: .top))
                        }
                        // the player below grows from exactly what this shows
                        .transition(.asymmetric(insertion: .opacity, removal: .identity))
                    }
                }
                .animation(.easeOut(duration: 0.2), value: isMiniPlayer)
            }
            .onChange(of: player.incomingVideo?.youtubeId) { _, incomingId in
                guard incomingId != nil else { return }
                hidesSurfaceRebuild = isEnabled && !isMiniPlayer && player.transitionMovesPlayer
            }
            .onChange(of: isMiniPlayer) {
                hidesSurfaceRebuild = false
                if isMiniPlayer { player.transitionIsBlack = false }
            }
            .onChange(of: player.transitionCovered) { _, isCovered in
                if !isCovered { hidesSurfaceRebuild = false }
            }
            .task(id: hidesSurfaceRebuild) {
                guard hidesSurfaceRebuild else { return }
                try? await Task.sleep(for: .seconds(Self.rebuildDuration))
                if !Task.isCancelled { hidesSurfaceRebuild = false }
            }
    }
}

private struct PlayerSurfaceBounds: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

private struct TransitionFade<Content: View>: View {
    let isShown: Bool
    let isMiniPlayer: Bool
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .top) {
            if isShown {
                content()
                    // without it, the black behind the artwork shows through halfway
                    .compositingGroup()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: duration), value: isShown)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // resizes along with the player
        .geometryGroup()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The mini player may start growing right away, which the old picture shouldn't be seen doing.
    private var duration: Double {
        isMiniPlayer && isShown
            ? PlayerManager.videoTransitionFade / 2
            : PlayerManager.videoTransitionFade
    }
}

private struct SurfaceArtwork: View {
    @Environment(PlayerManager.self) private var player
    @Environment(FullscreenVideoLayout.self) private var videoLayout: FullscreenVideoLayout?
    let isMiniPlayer: Bool

    var body: some View {
        Color.clear
            .overlay {
                if player.transitionIsBlack, !isMiniPlayer {
                    Color.black
                } else {
                    VideoArtwork(video: player.displayedVideo, isMiniPlayer: isMiniPlayer)
                }
            }
            .animation(.easeInOut(duration: PlayerManager.videoTransitionFade), value: player.transitionIsBlack)
            .clipShape(RoundedRectangle(cornerRadius: Const.videoPlayerCornerRadius, style: .continuous))
            .scaleEffect(videoLayout?.zoom ?? 1)
            .offset(videoLayout?.offset ?? .zero)
    }
}

struct VideoArtwork: View {
    @Environment(PlayerManager.self) private var player
    let video: Video?
    let isMiniPlayer: Bool

    var body: some View {
        PodcastArtwork(imageUrls: video.map(player.artworkUrls) ?? [],
                       isMiniPlayer: isMiniPlayer,
                       badgeSubscription: video.flatMap(player.badgeSubscription),
                       fillsSurface: !(video.map(player.showsArtworkLayout) ?? false))
    }
}
