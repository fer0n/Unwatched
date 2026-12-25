//
//  WatchedButton.swift
//  Unwatched
//

import Foundation
import SwiftUI
import UnwatchedShared
import SwiftData

struct WatchedButton: View {
    @Environment(\.modelContext) var modelContext
    @Environment(PlayerManager.self) var player
    @State var bounceToggle: Bool = false

    var isSmall = false
    var backgroundColor: Color?

    var body: some View {
        let label = String(localized: "markWatched")

        Image(systemName: "checkmark")
            .fontWeight(.bold)
            .playerToggleModifier(
                isOn: false,
                isSmall: isSmall,
                backgroundColor: backgroundColor
            )
            .symbolEffect(.bounce.down, value: bounceToggle)
            .buttonWithMenu(
                accessibilityLabel: label,
                groups: menuGroups,
                onTap: handlePress
            )
            .help(label, shortcut: .markWatched)
            .fontWeight(.bold)
            .geometryGroup()
    }

    var menuGroups: [MenuActionGroup] {
        guard player.video != nil else { return [] }
        return [
            MenuActionGroup([
                MenuAction(String(localized: "clearVideo"), systemImage: Const.clearNoFillSF) {
                    player.clearVideo(modelContext)
                }
            ])
        ]
    }

    func handlePress() {
        TapHaptic.play(mutingSheetHaptics: true)
        player.markVideoWatched(showMenu: true, source: .nextUp)
        bounceToggle.toggle()
        try? modelContext.save()
        Signal.log("Player.WatchedVideo")
    }
}

#Preview {
    WatchedButton()
        .environment(PlayerManager())
        .modelContainer(DataProvider.previewContainerFilled)
}
