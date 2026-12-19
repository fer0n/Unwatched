//
//  PlayerTypeButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Tapping toggles between the last two player types, long pressing opens the menu
struct PlayerTypeButton<Content: View>: View {
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .youtubeEmbedded

    @State var hapticToggle = false
    @State var animateSwitch = false
    @State var switchManager = PlayerSwitchManager.shared

    /// Appended below the player types, for the actions of a button this one replaces
    var extraGroups: [MenuActionGroup] = []
    @ViewBuilder let contentImage: (Image) -> Content

    var body: some View {
        contentImage(Image(systemName: playerType.systemImage))
            .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
            // @AppStorage writes aren't animated, so without this the symbol would swap instantly
            .animation(.default, value: playerType)
            .symbolEffect(.bounce, options: .repeat(.periodic(delay: 0.4)), isActive: animateSwitch)
            .buttonWithMenu(
                accessibilityLabel: String(localized: "playerType"),
                groups: menuGroups,
                onTap: toggle
            )
            .help("playerType")
            .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
            // repeated discrete effect rather than an indefinite one (`.breathe`): ending the
            // switch drops out of those mid-movement. The delay lets `.replace` play out first.
            .task(id: switchManager.isSwitching) {
                guard switchManager.isSwitching else {
                    animateSwitch = false
                    return
                }
                try? await Task.sleep(s: 0.35)
                if !Task.isCancelled {
                    animateSwitch = true
                }
            }
    }

    var menuGroups: [MenuActionGroup] {
        [
            MenuActionGroup(
                title: String(localized: "playerType"),
                PlayerTypeMenuContent.actions(selected: playerType)
            )
        ] + extraGroups
    }

    func toggle() {
        // the icon already shows where the switch is headed, so tapping again means "never mind"
        if switchManager.isSwitching {
            switchManager.cancel()
            hapticToggle.toggle()
            return
        }
        PlayerTypeSetting.select(playerType.toggled)
        hapticToggle.toggle()
        Signal.interaction("Player.MoreMenu", "playerTypeToggle")
    }
}

struct PlayerTypeMenuContent: View {
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .youtubeEmbedded

    var body: some View {
        // a `Picker` would split the rows that have a subtitle
        ForEach(Self.actions(selected: playerType), id: \.title) { action in
            MenuActionRow(action: action)
        }
    }

    static func actions(selected: PlayerTypeSetting) -> [MenuAction] {
        PlayerTypeSetting.allCases.map { type in
            MenuAction(
                type.description,
                subtitle: type.menuSubtitle,
                icon: type.showsIconInTypeMenu ? .system(type.systemImage) : .none,
                isSelected: type == selected
            ) {
                PlayerTypeSetting.select(type)
                Signal.interaction("Player.MoreMenu", "playerType")
            }
        }
    }
}
