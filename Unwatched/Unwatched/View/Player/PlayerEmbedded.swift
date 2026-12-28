//
//  PlayerEmbedded.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Hosts every web-based player variant. They share one `PlayerWebView` so switching doesn't
/// reload the page — so variant differences have to be values passed to always-applied modifiers,
/// never conditional modifiers, which would change identity and rebuild the web view.
struct PlayerEmbedded: View {
    @AppStorage(Const.isFakePip) var isFakePip = false

    @Environment(SheetPositionReader.self) var sheetPos
    @Environment(NavigationManager.self) var navManager
    @Environment(PlayerManager.self) var player
    @Environment(FullscreenVideoLayout.self) private var videoLayout: FullscreenVideoLayout?

    @Binding var autoHideVM: AutoHideVM
    @Binding var overlayVM: OverlayFullscreenVM

    var handleVideoEnded: () -> Void
    var handleSwipe: (SwipeDirecton) -> Void
    var showFullscreenControls: Bool
    var landscapeFullscreen: Bool
    var showEmbeddedThumbnail: Bool
    var hideMiniPlayer: Bool
    var handleMiniPlayerTap: () -> Void
    /// YouTube's overlay is blocked and the app's own controls are shown instead.
    var customUI: Bool

    @State private var switchManager = PlayerSwitchManager.shared

    /// 16:9 at the mini player's height.
    private static let miniPlayerWidth: CGFloat = PlayerView.miniPlayerHeight * 16 / 9

    #if os(iOS)
    @State private var scrubberVM = PlayerScrubberOverlayVM()
    @State private var videoZoom: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var isTwoFingerGesturing = false
    #endif

    var body: some View {
        MiniPlayerLayout(hideMiniPlayer: hideMiniPlayer,
                         handleMiniPlayerTap: handleMiniPlayerTap,
                         miniPlayerWidth: Self.miniPlayerWidth) {
            ZStack {
                webPlayer
            }
            .frame(maxHeight: landscapeFullscreen && !hideMiniPlayer ? .infinity : nil)
            .frame(maxWidth: !landscapeFullscreen && !hideMiniPlayer ? .infinity : nil)
            .frame(width: !hideMiniPlayer ? Self.miniPlayerWidth : nil,
                   height: !hideMiniPlayer ? PlayerView.miniPlayerHeight : nil)
            .padding(.leading, !hideMiniPlayer ? PlayerView.miniPlayerHorizontalPadding : 0)
            #if os(macOS)
            .padding(.horizontal, isFakePip ? 0 : 5)
            #endif
        }
        #if os(iOS)
        .onChange(of: player.video?.youtubeId) { resetZoom() }
        .onChange(of: customUI) { resetZoom() }
        .onChange(of: videoLayout?.widePortrait) { resetZoom() }
        .playerScrubberSync(scrubberVM, landscapeFullscreen: landscapeFullscreen)
        #endif
    }

    @ViewBuilder
    var webPlayer: some View {
        PlayerWebView(
            overlayVM: $overlayVM,
            autoHideVM: $autoHideVM,
            onVideoEnded: handleVideoEnded,
            handleSwipe: handleSwipe
        )
        .aspectRatio(player.videoAspectRatio, contentMode: .fit)
        #if os(iOS)
        // Keep the page out of the touch path, including the part drawn beyond its original frame.
        .allowsHitTesting(videoLayout?.widePortrait != true)
        .overlay {
            customUIOverlay {
                ScrubberThumbnailOverlay()
            }
        }
        .clipShape(ZoomedVideoClip(unbounded: false))
        .scaleEffect(customControlsActive ? videoZoom : 1.0)
        .offset(customControlsActive ? panOffset : .zero)
        #elseif os(visionOS)
        .overlay {
        ScrubberThumbnailOverlay()
        }
        #endif
        .clipShape(ZoomedVideoClip(unbounded: fillsScreen))
        #if os(iOS)
        .modifier(PlayerGestureOverlay(
            handleSwipe: handleSwipe,
            onTap: scrubberVM.handleTap,
            onDoubleTap: scrubberVM.handleSeek,
            onChapterSwipe: scrubberVM.showBriefly,
            isExternallyPinching: isTwoFingerGesturing,
            enabled: customControlsActive
        ))
        .modifier(ZoomPanModifier(
            zoom: $videoZoom,
            offset: $panOffset,
            isGesturing: $isTwoFingerGesturing,
            enabled: customUI,
            canFillScreen: true
        ))
        #elseif os(visionOS)
        .modifier(PlayerGestureOverlay())
        #endif
        .overlay {
            FullscreenOverlayControls(
                overlayVM: $overlayVM,
                videoEnded: player.videoEnded,
                enabled: customUI ? hideMiniPlayer : showFullscreenControls,
                show: showOverlay
            )
        }
        .overlay {
            // the custom UI has no use for it outside a takeover, and it loads an image
            if !customUI || switchManager.isTakingOver {
                ThumbnailPlaceholder(
                    imageUrl: player.video?.displayThumbnailUrl,
                    hideMiniPlayer: hideMiniPlayer,
                    handleMiniPlayerTap: handleMiniPlayerTap
                )
                .opacity(showThumbnail ? 1 : 0)
                .allowsHitTesting(showThumbnail)
                .animation(.easeOut(duration: 0.3), value: showThumbnail)
            }
        }
        .transitionCover(isMiniPlayer: !hideMiniPlayer)
        .overlay {
            if !hideMiniPlayer {
                Color.tappableClear
                    .onTapGesture {
                        handleMiniPlayerTap()
                    }
            }
        }
        #if os(iOS)
        .overlay(alignment: .bottom) {
            customUIOverlay {
                PlayerScrubberOverlay(vm: scrubberVM)
            }
        }
        #endif
    }

    #if os(iOS)
    /// The app's own controls: only built for the custom UI, and only shown full screen.
    @ViewBuilder
    private func customUIOverlay<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if customUI {
            content()
                .opacity(hideMiniPlayer ? 1 : 0)
        }
    }
    #endif

    /// Also covers an adopted page until it plays: it still shows YouTube's poster at that point.
    private var showThumbnail: Bool {
        (!customUI && showEmbeddedThumbnail)
            || (switchManager.isTakingOver && player.unstarted)
    }

    private var showOverlay: Bool {
        landscapeFullscreen
            || (!customUI && player.tallFullscreenActive)
            || (!sheetPos.isMinimumSheet && navManager.showMenu)
            || navManager.playerTab == .chapterDescription
    }

    private var fillsScreen: Bool {
        #if os(iOS)
        customControlsActive && videoLayout?.canFill == true
        #else
        false
        #endif
    }

    #if os(iOS)
    /// Zoom and the tap/swipe gestures belong to the custom UI, and only full screen.
    private var customControlsActive: Bool {
        customUI && hideMiniPlayer
    }

    private func resetZoom() {
        videoZoom = 1.0
        panOffset = .zero
    }
    #endif
}
