//
//  FullscreenPlayerControlsWrapper.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

@Observable
final class FullscreenVideoLayout {
    var frame: CGRect = .zero
    var screen: CGRect = .zero
    var fillMode: PlayerLayoutMode? {
        didSet {
            if widePortrait || oldValue == .portraitFullscreen {
                isFilled = false
                isAtFit = false
            }
        }
    }
    var widePortrait: Bool { fillMode == .portraitFullscreen }
    var canFill: Bool { fillMode != nil }
    var isFilled = false
    var isAtFit = false
    var topInset: CGFloat = 0
    var zoom: CGFloat = 1
    var offset: CGSize = .zero

    func webControls(for type: PlayerTypeSetting) -> PlayerTypeSetting {
        widePortrait && type.isYoutubeEmbedded ? .youtubeCustomUI : type
    }

    func fill(from current: FillTransform, anchorX: CGFloat? = nil, frame: CGRect) -> FillTransform {
        widePortrait
            ? .portraitFill(from: current, anchorX: anchorX ?? screen.midX, frame: frame, screen: screen)
            : FillTransform(frame: frame, screen: screen)
    }

    var visibleFrame: CGRect {
        let width = frame.width * zoom
        return CGRect(x: frame.midX + offset.width - width / 2, y: frame.minY,
                      width: width, height: frame.height)
    }
}

struct FullscreenPlayerControlsWrapper: View {
    @AppStorage(Const.fullscreenControlsSetting) var fullscreenControlsSetting: FullscreenControls = .autoHide
    @Environment(PlayerManager.self) var player

    @Binding var autoHideVM: AutoHideVM
    var sleepTimerVM: SleepTimerViewModel
    var showLeft = false
    var videoLayout: FullscreenVideoLayout?

    var body: some View {
        if fullscreenControlsSetting != .disabled {
            if let videoLayout {
                floatingColumn(videoLayout.visibleFrame)
            } else {
                // the website player fills its slot, so the column takes its own space next to it
                column
                    .offset(x: -5)
                    .frame(width: Self.columnWidth)
            }
        }
    }

    func floatingColumn(_ video: CGRect) -> some View {
        GeometryReader { geometry in
            let bounds = geometry.frame(in: .global)
            let height = video.isEmpty ? geometry.size.height : min(video.height, geometry.size.height)
            let midY = video.isEmpty ? geometry.size.height / 2 : video.midY - bounds.minY

            column
                .frame(width: Self.columnWidth, height: height)
                .position(x: centerX(video: video, bounds: bounds, insets: geometry.safeAreaInsets),
                          y: midY)
        }
        .ignoresSafeArea()
    }

    func centerX(video: CGRect, bounds: CGRect, insets: EdgeInsets) -> CGFloat {
        let edgeInset = showLeft ? insets.leading : insets.trailing
        let minDistance = max(Self.minEdgeDistance, edgeInset / 2)
        if showLeft {
            let besideVideo = video.isEmpty ? 0 : video.minX - bounds.minX - Self.videoOffset
            return max(minDistance, besideVideo)
        }
        let besideVideo = video.isEmpty ? bounds.width : video.maxX - bounds.minX + Self.videoOffset
        return min(bounds.width - minDistance, besideVideo)
    }

    var column: some View {
        FullscreenPlayerControls(
            autoHideVM: $autoHideVM,
            arrowEdge: showLeft ? .leading : .trailing,
            sleepTimerVM: sleepTimerVM,
            showLeft: showLeft,
            secondary: true
        )
        .frame(width: Self.columnWidth)
        .fixedSize(horizontal: true, vertical: false)
        .simultaneousGesture(TapGesture().onEnded {
            if fullscreenControlsSetting == .autoHide {
                autoHideVM.setShowControls()
            }
        })
        // buttons swallow the touch before the player's gesture overlay sees it
        .descriptionEdgeSwipe(
            autoHideVM: $autoHideVM,
            side: PlayerEdgeSwipe.Side(showLeft: showLeft),
            minimumDistance: PlayerEdgeSwipe.minimumDistanceOnControls
        )
        .modifier(ShowFullscreenControlsViewModifier(showControls: showControls))
        .environment(\.layoutDirection, .leftToRight)
    }

    var showControls: Bool {
        fullscreenControlsSetting == .enabled
            || !player.isPlaying
            || autoHideVM.showControls
    }

    static let columnWidth: CGFloat = 60
    static let videoOffset: CGFloat = 22
    static let minEdgeDistance: CGFloat = 26
}
