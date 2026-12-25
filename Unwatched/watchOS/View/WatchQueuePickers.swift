//
//  WatchQueuePickers.swift
//  UnwatchedWatch
//

import SwiftData
import SwiftUI
import UnwatchedShared

enum PlaybackDevice: CaseIterable {
    case watch
    case phone

    var name: String {
        switch self {
        case .watch: "Apple Watch"
        case .phone: "iPhone"
        }
    }

    var symbol: String {
        switch self {
        case .watch: "applewatch"
        case .phone: "iphone"
        }
    }
}

struct DevicePicker: View {
    @Binding var selected: PlaybackDevice
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(PlaybackDevice.allCases, id: \.self) { device in
            PickerRow(name: device.name, symbol: device.symbol, isSelected: device == selected) {
                selected = device
                dismiss()
            }
        }
        .navigationTitle("watchPlayOn")
    }
}

struct TagPicker: View {
    let tags: [Tag]
    @Binding var selected: Tag?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            row(nil, name: String(localized: "watchAllVideos"), symbol: "list.bullet")
            ForEach(tags) { tag in
                row(tag, name: tag.name, symbol: tag.displaySymbol)
            }
        }
        .navigationTitle("watchFilter")
    }

    private func row(_ tag: Tag?, name: String, symbol: String) -> some View {
        PickerRow(
            name: name,
            symbol: symbol,
            isSelected: tag?.persistentModelID == selected?.persistentModelID
        ) {
            selected = tag
            dismiss()
        }
    }
}

private struct PickerRow: View {
    let name: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label(name, systemImage: symbol)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
