//
//  CreateStackMenu.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct QueueStackAutoFill {
    let sourceId: PersistentIdentifier
    var keepReady = Const.stackKeepReadyDefault
    var skipWatched = true
    var newestFirstInManualOrder = false
}

extension EnvironmentValues {
    /// The subscription a stack created here can fill itself from
    @Entry var autoFillSource: PersistentIdentifier?
}

struct CreateStackMenu: View {
    @AppStorage(Const.createStackOrder) private var order = QueueStackOrder.manual
    @AppStorage(Const.createStackAutoFill) private var autoFill = false
    @AppStorage(Const.createStackKeepReady) private var keepReady = Const.stackKeepReadyDefault
    @AppStorage(Const.createStackSkipWatched) private var skipWatched = true
    @AppStorage(Const.createStackFillsNewestFirst) private var newestFirst = false
    @Environment(\.autoFillSource) private var autoFillSource

    let addToStack: (QueueStackTarget) -> Void

    var body: some View {
        Menu("createStack", systemImage: "plus") {
            Section {
                Button("queueNext", systemImage: Const.queueNextSF) { create(at: .next) }
                Button("queueLast", systemImage: Const.queueLastSF) { create(at: .last) }
            }
            if autoFillSource != nil {
                Section {
                    orderMenu
                    autoFillMenu
                }
            }
        }
    }

    private var orderMenu: QueueStackOrderMenu {
        QueueStackOrderMenu(order: live($order))
    }

    private var autoFillMenu: QueueStackAutoFillMenu {
        QueueStackAutoFillMenu(
            isOn: live($autoFill),
            keepReady: live($keepReady, turnsOnAutoFill: true),
            skipWatched: live($skipWatched),
            newestFirstInManualOrder: live($newestFirst, turnsOnAutoFill: true),
            order: order
        )
    }

    private func live<Value>(_ option: Binding<Value>, turnsOnAutoFill: Bool = false) -> Binding<Value> {
        Binding {
            option.wrappedValue
        } set: { value in
            option.wrappedValue = value
            if turnsOnAutoFill {
                autoFill = true
            }
            #if !os(macOS)
            UIMenu.updateVisible([orderMenu.menu, autoFillMenu.menu])
            #endif
        }
    }

    private func create(at end: QueueStackTarget.QueueEnd) {
        guard let autoFillSource else {
            addToStack(.new(end))
            return
        }
        let options = QueueStackAutoFill(
            sourceId: autoFillSource,
            keepReady: keepReady,
            skipWatched: skipWatched,
            newestFirstInManualOrder: newestFirst
        )
        addToStack(.new(end, order: order, autoFill: autoFill ? options : nil))
    }
}
