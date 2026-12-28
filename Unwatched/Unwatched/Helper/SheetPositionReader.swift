//
//  SheetPositionHandler.swift
//  Unwatched
//

import Foundation
import SwiftUI
import OSLog
import UnwatchedShared

@MainActor
@Observable class SheetPositionReader {
    @MainActor
    static let shared: SheetPositionReader = {
        // workaround: light color has dark mode variant when menu starts with detent depending on either value
        let sheetPos = SheetPositionReader()
        sheetPos.playerControlHeight = UserDefaults.standard.value(forKey: Const.playerControlHeight) as? Double ?? 400
        sheetPos.sheetHeight = UserDefaults.standard.value(forKey: Const.sheetHeight) as? Double ?? 600

        if let savedDetent = UserDefaults.standard.data(forKey: Const.selectedDetent),
           let loadedDetentEncoding = try? JSONDecoder().decode(PresentationDetentEncoding.self, from: savedDetent) {
            if let detent = loadedDetentEncoding.toPresentationDetent() {
                sheetPos.selectedDetent = detent
            }
        }

        return sheetPos
    }()

    // Sheet animation and height detection
    var swipedBelow: Bool = true
    var playerControlHeight: CGFloat = .zero

    @MainActor
    var allowMinSheet: Bool = true

    @ObservationIgnored var landscapeFullscreen: Bool = false
    @ObservationIgnored var layout: ContentLayout?
    var bigScreen: Bool { layout?.bigScreen ?? false }
    var regularSize: Bool { layout?.regularSize ?? false }
    /// Menu state captured when entering portrait fullscreen, so it can be restored on exit.
    @ObservationIgnored var menuStateBeforeFullscreen: MenuState?
    var selectedDetent: PresentationDetent = .height(Const.minSheetDetent)
    @ObservationIgnored var sheetHeight: CGFloat = .zero
    @ObservationIgnored private var sheetDistanceToTop: CGFloat = .zero
    @ObservationIgnored private var hapticsMutedUntil: ContinuousClock.Instant?

    @ObservationIgnored var debouncedPlayerControlHeight: Task<(), Never>?

    @MainActor
    func setPlayerControlHeight(_ height: CGFloat, updateDetent: Bool = true) {
        debouncedPlayerControlHeight?.cancel()
        debouncedPlayerControlHeight = Task {
            do {
                // debounce changes
                try await Task.sleep(for: .milliseconds(100))
                // what `PlayerContentView` reserves on the way back from landscape, where it can't
                // read this object without subscribing to the animation below
                UserDefaults.standard.set(height, forKey: Const.playerControlHeight)
                guard updateDetent else { return }

                // workaround: without task, sheet disappear animation breaks
                // when video aspect ratio is different for the new video
                if selectedDetent != .height(playerControlHeight) || playerControlHeight == .zero {
                    playerControlHeight = height
                } else {
                    // workaround: without this, the sheet jumps to the smallest detent
                    // when animating the sheet height change
                    allowMinSheet = false
                    withAnimation(.default.speed(2)) {
                        playerControlHeight = height
                    }
                    selectedDetent = .height(height)
                    try await Task.sleep(for: .milliseconds(600))
                    selectedDetent = .height(height)
                    try await Task.sleep(for: .milliseconds(100))
                    allowMinSheet = true
                }
            } catch {}
        }
    }

    func save() {
        let encoder = JSONEncoder()
        let detent = selectedDetent.encode(playerControlHeight, maxSheetHeight)
        if let encoded = try? encoder.encode(detent) {
            UserDefaults.standard.set(encoded, forKey: Const.selectedDetent)
        }
        UserDefaults.standard.set(playerControlHeight, forKey: Const.playerControlHeight)
        UserDefaults.standard.set(sheetHeight, forKey: Const.sheetHeight)
    }

    /// Return to the controls detent once the player offers it again
    @ObservationIgnored var restorePlayerControlHeight = false

    private(set) var fixedSheetHeight: CGFloat?
    var sheetCoversMiniPlayer = false

    var maxSheetHeight: CGFloat {
        fixedSheetHeight ?? (sheetCoversMiniPlayer ? sheetHeight : sheetHeight - playerAboveSheetHeight)
    }

    /// The mini player detent follows the sheet size
    func keepingMiniPlayer(_ change: () -> Void) {
        let wasMiniPlayer = isMiniPlayer
        change()
        if wasMiniPlayer && !isMiniPlayer {
            setDetentMiniPlayer()
        }
    }

    func setFixedSheetHeight(_ height: CGFloat?) {
        guard height != fixedSheetHeight else { return }
        fixedSheetHeight = height
        if height != nil && !isMinimumSheet {
            setDetentMiniPlayer()
        }
    }

    var isMiniPlayer: Bool {
        selectedDetent == .height(maxSheetHeight)
    }

    var isVideoPlayer: Bool {
        selectedDetent == .height(playerControlHeight)
    }

    /// The Duo's outer screen uses the mini player in place of the controls detent
    var isPlayerDetent: Bool {
        isVideoPlayer || layout?.isDuoOuterScreen == true && isMiniPlayer
    }

    var isMinimumSheet: Bool {
        selectedDetent == .height(Const.minSheetDetent)
    }

    var isLargePlayer: Bool {
        selectedDetent == .large
    }

    private var playerAboveSheetHeight: CGFloat {
        Const.playerAboveSheetHeight - (Const.iOS26_1 ? 15 : 0)
    }

    func setTopSafeArea(_ topSafeArea: CGFloat) {
        let newValue = topSafeArea + playerAboveSheetHeight
        if newValue != sheetDistanceToTop {
            sheetDistanceToTop = newValue
        }
    }

    /// Whether the regular mini-player layout should be hidden (player shown large/fullscreen).
    /// Pass the live, observed values: the stored `landscapeFullscreen` is observation-ignored
    /// and must not drive layout decisions, so callers supply their own observed copy.
    func hideMiniPlayer(showMenu: Bool, landscapeFullscreen: Bool) -> Bool {
        !(showMenu && !swipedBelow && !landscapeFullscreen)
    }

    func setDetentMiniPlayer() {
        Log.info("setDetentMiniPlayer()")
        selectedDetent = .height(maxSheetHeight)
    }

    func setDetentVideoPlayer() {
        let player = PlayerManager.shared
        guard !player.limitHeight && !player.tallFullscreenActive && layout?.isDuoOuterScreen != true else {
            setDetentMiniPlayer()
            return
        }
        Log.info("setDetentVideoPlayer()")
        selectedDetent = .height(fixedSheetHeight == nil ? playerControlHeight : maxSheetHeight)
        setSwipedBelow(true)
    }

    /// Picks the detent for the video about to play, which a fade may not have swapped in yet
    @MainActor
    func setDetentVideoPlayer(for video: Video) {
        let player = PlayerManager.shared
        guard video.youtubeId != player.video?.youtubeId else {
            setDetentVideoPlayer()
            return
        }
        let incomingLimits = player.isAudioOnly(video) || player.startsOnArtwork(video)
            || video.isYtShort == true
        restorePlayerControlHeight = !incomingLimits && player.limitHeight && layout?.isDuoOuterScreen != true
        if incomingLimits || restorePlayerControlHeight {
            setDetentMiniPlayer()
        } else {
            setDetentVideoPlayer()
        }
    }

    func setDetentMinimumSheet() {
        Log.info("setDetentMinimumSheet()")
        selectedDetent = .height(Const.minSheetDetent)
        setSwipedBelow(true)
    }

    func setLargeSheet() {
        Log.info("setLargeSheet()")
        selectedDetent = .large
        setSwipedBelow(false)
    }

    private static let swipedBelowThreshold: CGFloat = Const.iOS26_1 ? 60 : 50

    // global position changes
    func handleSheetMinYUpdate(_ minY: CGFloat) {
        let value = minY - sheetDistanceToTop
        let newBelow = value > Self.swipedBelowThreshold || minY == 0 // after dismissing the sheet minY becomes 0
        setSwipedBelow(newBelow)
    }

    func setSwipedBelow(_ value: Bool) {
        if swipedBelow != value {
            swipedBelow = value
        }
    }

    func detentChangeHasFeedback(from old: PresentationDetent, to new: PresentationDetent) -> Bool {
        ![old, new].contains(.height(maxSheetHeight)) && allowMinSheet && !hapticsMuted
    }

    func swipedBelowChangeHasFeedback(landscapeFullscreen: Bool) -> Bool {
        !landscapeFullscreen && !hapticsMuted
    }

    private var hapticsMuted: Bool {
        hapticsMutedUntil.map { ContinuousClock.now < $0 } ?? false
    }

    func muteHapticsAfterTap() {
        hapticsMutedUntil = .now + .seconds(1)
    }
}

struct MenuState {
    var showMenu: Bool
    var detent: PresentationDetent
}
