//
//  StreamChoiceMenus.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct AudioLanguageMenu: View {
    @Environment(PlayerManager.self) private var player

    var body: some View {
        StreamChoiceMenu(
            title: "audioLanguage",
            systemImage: "globe",
            selection: player.selectedAudioLanguage,
            choices: player.availableAudioLanguages.map { ($0.code, $0.name) }
        ) { code in
            player.setAudioLanguage(code)
            Signal.interaction("Player.MoreMenu", "audioLanguage")
        }
    }
}

struct VideoQualityMenu: View {
    @Environment(PlayerManager.self) private var player

    var body: some View {
        StreamChoiceMenu(
            title: "videoQuality",
            systemImage: "film.fill",
            selection: player.selectedVideoQuality,
            choices: player.availableVideoQualities.map { ($0.height, $0.label) }
        ) { height in
            player.setVideoQuality(height)
            Signal.interaction("Player.MoreMenu", "videoQuality")
        }
    }
}

private struct StreamChoiceMenu<Value: Hashable>: View {
    let title: LocalizedStringKey
    let systemImage: String
    let selection: Value
    let choices: [(value: Value, name: String)]
    let select: (Value) -> Void

    var body: some View {
        Menu {
            Picker(selection: Binding(get: { selection }, set: { select($0) })) {
                ForEach(choices, id: \.value) { choice in
                    Text(choice.name).tag(choice.value)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }
}
