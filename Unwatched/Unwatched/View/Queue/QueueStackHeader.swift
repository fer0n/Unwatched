//
//  QueueStackHeader.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

private struct QueueStackHeaderIcon: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .fontWeight(.listRow)
            .frame(width: QueueStackCapsule.height, height: QueueStackCapsule.height)
            .background(QueueStackCapsule.background, in: Circle())
            .contentShape(Circle())
    }
}

struct QueueStackHeader: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(NavigationManager.self) private var navManager
    @AppStorage(Const.videoListFormat) private var videoListFormat: VideoListFormat = .compact
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let stack: QueueStack
    let onCollapse: () -> Void

    /// Row padding from `videoListItemEntry()` (5) less the header's -2 bottom padding.
    private static let railBridge: CGFloat = 3

    var body: some View {
        ZStack {
            Button(action: onCollapse) {
                title
                    .modifier(QueueStackCapsule())
            }
            .accessibilityHint("collapseStack")
            .alignedWithThumbnail()
            .padding(.horizontal, isCompact ? 0 : Self.sideWidth)

            buttons
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .background(alignment: .bottom) {
            Rectangle()
                .fill(Color.neutralAccentColor.opacity(0.3))
                .frame(width: 3, height: Self.railBridge)
                .alignedWithThumbnail()
                .offset(y: Self.railBridge)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.plain)
        .foregroundStyle(Color.neutralAccentColor)
        .tint(Color.neutralAccentColor)
        .padding(.top, 4)
        .padding(.bottom, -2)
    }

    /// The name, with an arrow for the sort direction unless the order is manual.
    private var title: some View {
        HStack(spacing: 4) {
            Text(stack.listName)
            if stack.order != .manual {
                Image(systemName: stack.order.systemImage)
                    .imageScale(.small)
                    .accessibilityLabel(stack.order.title)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var isCompact: Bool {
        VideoListItemLayout.isCompact(videoListFormat, dynamicTypeSize)
    }

    /// Keeps a centered title clear of the buttons when the thumbnail spans the whole row.
    private static let sideWidth: CGFloat = 84

    private var buttons: some View {
        HStack(spacing: 8) {
            Menu {
                orderPicker
                if let source = stack.autoFillSource {
                    autoFillMenu(source)
                }
                Button("renameStack", systemImage: "pencil") {
                    navManager.renamedStack = stack
                }
                Button("ungroupStack", systemImage: Const.queueStackSF) {
                    withAnimation {
                        QueueStackService.dissolve(stack, modelContext: modelContext)
                        try? modelContext.save()
                    }
                }
            } label: {
                QueueStackHeaderIcon(systemImage: "ellipsis")
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("moreOptions")

            Button(action: onCollapse) {
                QueueStackHeaderIcon(systemImage: "chevron.up")
            }
            .accessibilityLabel("collapseStack")
        }
    }

    private var orderPicker: some View {
        Picker(selection: orderBinding) {
            // a catch-up's order is also the way it walks the show
            ForEach(QueueStackOrder.allCases.filter { !stack.isCatchUp || $0 != .manual }) { order in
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

            if stack.isCatchUp {
                Section {
                    Toggle("autoFillSkipWatched", isOn: skipWatchedBinding)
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
            stack.isCatchUp ? stack.keepReady : nil
        } set: { count in
            if let count {
                if stack.isCatchUp {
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
