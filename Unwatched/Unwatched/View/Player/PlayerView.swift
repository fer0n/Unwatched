//
//  PlayerView.swift
//  Unwatched
//

import SwiftUI
import OSLog
import StoreKit
import SwiftData
import UnwatchedShared

struct PlayerView: View {
    @AppStorage(Const.hideControlsFullscreen) var hideControlsFullscreen = false
    @Environment(\.landscapeControlBand) var landscapeControlBand
    @AppStorage(Const.fullscreenControlsSetting) var fullscreenControlsSetting: FullscreenControls = .autoHide
    @AppStorage(Const.playVideoFullscreen) var playVideoFullscreen: Bool = false
    @AppStorage(Const.reloadVideoId) var reloadVideoId = ""
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .defaultValue

    @Environment(\.modelContext) var modelContext
    @Environment(PlayerManager.self) var player
    @Environment(SheetPositionReader.self) var sheetPos
    @Environment(NavigationManager.self) var navManager
    @Environment(\.requestReview) var requestReview
    @Environment(AppNotificationVM.self) var appNotificationVM

    @Binding var autoHideVM: AutoHideVM

    #if os(iOS)
    @State var orientation = OrientationManager.shared
    #endif
    @State var overlayVM = OverlayFullscreenVM.shared
    /// `playerType` is what the user picked; `activeType` is what's on screen while a switch to or
    /// from the native player warms up.
    @State var switchManager = PlayerSwitchManager.shared
    @State var videoLayout = FullscreenVideoLayout()

    var landscapeFullscreen = true
    var enableHideControls: Bool
    var sleepTimerVM: SleepTimerViewModel
    var compactSize: Bool
    /// The player sits inside a page of the paging scroll view rather than above it (see
    /// `VideoPlayer.useInlinePlayer`), so paging must not be mistaken for teardown.
    var pagedInline: Bool = false
    /// The outgoing slot of a podcast ↔ video switch must not build a second player
    var audioOnlySlot: Bool

    var body: some View {
        ZStack(alignment: widePortrait ? .center : .top) {
            VideoPlaceholder(
                autoHideVM: autoHideVM,
                fullscreenControlsSetting: fullscreenControlsSetting,
                landscapeFullscreen: landscapeFullscreen
            )
            // placeholder overlay: spans the screen, stays behind video and controls
            #if os(iOS)
            .overlay {
                if layoutMode == .landscapeFullscreen && showSideControls {
                    FullscreenEdgeSwipeArea(
                        autoHideVM: $autoHideVM,
                        showLeft: showLeft
                    )
                }
            }
            #endif

            HStack(spacing: 0) {
                if player.video == nil {
                    if !compactSize {
                        VideoNotAvailableView()
                            .aspectRatio(player.videoAspectRatio, contentMode: .fit)
                    }
                } else if audioOnlySlot != player.isAudioOnly {
                    Color.clear
                } else if player.plays3D {
                    #if os(visionOS)
                    SpatialPlayerView(handleVideoEnded: handleVideoEnded, handleSwipe: handleSwipe,
                                      hideMiniPlayer: hideMiniPlayer, handleMiniPlayerTap: handleMiniPlayerTap,
                                      showOverlay: showFullscreenOverlay, landscapeFullscreen: landscapeFullscreen)
                    #endif
                } else if switchManager.activeType.playsNatively {
                    AVPlayerView(
                        handleVideoEnded: handleVideoEnded,
                        handleSwipe: handleSwipe,
                        hideMiniPlayer: hideMiniPlayer,
                        handleMiniPlayerTap: handleMiniPlayerTap,
                        showOverlay: showFullscreenOverlay,
                        landscapeFullscreen: landscapeFullscreen,
                        pagedInline: pagedInline
                    )
                    .environment(\.layoutDirection, .leftToRight)
                } else if !player.embeddingDisabled {
                    embeddedPlayer
                } else {
                    PlayerWebsite(
                        autoHideVM: $autoHideVM,
                        overlayVM: $overlayVM,
                        handleVideoEnded: handleVideoEnded,
                        handleSwipe: handleSwipe,
                        hideMiniPlayer: hideMiniPlayer,
                        handleMiniPlayerTap: handleMiniPlayerTap
                    )
                    .environment(\.layoutDirection, .leftToRight)
                }

                if showSideControlsInLayout {
                    FullscreenPlayerControlsWrapper(
                        autoHideVM: $autoHideVM,
                        sleepTimerVM: sleepTimerVM,
                        showLeft: showLeft)
                        .environment(\.layoutDirection, .leftToRight)
                }
            }
            #if os(iOS)
            .environment(\.layoutDirection, showLeft
                            ? .rightToLeft
                            : .leftToRight)
            #endif
            .frame(maxWidth: !showSideControls
                    ? .infinity
                    : nil)
            // the side column used to stretch this to full height, which centers the video vertically
            .frame(maxHeight: showSideControlsFloating || widePortrait ? .infinity : nil)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                videoLayout.frame = $0
            }
            .overlay(alignment: .trailing) {
                if layoutMode == .portraitFullscreen && showFullscreenControls {
                    FullscreenPlayerControls(
                        autoHideVM: $autoHideVM,
                        arrowEdge: .trailing,
                        sleepTimerVM: sleepTimerVM,
                        showLeft: false
                    )
                    .frame(width: 60)
                    .frame(maxHeight: player.tallFullscreenActive ? 400 : nil)
                    .opacity(tallOverlayShowControls ? 1 : 0)
                    .animation(.easeInOut, value: tallOverlayShowControls)
                }
            }
            .fullscreenSafeArea(enable: landscapeFullscreen)
            // force reload if value changed (requires settings update)
            .id("videoPlayer-\(playVideoFullscreen)-\(reloadVideoId)-\(switchManager.activeType.usesWebPlayer)")
            .environment(\.sleepTimerVM, sleepTimerVM)
            .onChange(of: reloadVideoId) {
                autoHideVM.reset()
            }
            .onChange(of: playVideoFullscreen) {
                player.handleHotSwap()
            }
            // initial: catches a setting change made while no player view was around
            .onChange(of: playerType, initial: true) {
                switchManager.handleSettingChanged()
            }
            .overlay {
                if player.video != nil && !switchManager.activeType.playsNatively && !player.plays3D {
                    PlayerLoadingTimeout()
                        .opacity(hideMiniPlayer ? 1 : 0)
                }
            }
            .spatialVideoSupport()
            .onChange(of: landscapeFullscreen, initial: true) {
                sheetPos.landscapeFullscreen = landscapeFullscreen
            }
        }
        // outside the video's layout: the column overlays the video when it leaves no room beside it
        .overlay {
            if showSideControlsFloating {
                FullscreenPlayerControlsWrapper(
                    autoHideVM: $autoHideVM,
                    sleepTimerVM: sleepTimerVM,
                    showLeft: showLeft,
                    videoLayout: videoLayout)
            }
        }
        .background {
            GeometryReader { geometry in
                Color.clear
                    .onChange(of: geometry.frame(in: .global), initial: true) { _, screen in
                        videoLayout.screen = screen
                    }
            }
            .ignoresSafeArea()
        }
        .background(widePortrait ? Color.black : Color.clear)
        .environment(videoLayout)
        .onChange(of: fillMode, initial: true) { _, mode in
            videoLayout.fillMode = mode
        }
        #if os(iOS)
        .verticalSwipeGesture(
            disableGesture: player.video != nil,
            onSwipeUp: { handleSwipe(.up) },
            onSwipeDown: { handleSwipe(.down) }
        )
        #endif
        .dateSelectorSheet()
        #if !os(visionOS)
        .persistentSystemOverlays(
            layoutMode.isFullscreen || controlsHidden
                ? .hidden
                : .visible
        )
        #endif
    }

    var layoutMode: PlayerLayoutMode {
        PlayerLayoutMode(
            landscapeFullscreen: landscapeFullscreen,
            tallFullscreenOverlay: player.tallFullscreenActive,
            hideMiniPlayer: hideMiniPlayer
        )
    }

    @ViewBuilder
    var embeddedPlayer: some View {
        PlayerEmbedded(
            autoHideVM: $autoHideVM,
            overlayVM: $overlayVM,
            handleVideoEnded: handleVideoEnded,
            handleSwipe: handleSwipe,
            showFullscreenControls: showFullscreenControls,
            landscapeFullscreen: landscapeFullscreen,
            showEmbeddedThumbnail: showEmbeddedThumbnail,
            hideMiniPlayer: hideMiniPlayer,
            handleMiniPlayerTap: handleMiniPlayerTap,
            customUI: customUI
        )
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Only iOS has the replacement controls the custom UI needs.
    var customUI: Bool {
        #if os(iOS)
        videoLayout.webControls(for: switchManager.activeType) == .youtubeCustomUI
        #else
        false
        #endif
    }

    var showLeft: Bool {
        #if os(iOS)
        orientation.hasLeftEmpty
        #else
        false
        #endif
    }

    var hideMiniPlayer: Bool {
        sheetPos.hideMiniPlayer(showMenu: navManager.showMenu, landscapeFullscreen: landscapeFullscreen)
    }

    var showSideControls: Bool {
        showFullscreenControls && landscapeControlBand == nil
    }

    var showSideControlsInLayout: Bool {
        layoutMode == .landscapeFullscreen && showSideControls
            && player.embeddingDisabled && !switchManager.activeType.playsNatively
    }

    var showSideControlsFloating: Bool {
        layoutMode == .landscapeFullscreen && showSideControls && !showSideControlsInLayout
    }

    var showFullscreenControls: Bool {
        fullscreenControlsSetting != .disabled
            && Device.supportsFullscreenControls
            && hideMiniPlayer
    }

    var widePortrait: Bool {
        layoutMode == .portraitFullscreen && !player.isTallAspectRatio
    }

    var fillMode: PlayerLayoutMode? {
        layoutMode == .landscapeFullscreen || widePortrait ? layoutMode : nil
    }

    var tallOverlayShowControls: Bool {
        fullscreenControlsSetting == .enabled
            || !player.isPlaying
            || autoHideVM.showControls
    }

    var controlsHidden: Bool {
        !(fullscreenControlsSetting == .enabled || autoHideVM.showControls)
            && hideControlsFullscreen
    }

    var showEmbeddedThumbnail: Bool {
        !hideMiniPlayer && player.unstarted
    }

    @MainActor
    func handleRequestReview() {
        navManager.handleRequestReview {
            requestReview()
        }
    }

    @MainActor
    func handleVideoEnded() {
        let action = player.videoEndAction()
        Log.player.info(">handleVideoEnded: \(String(describing: action))")
        switch action {
        case .restart:
            player.restartVideo()
            return
        case .stop:
            player.stopAtVideoEnd()
            return
        case .continuousPlay, .finish:
            break
        }
        onVideoEnded()

        if action == .continuousPlay {
            if let video = player.video {
                VideoService.setVideoWatched(
                    video, modelContext: modelContext
                )
                // workaround: sync clear is sometimes unreliable (e.g. screen locked);
                // async version ensures the queue entry is actually removed
                _ = VideoService.clearFromEverywhereAsync(video.youtubeId)

                TinyUndoManager.shared.registerAction(
                    .moveToQueue([video.persistentModelID], position: 0)
                )
            }
            player.autoSetNextVideo(.continuousPlay, modelContext)
        } else {
            player.finishVideo()
        }
        player.showMenuIfQueueRanOut()
    }

    func handleMiniPlayerTap() {
        sheetPos.setDetentMinimumSheet()
    }

    /// Paged inline (an audio episode) draws the artwork layout, which has no fullscreen overlay
    /// to show. Reading `playerTab` for a value nobody uses made this view depend on the tab, so
    /// switching pages rebuilt the whole player surface.
    var showFullscreenOverlay: Bool {
        guard !pagedInline else { return false }
        return landscapeFullscreen
            || (!sheetPos.isMinimumSheet && navManager.showMenu)
            || navManager.playerTab == .chapterDescription
    }

    static let miniPlayerHorizontalPadding: CGFloat = 15
    static let miniPlayerHeight: CGFloat = 60
}

extension PlayerView {
    func onVideoEnded() {
        handleRequestReview()
        Signal.interaction("Player.Finished")
        SubscribeSuggestion.handleVideoEnded(player.video, appNotificationVM)
    }
}

#Preview {
    let container = DataProvider.previewContainer
    let context = ModelContext(container)
    let player = PlayerManager()
    let video = Video.getDummy()

    let ch1 = Chapter(title: "hi", time: 1)
    context.insert(ch1)
    video.chapters = [ch1]

    context.insert(video)
    player.video = video

    let sub = Subscription.getDummy()
    context.insert(sub)
    sub.videos = [video]

    try? context.save()

    return PlayerView(autoHideVM: .constant(AutoHideVM()),
                      landscapeFullscreen: true,
                      enableHideControls: false,
                      sleepTimerVM: SleepTimerViewModel(),
                      compactSize: false,
                      audioOnlySlot: false)
        .modelContainer(container)
        .environment(NavigationManager.getDummy())
        .environment(player)
        .environment(SheetPositionReader())
        .environment(RefreshManager())
        .environment(ImageCacheManager())
        .appNotificationOverlay()
        .tint(Color.neutralAccentColor)
}
