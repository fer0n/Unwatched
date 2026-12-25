//
//  KeepOpenMenuPicker.swift
//  Unwatched
//

import SwiftUI

struct KeepOpenMenuPicker<Value: Hashable>: View {
    var title: LocalizedStringResource?
    @Binding var selection: Value
    let values: [Value]
    let name: (Value) -> String
    var systemImage: ((Value) -> String)?

    var body: some View {
        Section {
            ForEach(values, id: \.self) { value in
                Toggle(isOn: isSelected(value)) {
                    if let systemImage {
                        Label(name(value), systemImage: systemImage(value))
                    } else {
                        Text(name(value))
                    }
                }
            }
            .keepsMenuOpen()
        } header: {
            // an inline `Picker` doesn't show its title in a menu
            if let title {
                Text(title)
            }
        }
    }

    private func isSelected(_ value: Value) -> Binding<Bool> {
        Binding { selection == value } set: { _ in selection = value }
    }
}
