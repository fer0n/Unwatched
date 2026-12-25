//
//  CreateStackView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct CreateStackView: View {
    @AppStorage(Const.themeColor) private var theme = ThemeColor()
    @AppStorage(Const.createStackOrder) private var order = QueueStackOrder.manual
    @AppStorage(Const.createStackAutoFill) private var autoFill = false
    @AppStorage(Const.createStackKeepReady) private var keepReady = Const.stackKeepReadyDefault
    @AppStorage(Const.createStackSkipWatched) private var skipWatched = true
    @AppStorage(Const.createStackFillsNewestFirst) private var newestFirst = false
    @Environment(\.dismiss) private var dismiss

    let sourceId: PersistentIdentifier?
    let onCreate: (QueueStackTarget) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                MyBackgroundColor()

                MyForm {
                    options
                }
            }
            .safeAreaInset(edge: .bottom) {
                createButtons
            }
            .myTint()
            .myNavigationTitle("createStack")
            .toolbar {
                cancelButton
            }
        }
        .font(.body)
        #if os(macOS)
        .frame(width: 400, height: 380)
        #else
        .presentationDetents([.height(480), .large])
        #endif
    }

    private var options: some View {
        MySection {
            Picker("stackOrder", selection: $order) {
                ForEach(QueueStackOrder.allCases, id: \.self) { order in
                    Text(order.title).tag(order)
                }
            }
            Toggle("autoFill", isOn: isAutoFilling)
                .disabled(sourceId == nil)
            Group {
                Picker("keepReady", selection: $keepReady) {
                    ForEach(Const.stackKeepReadyOptions, id: \.self) { count in
                        Text(count.formatted()).tag(count)
                    }
                }
                Picker("autoFillDirection", selection: effectiveNewestFirst) {
                    Text(QueueStackOrder.oldestFirst.title).tag(false)
                    Text(QueueStackOrder.newestFirst.title).tag(true)
                }
                .disabled(order != .manual)
                Toggle("autoFillSkipWatched", isOn: $skipWatched)
            }
            .disabled(!isAutoFilling.wrappedValue)
        }
    }

    private var isAutoFilling: Binding<Bool> {
        sourceId == nil ? .constant(false) : $autoFill
    }

    private var effectiveNewestFirst: Binding<Bool> {
        order == .manual ? $newestFirst : .constant(order == .newestFirst)
    }

    private var createButtons: some View {
        HStack {
            createButton("queueNext", systemImage: Const.queueNextSF, at: .next)
            createButton("queueLast", systemImage: Const.queueLastSF, at: .last)
        }
        .fontWeight(.medium)
        .padding()
    }

    private func createButton(
        _ title: LocalizedStringKey,
        systemImage: String,
        at end: QueueStackTarget.QueueEnd
    ) -> some View {
        Button {
            create(at: end)
        } label: {
            Label(title, systemImage: systemImage)
                .frame(maxWidth: .infinity)
        }
        .sheetButtonStyle(prominent: true, tint: theme.color, contrast: theme.readableContrastColor)
    }

    private var cancelButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            DismissSheetButton()
        }
    }

    private func create(at end: QueueStackTarget.QueueEnd) {
        let source = autoFill ? sourceId : nil
        let filling = source.map {
            QueueStackAutoFill(
                sourceId: $0,
                keepReady: keepReady,
                skipWatched: skipWatched,
                newestFirstInManualOrder: newestFirst
            )
        }
        onCreate(.new(end, order: order, autoFill: filling))
        dismiss()
    }
}

#Preview {
    CreateStackView(sourceId: Subscription.getDummy().persistentModelID) { _ in }
}
