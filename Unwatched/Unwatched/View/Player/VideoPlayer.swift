//
//  VideoPlayer.swift
//  Unwatched
//

import SwiftUI
import OSLog
import SwiftData
import UnwatchedShared

struct VideoPlayer: View {
    @Environment(PlayerManager.self) var player
    @Environment(SheetPositionReader.self) var sheetPos
    @Environment(NavigationManager.self) var navManager

    @AppStorage(Const.hideControlsFullscreen) var hideControlsFullscreen = false
    @AppStorage(Const.fullscreenControlsSetting) var fullscreenControlsSetting: FullscreenControls = .autoHide
    @AppStorage(Const.isFakePip) var isFakePip = false

    @State var sleepTimerVM = SleepTimerViewModel()
    @State var autoHideVM = AutoHideVM.shared

    var compactSize = false
    var horizontalLayout = false
    var landscapeFullscreen = true
    let hideControls: Bool
    var fold: CGRect?
    @Environment(\.landscapeControlBand) var landscapeControlBand
    @State private var appNotificationVM = AppNotificationVM()
    @Namespace private var surfaceNamespace

    var body: some View {
        let enableHideControls = compactSize && (Device.requiresFullscreenWebWorkaround || Device.isIphone)
        let padding: CGFloat = horizontalLayout ? 3 : 8

        VStack(spacing: 0) {
            #if !os(visionOS)
            if showFullscreenControlsCompactSize && !isFakePip {
                squishyPadding
                PlayButtonSpacer(
                    padding: padding * 2,
                    size: .small
                )
                .layoutPriority(1)
            }
            #endif

            if useBigScreenPodcastLayout {
                PodcastPlayerLayout(
                    playerView: playerView(enableHideControls: enableHideControls, pagedInline: true)
                )
                .zIndex(1)
                .layoutPriority(2)
            } else if !useInlinePlayer {
                playerView(enableHideControls: enableHideControls)
                    .frame(height: videoFold?.minY)
                    .hideCursorOnInactive(
                        after: 2,
                        isEnabled: hideCursorOverVideoEnabled,
                        onChange: { isVisible in
                            autoHideVM.setKeepVisible(isVisible, "hover")
                        }
                    )
                    .playerSurface(in: surfaceNamespace)
                    .zIndex(1)
                    .layoutPriority(2)
                    #if os(visionOS)
                    .modifier(PlayerControlsOrnamentModifier(autoHideVM: $autoHideVM))
                #endif
            }

            #if !os(visionOS)
            if !layoutMode.isFullscreen && !isFakePip {
                if compactSize {
                    if showFullscreenControlsCompactSize {
                        squishyPadding

                        PlayerControls(compactSize: compactSize,
                                       horizontalLayout: horizontalLayout,
                                       enableHideControls: enableHideControls,
                                       hideControls: hideControls,
                                       sleepTimerVM: sleepTimerVM,
                                       minHeight: .constant(nil),
                                       autoHideVM: $autoHideVM)
                            .padding(.vertical, padding)
                    }
                } else {
                    if let videoFold {
                        Color.clear
                            .frame(height: videoFold.height)
                    }
                    PlayerContentView(compactSize: compactSize,
                                      horizontalLayout: horizontalLayout,
                                      enableHideControls: enableHideControls,
                                      hideControls: hideControls,
                                      sleepTimerVM: sleepTimerVM,
                                      inlinePlayer: useInlinePlayer
                                        ? playerView(enableHideControls: enableHideControls,
                                                     pagedInline: true)
                                        : nil,
                                      hideMiniPlayer: hideMiniPlayer,
                                      surfaceNamespace: surfaceNamespace,
                                      autoHideVM: $autoHideVM,
                                      )
                }
            }
            #endif
        }
        .playerRebuildCover(isMiniPlayer: layoutMode == .miniPlayer,
                            isEnabled: !compactSize && !layoutMode.isFullscreen)
        #if os(macOS)
        // above the video and the controls' tab view, which would clip it
        .overlay { ScrubberHoverPreview() }
        #endif
        .appNotificationOverlay(appNotificationVM)
        .tint(.neutralAccentColor)
        .onPlayerPlayingChange { _ in
            if player.video?.isNew == true {
                player.video?.isNew = false
            }
        }
        .modifier(SleepTimerPlaybackSync(viewModel: sleepTimerVM))
        .ignoresSafeArea(edges: keepsOffCameraEdge
                            ? (landscapeControlBand?.edge == .top ? .bottom : .top)
                            : layoutMode.ignoredSafeAreaEdges(embeddingDisabled: player.embeddingDisabled))
        .frame(maxHeight: keepsOffCameraEdge ? .infinity : nil)
        .overlay(alignment: .bottom) {
            if let controlBand {
                FullscreenControlBand(
                    band: controlBand,
                    autoHideVM: $autoHideVM,
                    sleepTimerVM: sleepTimerVM
                )
            }
        }
        .environment(appNotificationVM)
        .onChange(of: landscapeFullscreen) {
            handleFullscreenChange(.landscape, active: landscapeFullscreen)
        }
        .onAppear {
            if landscapeFullscreen {
                handleFullscreenChange(.landscape, active: true)
            }
        }
        .onChange(of: player.tallFullscreenActive) {
            handleFullscreenChange(.portrait, active: player.tallFullscreenActive)
        }
        .hideCursorOnInactive(
            after: 2,
            isEnabled: hideCursorEnabled,
            onChange: { isVisible in
                autoHideVM.setKeepVisible(isVisible, "hover")
            }
        )
    }

    func playerView(enableHideControls: Bool, pagedInline: Bool = false) -> PlayerView {
        PlayerView(autoHideVM: $autoHideVM,
                   landscapeFullscreen: landscapeFullscreen,
                   enableHideControls: enableHideControls,
                   sleepTimerVM: sleepTimerVM,
                   compactSize: compactSize,
                   pagedInline: pagedInline,
                   audioOnlySlot: player.isAudioOnly)
    }

    /// Audio-only art (a podcast's cover or a video's thumbnail) is part of the first page instead of sitting above
    /// both: swiping to the description carries it off and leaves the mini player behind.
    var useInlinePlayer: Bool {
        #if os(iOS)
        player.isAudioOnly
            && !compactSize
            && !horizontalLayout
            && !layoutMode.isFullscreen
            && !isFakePip
        #else
        false
        #endif
    }

    var useBigScreenPodcastLayout: Bool {
        #if os(visionOS)
        false
        #else
        player.usesArtworkLayout
            && compactSize
            && !layoutMode.isFullscreen
            && !isFakePip
        #endif
    }

    var squishyPadding: some View {
        Spacer()
            .frame(minHeight: 0, maxHeight: 6)
    }

    var hideMiniPlayer: Bool {
        sheetPos.hideMiniPlayer(showMenu: navManager.showMenu, landscapeFullscreen: landscapeFullscreen)
    }

    var layoutMode: PlayerLayoutMode {
        PlayerLayoutMode(
            landscapeFullscreen: landscapeFullscreen,
            tallFullscreenOverlay: player.tallFullscreenActive,
            hideMiniPlayer: hideMiniPlayer
        )
    }

    enum FullscreenMode {
        case landscape, portrait
    }

    /// Keeps the menu in sync when either fullscreen mode toggles.
    /// Symmetry: entering a fullscreen mode hides the menu; exiting it restores the menu,
    /// unless the *other* fullscreen mode is still active (then the menu stays hidden).
    @MainActor
    func handleFullscreenChange(_ mode: FullscreenMode, active: Bool) {
        #if os(iOS)
        if navManager.showBrowser { return }
        #endif
        if active {
            // entering fullscreen -> hide the menu
            switch mode {
            case .landscape:
                // only auto-hide when the menu sits at the player/minimum detent
                if navManager.showMenu
                    && (sheetPos.isPlayerDetent && player.isPlaying || sheetPos.isMinimumSheet) {
                    navManager.showMenu = false
                }
            case .portrait:
                // remember the menu state so it can be restored when leaving portrait fullscreen
                sheetPos.menuStateBeforeFullscreen = MenuState(
                    showMenu: navManager.showMenu,
                    detent: sheetPos.selectedDetent
                )
                navManager.showMenu = false
                #if os(iOS)
                OrientationManager.changeOrientation(to: .portrait)
                #endif
            }
        } else {
            // exiting -> keep the menu hidden if the other fullscreen mode is still active
            switch mode {
            case .landscape:
                if player.tallFullscreenActive { return }
                if navManager.showMenu {
                    // menu was open in landscape -> show it in portrait at the player detent
                    if player.video == nil {
                        sheetPos.setLargeSheet()
                    } else {
                        sheetPos.setDetentVideoPlayer()
                    }
                } else {
                    navManager.showMenu = true
                }
            case .portrait:
                if landscapeFullscreen { return }
                restoreMenuAfterPortraitFullscreen()
            }
        }
    }

    /// Restores the menu to the state it had before entering portrait fullscreen.
    /// Falls back to a minimized menu if no prior state was captured.
    @MainActor
    func restoreMenuAfterPortraitFullscreen() {
        if let saved = sheetPos.menuStateBeforeFullscreen {
            sheetPos.selectedDetent = saved.detent
            navManager.showMenu = saved.showMenu
        } else {
            sheetPos.setDetentMinimumSheet()
            navManager.showMenu = true
        }
        sheetPos.menuStateBeforeFullscreen = nil
    }

    var hideCursorEnabled: Bool {
        player.isPlaying
            && (
                Device.isMac && navManager.isSidebarHidden
                    || !Device.isIphone && hideControlsFullscreen
            )
            && !autoHideVM.showDescription
    }

    var hideCursorOverVideoEnabled: Bool {
        player.isPlaying
            && Device.isMac && !navManager.isSidebarHidden
            && !autoHideVM.showDescription
    }

    var overlayCarriesControls: Bool {
        horizontalLayout && PlayerScrubberOverlay.replacesInlineScrubber(hideControls: hideControls)
    }

    var showFullscreenControlsCompactSize: Bool {
        if overlayCarriesControls {
            return false
        }
        return compactSize && (
            fullscreenControlsSetting != .disabled
                || Device.isMac && (!navManager.isMacosFullscreen || !horizontalLayout)
                || !Device.isMac && !horizontalLayout
        )
    }
}

extension VideoPlayer {
    var videoFold: CGRect? {
        guard !compactSize, !useInlinePlayer, !layoutMode.isFullscreen else { return nil }
        return fold
    }

    var keepsOffCameraEdge: Bool {
        layoutMode == .landscapeFullscreen && !isFakePip && landscapeControlBand != nil
    }

    var controlBand: ControlBand? {
        keepsOffCameraEdge && landscapeControlBand?.edge == .bottom ? landscapeControlBand : nil
    }
}

#Preview {
    @Previewable @State var player = PlayerManager.getDummy()

    VideoPlayer(compactSize: false,
                horizontalLayout: false,
                landscapeFullscreen: false,
                hideControls: false)
        .modelContainer(DataProvider.previewContainer)
        .environment(NavigationManager.getDummy(true))
        .environment(player)
        .environment(ImageCacheManager())
        .environment(RefreshManager())
        .environment(SheetPositionReader())
        .environment(TinyUndoManager())
        .tint(Color.neutralAccentColor)
        .preferredColorScheme(.dark)
}

private struct VideoPlayerSheetStatePreview: View {
    @State private var navManager = NavigationManager.getDummy(true)
    @State private var player = PlayerManager.getTheDailyPodcastDummy()
    @State private var sheetPos = SheetPositionReader()
    @State private var swipedAbove = true

    var body: some View {
        VideoPlayer(compactSize: false,
                    horizontalLayout: false,
                    landscapeFullscreen: false,
                    hideControls: false)
            .modelContainer(DataProvider.previewContainer)
            .environment(navManager)
            .environment(player)
            .environment(ImageCacheManager())
            .environment(RefreshManager())
            .environment(sheetPos)
            .environment(TinyUndoManager())
            .tint(Color.neutralAccentColor)
            .preferredColorScheme(.dark)
            .overlay(alignment: .topTrailing) {
                Button(swipedAbove ? "swipedAbove: on" : "swipedAbove: off") {
                    swipedAbove.toggle()
                    applySheetState()
                }
                .buttonStyle(.borderedProminent)
                .padding()
            }
            .onAppear {
                applySheetState()
            }
    }

    private func applySheetState() {
        withAnimation {
            if swipedAbove {
                sheetPos.setLargeSheet()
            } else {
                sheetPos.setDetentVideoPlayer()
                sheetPos.setSwipedBelow(true)
            }
        }
    }
}

#Preview("Podcast / Audio Only - The Daily (swipedAbove toggle)") {
    VideoPlayerSheetStatePreview()
}

extension View {
    func playerSurface(in namespace: Namespace.ID?) -> some View {
        modifier(PlayerSurfaceMatch(namespace: namespace))
    }
}

private struct PlayerSurfaceMatch: ViewModifier {
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace {
            content.matchedGeometryEffect(id: "playerSurface", in: namespace)
        } else {
            content
        }
    }
}
