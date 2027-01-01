//
//  QueueTagMenu.swift
//  UnwatchedTV
//

import SwiftUI
import SwiftData
import UnwatchedShared

/// Equatable so sync imports don't rebuild (and flicker) an open menu.
struct QueueTagMenu: View, Equatable {
    struct Choice: Identifiable, Hashable {
        let id: PersistentIdentifier
        let name: String
        let symbol: String

        init(_ tag: Tag) {
            id = tag.persistentModelID
            name = tag.name
            symbol = tag.displaySymbol
        }
    }

    let choices: [Choice]
    let selection: Choice?
    let onSelect: (Choice?) -> Void

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.choices == rhs.choices && lhs.selection == rhs.selection
    }

    var body: some View {
        Menu {
            Picker(selection: Binding(get: { selection }, set: onSelect)) {
                Label("allMedia", systemImage: "list.bullet")
                    .tag(Choice?.none)
                ForEach(choices) { choice in
                    Label(choice.name, systemImage: choice.symbol)
                        .tag(Optional(choice))
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
        } label: {
            if let selection {
                Label(selection.name, systemImage: selection.symbol)
            } else {
                Label("tags", systemImage: Const.tagSF)
            }
        }
    }
}
