//
//  QueueListView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

struct ChangedEntry {
    let videoId: PersistentIdentifier
    let youtubeId: String
    let order: Int
}

struct QueueListView: View {
    @AppStorage(Const.enableQueueContextMenu) var enableQueueContextMenu: Bool = false

    @Environment(TinyUndoManager.self) private var undoManager
    @Environment(NavigationManager.self) private var navManager
    @Environment(\.modelContext) private var modelContext
    @Environment(PlayerManager.self) private var player
    @Environment(\.scrollViewProxy) private var scrollProxy

    @State private var expandedStacks = Set<PersistentIdentifier>()
    /// Until `@Query` catches up with a drop.
    @State private var movedQueue: [QueueEntry]?

    private var entries: [QueueEntry] { movedQueue ?? queue }

    @Query var queue: [QueueEntry]

    let filter: QueueFilter
    let title: LocalizedStringKey
    let tag: Tag?
    @Binding var showAll: Bool

    init(
        filter: QueueFilter,
        title: LocalizedStringKey,
        tag: Tag?,
        showAll: Binding<Bool>
    ) {
        self.filter = filter
        self.title = title
        self.tag = tag
        _showAll = showAll
        var descriptor = filter.descriptor(limit: showAll.wrappedValue ? nil : Const.queueFetchLimit)
        descriptor.relationshipKeyPathsForPrefetching.append(\.video)
        _queue = Query(descriptor, animation: .default)
    }

    var body: some View {
        @Bindable var navManager = navManager
        let hasTooManyItems = !showAll && queue.count >= Const.queueFetchLimit

        NavigationStack(path: $navManager.presentedQueue) {
            ZStack {
                MyBackgroundColor()

                if queue.isEmpty {
                    QueueViewUnavailable(isFiltered: filter.isActive, tag: tag)
                }
                // Potential Workaround: always showing the list might avoid a crash
                List {
                    EmptyView()
                        .id(NavigationManager.getScrollId("top", ClearList.queue.rawValue))

                    let rows = QueueListRow.build(entries, expanded: expandedStacks)
                    // no `moveDisabled` on headers and footers: it closes the drop slots above them
                    ForEach(rows) { row in
                        queueRow(row)
                    }
                    .onMove { source, destination in
                        moveRows(rows, source: source, destination: destination)
                    }
                    .myListRowBackground()

                    if hasTooManyItems {
                        Button {
                            withAnimation {
                                showAll = true
                            }
                        } label: {
                            Text("showAllQueueEntries")
                                .font(.headline)
                                .italic()
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .center)
                        }
                        .listRowSeparator(.hidden)
                        #if !os(visionOS)
                        .foregroundColor(.secondary)
                        .listRowBackground(Color.backgroundColor)
                        #endif
                    }

                    if !queue.isEmpty {
                        ClearAllQueueEntriesButton(
                            willClearAll: { willClearAll(queue) }
                        )
                    }
                }
                .scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 1)
                .disabled(queue.isEmpty)
                .environment(\.videoListContext, .queue)
                .environment(\.queueFilter, filter)
            }
            .myNavigationTitle(title, principal: { QueueTagTitle(title: title) })
            .menuRouteDestination()
            .toolbar {
                #if !os(iOS)
                // the title isn't a view here, so the switcher needs a button of its own
                ToolbarItem(placement: .primaryAction) {
                    QueueTagMenu { symbol in
                        if let symbol {
                            Image(systemName: symbol)
                                .font(.footnote)
                                .fontWeight(.bold)
                        }
                    }
                    .accessibilityLabel("filterByTag")
                }
                #endif
                UndoToolbarButton()
                RefreshToolbarContent()
            }
            .myTint()
        }
        .tint(.neutralAccentColor)
        .listStyle(.plain)
        .onAppear {
            navManager.setScrollId("top", ClearList.queue.rawValue)
            QueueStackFiller.shared.schedule(modelContext)
            QueueStackNamer.shared.schedule(modelContext)
        }
        .onChange(of: queue) {
            movedQueue = nil
        }
        .onChange(of: queue.count) {
            QueueStackFiller.shared.schedule(modelContext)
            QueueStackNamer.shared.schedule(modelContext)
        }
        .onDisappear {
            Signal.log(
                "Queue.Count",
                parameters: ["Queue.Count.Value": Signal.bucket(queue.count)],
                throttle: .weekly
            )
        }
    }

    /// Always a single view: the list builds every row when their number isn't known upfront.
    private func queueRow(_ row: QueueListRow) -> some View {
        ZStack {
            switch row {
            case .entry, .stackMember, .deck:
                // one branch, so a drag across a stack's edge keeps the row's view (else UIKit throws)
                entryRow(
                    row.entries[0],
                    deck: row.deck,
                    onDetailTap: row.deckStack.map { stack in { toggle(stack) } },
                    onClear: row.deckStack.map { stack in { clear(stack) } }
                )
            case .stackHeader(let stack, _):
                QueueStackHeader(stack: stack) {
                    toggle(stack)
                }
            case .stackFooter(let stack, let members, _):
                QueueStackFooter(stack: stack, members: members) {
                    toggle(stack)
                    scrollProxy?.revealCollapsedStack(QueueListRow.ID.entry(members[0].persistentModelID))
                }
            }
        }
        .mediaListItemEntry()
        .background {
            if case .stackMember = row {
                QueueStackLine()
            }
        }
    }

    private func entryRow(
        _ entry: QueueEntry,
        deck: MediaListItemDeck? = nil,
        onDetailTap: (() -> Void)? = nil,
        onClear: (() -> Void)? = nil
    ) -> some View {
        ZStack {
            if let video = entry.video {
                let videoId = video.persistentModelID
                let youtubeId = video.youtubeId

                MediaListItem(
                    video,
                    video.youtubeId,
                    config: MediaListItemConfig(
                        hasQueueEntry: true,
                        videoDuration: video.duration,
                        isNew: video.isNew,
                        showAllStatus: false,
                        clearRole: .destructive,
                        queueRole: .destructive,
                        clearAboveBelowList: .queue,
                        showContextMenu: enableQueueContextMenu,
                        showDelete: false,
                        delayQueueAction: true,
                        ),
                    onChange: { reason, order in
                        handleChange(
                            reason,
                            ChangedEntry(
                                videoId: videoId,
                                youtubeId: youtubeId,
                                order: order ?? entry.order
                            ),
                            in: queue
                        )
                    },
                    deck: deck,
                    onDetailTap: onDetailTap,
                    onClear: onClear
                )
                .equatable()
                .id(NavigationManager.getScrollId(entry.video?.youtubeId, ClearList.queue.rawValue))
                .environment(\.rowQueueEntry, RowQueueEntry(entry))
            } else {
                EmptyEntry(entry)
            }
        }
    }

    private func toggle(_ stack: QueueStack) {
        let id = stack.persistentModelID
        withAnimation(.snappy) {
            if expandedStacks.contains(id) {
                expandedStacks.remove(id)
            } else {
                expandedStacks.insert(id)
            }
        }
    }

    private func clear(_ stack: QueueStack) {
        let members = filter.entries(modelContext).filter { $0.stack === stack }
        let wasTopOfQueue = player.isTopOfQueue(order: members.first?.order, modelContext)
        undoManager.registerAction(.restoreStack(QueueStackSnapshot(stack, entries: members)))
        QueueStackService.clear(members, of: stack, modelContext: modelContext)
        try? modelContext.save()
        if wasTopOfQueue {
            player.loadTopmostVideoFromQueue()
        }
    }

    private func moveRows(_ rows: [QueueListRow], source: IndexSet, destination: Int) {
        guard let move = QueueListMove(rows: rows, source: source, destination: destination) else { return }
        let entries = entries
        let sourceIndices = IndexSet(move.moving.compactMap { entry in entries.firstIndex { $0 === entry } })
        let target = move.below.flatMap { below in entries.firstIndex { $0 === below } }.map { $0 + 1 } ?? 0
        guard !sourceIndices.isEmpty else { return }

        // before moving, which saves: a frame with the old stack splits it
        let emptied = move.regroup()
        if !(sourceIndices.count == 1 && (sourceIndices.first == target || sourceIndices.first == target - 1)) {
            VideoService.moveQueueEntry(
                from: sourceIndices,
                to: target,
                updateIsNew: true,
                filter: filter,
                modelContext: modelContext
            )
        }
        for stack in emptied where !stack.isDeleted {
            QueueStackService.deleteIfEmpty(stack, modelContext: modelContext)
        }
        if filter.isActive {
            QueueStackService.repair(modelContext: modelContext)
        }
        movedQueue = entries.sorted { $0.order < $1.order }
        try? modelContext.save()
        QueueStackNamer.shared.schedule(modelContext)
        if target == 0 || sourceIndices.contains(0) {
            player.loadTopmostVideoFromQueue()
        }
    }

    func willClearAll(_ entries: [QueueEntry]) {
        let videoIds = entries.compactMap { $0.video?.persistentModelID }
        undoManager.registerAction(.moveToInbox(videoIds))
    }

    /// - Parameter entries: the filtered queue, so undo covers what the action deleted
    func handleChange(_ reason: VideoChangeReason?, _ entry: ChangedEntry, in entries: [QueueEntry]) {
        guard let reason else {
            return
        }
        switch reason {
        case .clearEverywhere, .moveToInbox, .toggleWatched:
            undoManager.registerAction(
                .restoreToQueue(entry.videoId, order: entry.order)
            )
        case .clearAbove:
            undoManager.handleQueueClearDirection(entry.youtubeId, entries, entry.order, .above)
        case .clearBelow:
            undoManager.handleQueueClearDirection(entry.youtubeId, entries, entry.order, .below)
        case .moveToQueue:
            break
        }
    }
}

#Preview {
    QueueView()
        .modelContainer(DataProvider.previewContainerFilled)
        .environment(NavigationManager())
        .environment(PlayerManager())
        .environment(RefreshManager())
        .environment(ImageCacheManager())
        .environment(TinyUndoManager())
}
