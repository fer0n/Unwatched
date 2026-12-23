//
//  QueueStackHeader.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct QueueStackHeader: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(NavigationManager.self) private var navManager

    let stack: QueueStack
    let onCollapse: () -> Void

    var body: some View {
        StackHeader(onCollapse: onCollapse) {
            title
        } menuItems: {
            menuItems
        }
    }

    private var title: some View {
        HStack(spacing: 4) {
            Text(stack.listName)
            if stack.order != .manual {
                Image(systemName: stack.order.systemImage)
                    .imageScale(.small)
                    .accessibilityLabel(stack.order.title)
            }
        }
    }

    @ViewBuilder private var menuItems: some View {
        orderPicker
        if let source = stack.autoFillSource {
            autoFillMenu(source)
        }
        if let channel = stack.autoStackSource {
            SubscriptionAutoStackSetting(subscription: channel, preferring: stack)
        }
        Button("renameStack", systemImage: "pencil") {
            navManager.renamedStack = stack
        }
        Button("ungroupStack", systemImage: "square.stack.3d.up.slash.fill") {
            withAnimation {
                QueueStackService.dissolve(stack, modelContext: modelContext)
                try? modelContext.save()
            }
        }
    }

    private var orderPicker: some View {
        Picker(selection: orderBinding) {
            ForEach(QueueStackOrder.allCases) { order in
                Label(order.title, systemImage: order.systemImage).tag(order)
            }
        } label: {
            Label("stackOrder", systemImage: "arrow.up.arrow.down")
        }
        .pickerStyle(.menu)
    }

    private func autoFillMenu(_ source: Subscription) -> some View {
        Menu {
            Picker("autoFill", selection: autoFillBinding(source)) {
                Text("off").tag(Int?.none)
                ForEach(Const.stackKeepReadyOptions, id: \.self) { count in
                    Text("keepReadyCount \(count)").tag(Optional(count))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()

            if stack.isAutoFilling {
                Section {
                    Toggle("autoFillSkipWatched", isOn: skipWatchedBinding)
                    if stack.order == .manual {
                        Picker(selection: fillDirectionBinding) {
                            Text(QueueStackOrder.oldestFirst.title).tag(false)
                            Text(QueueStackOrder.newestFirst.title).tag(true)
                        } label: {
                            Label("autoFillDirection", systemImage: "arrow.up.arrow.down")
                        }
                        .pickerStyle(.menu)
                    }
                }
            }

            Section {
                Text(QueueStackService.fillOrder(of: stack) == .newestFirst
                        ? "autoFillNewestFirstInfo"
                        : "autoFillOldestFirstInfo")
            }
        } label: {
            Label("autoFill", systemImage: "arrow.down.circle")
        }
    }

    private var orderBinding: Binding<QueueStackOrder> {
        Binding {
            stack.order
        } set: { order in
            withAnimation {
                QueueStackService.setOrder(order, of: stack, modelContext: modelContext)
                try? modelContext.save()
            }
            QueueStackFiller.shared.schedule(modelContext)
        }
    }

    private func autoFillBinding(_ source: Subscription) -> Binding<Int?> {
        Binding {
            stack.isAutoFilling ? stack.keepReady : nil
        } set: { count in
            if let count {
                if stack.isAutoFilling {
                    stack.keepReady = count
                } else {
                    QueueStackService.startFilling(stack, from: source, keepReady: count)
                }
            } else {
                QueueStackService.stopFilling(stack, modelContext: modelContext)
            }
            try? modelContext.save()
            QueueStackFiller.shared.schedule(modelContext)
        }
    }

    private var fillDirectionBinding: Binding<Bool> {
        Binding {
            stack.fillsNewestFirst
        } set: { newestFirst in
            QueueStackService.setFillDirection(newestFirst: newestFirst, of: stack)
            try? modelContext.save()
            QueueStackFiller.shared.schedule(modelContext)
        }
    }

    private var skipWatchedBinding: Binding<Bool> {
        Binding {
            stack.skipWatched
        } set: { skipWatched in
            stack.skipWatched = skipWatched
            try? modelContext.save()
            QueueStackFiller.shared.schedule(modelContext)
        }
    }
}
