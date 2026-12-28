//
//  PlayerTypeButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Tapping toggles between the last two player types, long pressing opens the menu
struct PlayerTypeButton<Content: View>: View {
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .defaultValue
    #if os(iOS)
    @AppStorage(Const.backgroundPlayback) var backgroundPlayback: Bool = true
    #endif

    @State var hapticToggle = false
    @State var switchManager = PlayerSwitchManager.shared

    /// Appended below the player types, for the actions of a button this one replaces
    var extraGroups: [MenuActionGroup] = []
    @ViewBuilder let contentImage: (Image) -> Content

    var body: some View {
        contentImage(Image(systemName: playerType.systemImage))
            .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
            // @AppStorage writes aren't animated, so without this the symbol would swap instantly
            .animation(.default, value: playerType)
            .modifier(PendingSwitchEffect(isPending: switchManager.isSwitching))
            .buttonWithMenu(
                accessibilityLabel: String(localized: "playerType"),
                groups: menuGroups,
                onTap: toggle
            )
            .help("playerType")
            .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }

    var menuGroups: [MenuActionGroup] {
        var groups = [
            MenuActionGroup(
                title: String(localized: "playerType"),
                PlayerTypeMenuContent.actions(selected: playerType)
            )
        ]
        #if os(iOS)
        if let action = PlayerTypeMenuContent.backgroundAction(selected: playerType, isOn: $backgroundPlayback) {
            groups.append(MenuActionGroup([action]))
        }
        #endif
        return groups + extraGroups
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

/// Keeps the icon moving until the player it stands for takes over
struct PendingSwitchEffect: ViewModifier {
    let isPending: Bool
    @State private var isAnimating = false

    func body(content: Content) -> some View {
        content
            .symbolEffect(.bounce, options: .repeat(.periodic(delay: 0.4)), isActive: isAnimating)
            // repeated discrete effect rather than an indefinite one (`.breathe`): ending the
            // switch drops out of those mid-movement. The delay lets `.replace` play out first.
            .task(id: isPending) {
                guard isPending else {
                    isAnimating = false
                    return
                }
                try? await Task.sleep(s: 0.35)
                if !Task.isCancelled {
                    isAnimating = true
                }
            }
    }
}

struct PlayerTypeMenuContent: View {
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .defaultValue
    #if os(iOS)
    @AppStorage(Const.backgroundPlayback) var backgroundPlayback: Bool = true
    #endif

    var body: some View {
        // a `Picker` would split the rows that have a subtitle
        ForEach(Self.actions(selected: playerType), id: \.title) { action in
            MenuActionRow(action: action)
        }
        #if os(iOS)
        if let action = Self.backgroundAction(selected: playerType, isOn: $backgroundPlayback) {
            Divider()
            MenuActionRow(action: action)
        }
        #endif
    }

    #if os(iOS)
    static func backgroundAction(selected: PlayerTypeSetting, isOn: Binding<Bool>) -> MenuAction? {
        guard selected != .audio else { return nil }
        return MenuAction(String(localized: "backgroundPlayback"), isSelected: isOn.wrappedValue) {
            isOn.wrappedValue.toggle()
        }
    }
    #endif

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
