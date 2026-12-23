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
            picker
        } label: {
            MenuItemLabel(
                title: "stackOrder",
                value: String(localized: order.title),
                systemImage: "arrow.up.arrow.down"
            )
        }
    }

    private var picker: LiveMenuPicker<QueueStackOrder> {
        LiveMenuPicker(
            selection: $order,
            values: QueueStackOrder.allCases,
            name: { String(localized: $0.title) },
            systemImage: \.systemImage
        )
    }

    #if !os(macOS)
    var menu: UIMenu {
        UIMenu(
            title: String(localized: "stackOrder"),
            subtitle: String(localized: order.title),
            children: [picker.element]
        )
    }
    #endif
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
                skipWatchedToggle
            }
        } label: {
            MenuItemLabel(title: "autoFill", value: value, systemImage: "arrow.down.circle")
        }
    }

    private var value: String {
        isOn ? String(localized: "keepReadyCount \(keepReady)") : String(localized: "off")
    }

    private var onOffPicker: LiveMenuPicker<Bool> {
        LiveMenuPicker(selection: $isOn, values: [true, false], name: { String(localized: $0 ? "on" : "off") })
    }

    private var keepReadyPicker: LiveMenuPicker<Int> {
        LiveMenuPicker(
            title: "keepReady",
            selection: $keepReady,
            values: Const.stackKeepReadyOptions,
            name: { $0.formatted() }
        )
    }

    private var directionPicker: LiveMenuPicker<Bool> {
        LiveMenuPicker(
            title: "autoFillDirection",
            selection: $newestFirstInManualOrder,
            values: [false, true],
            name: { String(localized: ($0 ? QueueStackOrder.newestFirst : .oldestFirst).title) }
        )
    }

    private var skipWatchedToggle: LiveMenuToggle {
        LiveMenuToggle(title: "autoFillSkipWatched", isOn: $skipWatched)
    }

    #if !os(macOS)
    var menu: UIMenu {
        var children = [onOffPicker.element, keepReadyPicker.element]
        if order == .manual {
            children.append(directionPicker.element)
        }
        children.append(UIMenu(options: .displayInline, children: [skipWatchedToggle.element]))
        return UIMenu(title: String(localized: "autoFill"), subtitle: value, children: children)
    }
    #endif
}
