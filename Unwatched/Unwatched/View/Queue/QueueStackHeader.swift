//
//  QueueStackHeader.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct QueueStackHeader: View {
    @CloudStorage(Const.unwatchedPremiumAcknowledged) private var premium: Bool = false
    @Environment(\.modelContext) private var modelContext
    @Environment(NavigationManager.self) private var navManager

    @State private var fillMemory = QueueStackFillMemory()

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
        QueueStackOrderMenu(order: orderBinding)
        if let source = autoFillSource {
            if premium || stack.isAutoFilling {
                autoFillMenu(source)
            } else {
                Button {
                    _ = guardPremium("stacks")
                } label: {
                    MenuItemLabel(title: "autoFill", value: String(localized: "off"), systemImage: "arrow.down.circle")
                }
                .containsPremium()
            }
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

    private func autoFillMenu(_ source: Subscription) -> some View {
        QueueStackAutoFillMenu(
            isOn: isAutoFillingBinding(source),
            keepReady: keepReadyBinding(source),
            skipWatched: skipWatchedBinding,
            newestFirstInManualOrder: fillDirectionBinding(source),
            order: stack.order
        )
    }

    private var autoFillSource: Subscription? {
        stack.isAutoFilling ? stack.subscription : fillMemory.source(modelContext) ?? stack.autoFillSource
    }

    private var keepReady: Int {
        stack.keepReady ?? fillMemory.keepReady ?? Const.stackKeepReadyDefault
    }

    private var fillsNewestFirst: Bool {
        fillMemory.keepReady == nil
            ? QueueStackService.fillOrder(of: stack) == .newestFirst
            : stack.fillsNewestFirst
    }

    private func changeFilling(_ change: () -> Void) {
        fillMemory.change(stack, change)
        try? modelContext.save()
        QueueStackFiller.shared.schedule(modelContext)
    }

    private var orderBinding: Binding<QueueStackOrder> {
        Binding {
            stack.order
        } set: { order in
            withAnimation {
                changeFilling {
                    QueueStackService.setOrder(order, of: stack, modelContext: modelContext)
                }
            }
        }
    }

    private func isAutoFillingBinding(_ source: Subscription) -> Binding<Bool> {
        Binding {
            stack.isAutoFilling
        } set: { isOn in
            guard isOn != stack.isAutoFilling else { return }
            if isOn {
                startFilling(from: source, keepReady: keepReady, newestFirst: fillsNewestFirst)
            } else {
                changeFilling {
                    QueueStackService.stopFilling(stack, modelContext: modelContext)
                }
            }
        }
    }

    private func keepReadyBinding(_ source: Subscription) -> Binding<Int> {
        Binding {
            keepReady
        } set: { count in
            if stack.isAutoFilling {
                changeFilling { stack.keepReady = count }
            } else {
                startFilling(from: source, keepReady: count, newestFirst: fillsNewestFirst)
            }
        }
    }

    private func fillDirectionBinding(_ source: Subscription) -> Binding<Bool> {
        Binding {
            fillsNewestFirst
        } set: { newestFirst in
            if stack.isAutoFilling {
                changeFilling {
                    QueueStackService.setFillDirection(newestFirst: newestFirst, of: stack)
                }
            } else {
                startFilling(from: source, keepReady: keepReady, newestFirst: newestFirst)
            }
        }
    }

    private func startFilling(from source: Subscription, keepReady: Int, newestFirst: Bool) {
        guard guardPremium("stacks") else { return }
        changeFilling {
            QueueStackService.startFilling(stack, from: source, keepReady: keepReady, newestFirst: newestFirst)
        }
    }

    private var skipWatchedBinding: Binding<Bool> {
        Binding {
            stack.skipWatched
        } set: { skipWatched in
            changeFilling {
                stack.skipWatched = skipWatched
                stack.remainingCount = nil
            }
        }
    }
}
