//
//  SpatialPlayerView.swift
//  Unwatched
//

#if os(visionOS)
import SwiftUI
import UnwatchedShared
import UnwatchedSpatial

/// The player for a 3D video: the stereo surface in place of the native player's, with the same
/// controls around it (see `AVPlayerView`).
struct SpatialPlayerView: View {
    @Environment(PlayerManager.self) var player

    var handleVideoEnded: () -> Void
    var handleSwipe: (SwipeDirecton) -> Void
    var hideMiniPlayer: Bool
    var handleMiniPlayerTap: () -> Void
    var showOverlay: Bool
    var landscapeFullscreen: Bool

    @State private var backend = SpatialPlayerBackend.shared
    @State private var immersion = SpatialImmersion.shared
    @State private var overlayVM = OverlayFullscreenVM.shared
    @State private var scrubberVM = PlayerScrubberOverlayVM()
    @State private var ownerToken = UUID()
    @AppStorage(Const.hideControlsFullscreen) private var hideControlsFullscreen = false

    var body: some View {
        MiniPlayerLayout(hideMiniPlayer: hideMiniPlayer,
                         handleMiniPlayerTap: handleMiniPlayerTap,
                         miniPlayerWidth: PlayerView.miniPlayerHeight * player.surfaceAspectRatio) {
            if hideMiniPlayer {
                surface
                    .transitionCover(player.transitionCovered)
                    .modifier(PlayerGestureOverlay(
                        handleSwipe: handleSwipe,
                        onTap: scrubberVM.handleTap,
                        onDoubleTap: scrubberVM.handleSeek,
                        onChapterSwipe: scrubberVM.showBriefly,
                        enabled: true
                    ))
                    .overlay {
                        FullscreenOverlayControls(
                            overlayVM: $overlayVM,
                            videoEnded: player.videoEnded,
                            enabled: hideMiniPlayer,
                            show: showOverlay
                        )
                        .inFrontOfStereoSurface()
                    }
                    .overlay {
                        PlayerLoadingTimeout(spinnerDelay: 1, reloadOnTimeout: false)
                    }
                    .overlay(alignment: .bottom) {
                        PlayerScrubberOverlay(vm: scrubberVM)
                    }
            } else {
                surface
                    .frame(width: PlayerView.miniPlayerHeight * player.surfaceAspectRatio,
                           height: PlayerView.miniPlayerHeight)
                    .transitionCover(player.transitionCovered)
                    .padding(.leading, PlayerView.miniPlayerHorizontalPadding)
                    .overlay {
                        Color.tappableClear
                            .onTapGesture { handleMiniPlayerTap() }
                    }
            }
        }
        .task { backend.onVideoEnded = handleVideoEnded }
        .onChange(of: player.video?.youtubeId, initial: true) {
            backend.takeOwnership(ownerToken)
            backend.cueVideo()
        }
        .playerScrubberSync(scrubberVM, landscapeFullscreen: landscapeFullscreen)
        .onDisappear {
            backend.releaseOwnership(ownerToken)
        }
    }

    private var surface: some View {
        Group {
            if let playback = backend.playback {
                SpatialPlaybackSurface(playback: playback, cornerRadius: cornerRadius,
                                       isShownImmersive: immersion.isOpen,
                                       caption: AnyView(SpatialCaptionText(fontSize: 26)),
                                       onPresentationTimeout: backend.presentationTimedOut)
                    .overlay {
                        if immersion.isOpen, playback.isImmersive {
                            Text("spatialPlayingImmersive")
                                .foregroundStyle(.secondary)
                        }
                    }
            } else {
                Color.black
                    .clipShape(surfaceShape)
            }
        }
        .aspectRatio(player.surfaceAspectRatio, contentMode: .fit)
        .overlay {
            if player.isLoading != nil {
                ThumbnailPlaceholder(
                    imageUrl: UrlService.getImageUrl(player.video?.displayThumbnailUrl, .max),
                    hideMiniPlayer: hideMiniPlayer,
                    handleMiniPlayerTap: handleMiniPlayerTap
                )
                .clipShape(surfaceShape)
                .transition(.opacity.animation(.easeOut(duration: 0.3)))
            }
        }
    }

    /// The corners the 2D player shows. In fullscreen the video fills the player window, whose
    /// rounding cuts them; RealityKit content isn't cut by it, so the portal rounds them as much.
    /// Next to the sidebar the video sits inside the window, rounded like the player's surfaces.
    private var cornerRadius: CGFloat {
        hideControlsFullscreen ? Self.windowCornerRadius : Const.videoPlayerCornerRadius
    }

    /// visionOS has no API for a window's corner radius; this matches its default windows.
    private static let windowCornerRadius: CGFloat = 46

    private var surfaceShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }
}

/// Switches a 3D video between 3D and 2D, and a VR video into the immersive space and back, in the
/// player's controls ornament. Only there for videos that offer 3D.
struct SpatialModeButton: View {
    @Environment(PlayerManager.self) var player
    @State private var manager = SpatialVideoManager.shared

    var body: some View {
        if manager.prefers3D, !player.audioMode, let videoId = player.video?.youtubeId, manager.offers3D(videoId) {
            let is3D = manager.plays3D(videoId)
            Button(is3D ? "spatialShow3D" : "spatialShow2D", systemImage: is3D ? "view.3d" : "view.2d") {
                is3D ? manager.show2D(videoId) : manager.show3D(videoId)
            }
            .help(is3D ? "spatialShow2DHelp" : "spatialShow3DHelp")
            if is3D {
                SpatialImmersiveButton()
            }
        }
    }
}
#endif
