//
//  PipButton.swift
//  Unwatched
//

import AVKit
import SwiftUI
import UnwatchedShared

struct PipButton: View {
    @AppStorage(Const.pipAutoEnable) var pipAutoEnable: Bool = true
    #if os(iOS)
    @AppStorage(Const.backgroundPlayback) var backgroundPlayback: Bool = true
    #endif
    @Environment(PlayerManager.self) var player
    @State var hapticToggle = false

    var body: some View {
        if isAvailable {
            button
        }
    }

    var button: some View {
        label
            .buttonWithMenu(
                accessibilityLabel: helper,
                groups: menuGroups,
                onTap: togglePip
            )
            .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
            .help(helper)
    }

    var menuGroups: [MenuActionGroup] {
        var actions: [MenuAction] = []
        if showsAutoEnable {
            actions.append(MenuAction(String(localized: "pipAutoEnable"), isSelected: pipAutoEnable) {
                pipAutoEnable.toggle()
            })
        }
        #if os(iOS)
        actions.append(MenuAction(String(localized: "continueAudio"), isSelected: backgroundPlayback) {
            backgroundPlayback.toggle()
        })
        #endif
        return actions.isEmpty ? [] : [MenuActionGroup(title: String(localized: "backgroundPlaybackSettings"), actions)]
    }

    var label: some View {
        Image(systemName: "pip.fill")
            .playerToggleModifier(
                isOn: player.pipEnabled,
                isSmall: true
            )
    }

    /// Off iOS only the native player has a PiP path: the embedded player's own PiP is driven by JS that reports back
    /// through `canPlayPip`.
    var isAvailable: Bool {
        guard !player.isAudioOnly else { return false }
        #if os(iOS)
        return true
        #else
        return playsInNativePlayer && AVPictureInPictureController.isPictureInPictureSupported()
        #endif
    }

    /// Only the native player can start PiP when the app is left, and only
    /// where auto-PiP exists — `canStartPictureInPictureAutomaticallyFromInline` is unavailable on macOS.
    var showsAutoEnable: Bool {
        #if os(macOS)
        false
        #else
        playsInNativePlayer
        #endif
    }

    var playsInNativePlayer: Bool {
        PlayerSwitchManager.shared.activeType == .native
    }

    func togglePip() {
        hapticToggle.toggle()
        player.togglePip()
    }

    var helper: String {
        player.pipEnabled ? String(localized: "exitPip") : String(localized: "enterPip")
    }
}
