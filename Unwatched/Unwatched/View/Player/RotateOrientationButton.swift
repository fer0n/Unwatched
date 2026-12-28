//
//  RotateOrientationButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CoreRotateOrientationButton<Content>: View where Content: View {
    @Environment(PlayerManager.self) private var player
    @State var hapticToggle = false
    let contentImage: ((Image) -> Content)

    var body: some View {
        contentImage(
            Image(systemName: Const.enableFullscreenSF)
        )
        .contentShape(Rectangle())
        .buttonWithMenu(
            accessibilityLabel: String(localized: "fullscreenRight"),
            groups: [MenuActionGroup(fullscreenActions)],
            onTap: handlePress
        )
        .help("fullscreenRight")
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }

    private var fullscreenActions: [MenuAction] {
        var actions = [MenuAction(String(localized: "fullscreenLeft"), systemImage: Const.enableFullscreenSF) {
            rotate(toLeft: true)
        }]
        if player.canZoomWideVideoInPortrait {
            actions.append(MenuAction(String(localized: "fullscreenPortrait"), systemImage: "iphone") {
                player.setTallFullscreen(true)
            })
        }
        return actions
    }

    func handlePress() {
        hapticToggle.toggle()
        rotate(toLeft: false)
    }

    func rotate(toLeft: Bool) {
        #if os(iOS)
        OrientationManager.changeOrientation(to: toLeft ? .landscapeLeft : .landscapeRight)
        #endif
        Signal.interaction("Player.Fullscreen", parameters: ["type": "landscape"])
    }
}

struct RotateOrientationButton: View {
    var body: some View {
        CoreRotateOrientationButton { image in
            image
                .playerToggleModifier(isOn: false, isSmall: true)
        }
    }
}

struct ToggleTallFullscreenButton<Content>: View where Content: View {
    @Environment(PlayerManager.self) var player
    @State var hapticToggle = false
    let contentImage: ((Image) -> Content)

    var body: some View {
        Button {
            hapticToggle.toggle()
            let willEnable = !player.tallFullscreenOverlay
            player.setTallFullscreen(willEnable)
            if willEnable {
                Signal.interaction("Player.Fullscreen", parameters: ["type": "tall"])
            }
        } label: {
            contentImage(
                Image(systemName: player.tallFullscreenOverlay
                        ? Const.disableFullscreenSF
                        : Const.enableFullscreenSF)
            )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }
}

struct HideControlsButton: View {
    @AppStorage(Const.hideControlsFullscreen) var hideControlsFullscreen = false
    var textOnly: Bool = false
    var enableEscapeButton: Bool = true
    var isSmall = false

    var body: some View {
        Button {
            handlePress()
        } label: {
            if textOnly {
                Text("toggleFullscreen")
            } else {
                Image(systemName: hideControlsFullscreen
                        ? Const.disableFullscreenSF
                        : Const.enableFullscreenSF)
                    .playerToggleModifier(isOn: hideControlsFullscreen, isSmall: isSmall)
            }
        }
        .help(String(localized: "toggleFullscreen"), shortcut: enableEscapeButton ? shortcut : nil)
        .background {
            // workaround: enable esc press to exit video
            if enableEscapeButton {
                Button {
                    handlePress()
                } label: { }
                .keyboardShortcut(shortcut)
            }
        }
        .buttonStyle(.plain)
        .geometryGroup()
    }

    private var shortcut: KeyboardShortcut {
        KeyboardShortcut(hideControlsFullscreen ? .escape : "v", modifiers: [])
    }

    func handlePress() {
        withAnimation {
            hideControlsFullscreen.toggle()
        }
    }
}
