//
//  QueueStackOptions.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct QueueStackOrderMenu: View {
    @Binding var order: QueueStackOrder

    var body: some View {
        Menu {
            KeepOpenMenuPicker(
                selection: $order,
                values: QueueStackOrder.allCases,
                name: { String(localized: $0.title) },
                systemImage: \.systemImage
            )
        } label: {
            MenuItemLabel(
                title: "stackOrder",
                value: String(localized: order.title),
                systemImage: "arrow.up.arrow.down"
            )
        }
    }
}

struct QueueStackAutoFillMenu: View {
    @Binding var isOn: Bool
    @Binding var keepReady: Int
    @Binding var skipWatched: Bool
    @Binding var newestFirstInManualOrder: Bool
    let order: QueueStackOrder

    var body: some View {
        Menu {
            onOffPicker
            keepReadyPicker
            if order == .manual {
                directionPicker
            }
            Section {
                Toggle("autoFillSkipWatched", isOn: $skipWatched)
                    .keepsMenuOpen()
            }
        } label: {
            MenuItemLabel(title: "autoFill", value: value, systemImage: "arrow.down.circle")
        }
    }

    private var value: String {
        isOn ? String(localized: "keepReadyCount \(keepReady)") : String(localized: "off")
    }

    private var onOffPicker: some View {
        KeepOpenMenuPicker(selection: $isOn, values: [true, false], name: { String(localized: $0 ? "on" : "off") })
    }

    private var keepReadyPicker: some View {
        KeepOpenMenuPicker(
            title: "keepReady",
            selection: $keepReady,
            values: Const.stackKeepReadyOptions,
            name: { $0.formatted() }
        )
    }

    private var directionPicker: some View {
        KeepOpenMenuPicker(
            title: "autoFillDirection",
            selection: $newestFirstInManualOrder,
            values: [false, true],
            name: { String(localized: ($0 ? QueueStackOrder.newestFirst : .oldestFirst).title) }
        )
    }
}
