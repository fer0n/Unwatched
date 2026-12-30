//
//  WatchQueueView.swift
//  UnwatchedWatch
//

import SwiftData
import SwiftUI
import UnwatchedShared

/// The queue, in the order the phone put it in, narrowed to one tag at a time.
struct WatchQueueView: View {
    @Environment(WatchNavigator.self) private var navigator

    @Query(sort: \Tag.order) private var tags: [Tag]
    /// The name rather than the model: it survives relaunch, and a missing tag falls back to "all".
    @AppStorage(Const.watchSelectedTagName) private var selectedTagName = ""
    @State private var isPickingTag = false
    @State private var isPickingDevice = false

    private var selectedTag: Tag? {
        tags.first { $0.name == selectedTagName }
    }

    private var selectedTagBinding: Binding<Tag?> {
        Binding(
            get: { selectedTag },
            set: { selectedTagName = $0?.name ?? "" }
        )
    }

    private var device: PlaybackDevice {
        navigator.controlsPhone ? .phone : .watch
    }

    private var deviceBinding: Binding<PlaybackDevice> {
        Binding(
            get: { device },
            set: { navigator.controlsPhone = $0 == .phone }
        )
    }

    var body: some View {
        // Re-created when the tag changes so `@Query` picks up the new descriptor.
        QueueList(filter: QueueFilter(tag: selectedTag, in: tags), tagName: selectedTag?.name)
            .id(selectedTag?.persistentModelID)
            .toolbar {
                // Here rather than on the player page because it decides what a tapped row does.
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isPickingDevice = true
                    } label: {
                        Image(systemName: device.symbol)
                    }
                    .accessibilityLabel("watchPlayOn")
                    .accessibilityValue(device.name)
                    .tint(nil)
                }

                if !tags.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isPickingTag = true
                        } label: {
                            Image(systemName: selectedTag?.displaySymbol ?? "line.3.horizontal.decrease")
                        }
                        .accessibilityLabel("watchFilter")
                        .accessibilityValue(selectedTag?.name ?? String(localized: "watchAllVideos"))
                        .tint(nil)
                    }
                }
            }
            .sheet(isPresented: $isPickingTag) {
                // watchOS has no `Menu`, so the tags get a list of their own.
                TagPicker(tags: tags, selected: selectedTagBinding)
            }
            .sheet(isPresented: $isPickingDevice) {
                DevicePicker(selected: deviceBinding)
            }
    }
}

/// Split out so the `@Query` can take the filter's descriptor through `init`.
private struct QueueList: View {
    @Environment(WatchAudioPlayer.self) private var player
    @Environment(WatchNavigator.self) private var navigator
    @Environment(SyncManager.self) private var syncer
    @Environment(SyncProgress.self) private var progress
    @State private var client = WatchQueueClient.shared
    @Environment(\.modelContext) private var modelContext
    @State private var acted = false
    @State private var moreActions: MoreActions?
    @Query private var entries: [QueueEntry]

    /// Shown as the section's title: the bar has no room for it once the queue is a tab.
    let tagName: String?

    init(filter: QueueFilter, tagName: String?) {
        var descriptor = filter.descriptor()
        descriptor.relationshipKeyPathsForPrefetching.append(\.video)
        _entries = Query(descriptor)
        self.tagName = tagName
    }

    var body: some View {
        if entries.isEmpty && player.video == nil {
            WatchSyncView(showsEmptyQueueNote: true)
        } else {
            list
        }
    }

    private var list: some View {
        List {
            nowPlaying

            if let tagName {
                Section(tagName) {
                    queueRows
                }
            } else {
                queueRows
            }

            Section {
                syncRow
            }
        }
        .sensoryFeedback(.impact, trigger: acted)
        .confirmationDialog(
            Text(verbatim: moreActions?.title ?? ""),
            isPresented: Binding(get: { moreActions != nil }, set: { if !$0 { moreActions = nil } }),
            titleVisibility: .visible,
            presenting: moreActions
        ) { target in
            removeButtons(target.youtubeId)
        }
    }

    /// Pinned above the queue, so getting back to what's playing never depends on scrolling.
    @ViewBuilder
    private var nowPlaying: some View {
        if navigator.controlsPhone, let remote = client.remote, !remote.isEmpty {
            Section("watchNowPlaying") {
                Button {
                    navigator.open(.player)
                } label: {
                    WatchQueueRow(remote: remote)
                }
                .swipeActions(edge: .leading) {
                    if let youtubeId = remote.youtubeId {
                        removeButtons(youtubeId)
                    }
                }
            }
        } else if !navigator.controlsPhone, let video = player.video {
            Section("watchNowPlaying") {
                Button {
                    navigator.open(.player)
                } label: {
                    WatchQueueRow(video: video, isCurrent: true)
                }
                .swipeActions(edge: .leading) {
                    removeButtons(video.youtubeId)
                }
            }
        }
    }

    // filtered first, so the next video tops the stack
    private var runs: [QueueStackRun] {
        let playingId = navigator.controlsPhone ? client.remote?.youtubeId : player.video?.youtubeId
        let shown = entries.filter { entry in
            guard let video = entry.video else { return false }
            return video.youtubeId != playingId
        }
        return QueueStackRun.collapse(shown)
    }

    private var queueRows: some View {
        let runs = runs
        return ForEach(runs) { run in
            if let video = run.top.video {
                Button {
                    navigator.open(.player)
                    if navigator.controlsPhone {
                        Task { await client.play(video) }
                    } else {
                        player.play(video)
                    }
                } label: {
                    WatchQueueRow(
                        video: video,
                        isCurrent: false,
                        hiddenCount: run.hiddenCount,
                        upcoming: run.upcoming
                    )
                }
                .swipeActions(edge: .leading) {
                    rowButtons(video)
                }
            }
        }
        .onMove { source, destination in
            move(runs, from: source, to: destination)
        }
    }

    private var editor: WatchQueueEditor {
        WatchQueueEditor(player: player, navigator: navigator, modelContext: modelContext)
    }

    /// The row "…" was tapped on. By id: a sync can replace the rows while the dialog is open.
    private struct MoreActions {
        let youtubeId: String
        let title: String
    }

    /// On the leading edge: a swipe the other way always turns to the player page.
    @ViewBuilder
    private func rowButtons(_ video: Video) -> some View {
        Button {
            acted.toggle()
            editor.queueNext(video.youtubeId)
        } label: {
            Label("watchQueueNext", systemImage: Const.queueNextSF)
        }
        .tint(.blue)
        Button {
            moreActions = MoreActions(youtubeId: video.youtubeId, title: video.title)
        } label: {
            Label("watchMoreActions", systemImage: "ellipsis")
        }
        .tint(.gray)
    }

    @ViewBuilder
    private func removeButtons(_ youtubeId: String) -> some View {
        removeButton("watchMarkWatched", Const.checkmarkSF, youtubeId, .watched)
            .tint(.green)
        removeButton("watchClear", Const.clearNoFillSF, youtubeId, .cleared)
            .tint(.gray)
    }

    private func removeButton(
        _ title: LocalizedStringKey,
        _ symbol: String,
        _ youtubeId: String,
        _ removal: WatchQueueEditor.Removal
    ) -> some View {
        Button {
            acted.toggle()
            editor.remove(youtubeId, removal)
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    private func move(_ runs: [QueueStackRun], from source: IndexSet, to destination: Int) {
        guard let index = source.first, destination != index, destination != index + 1,
              let youtubeId = runs[index].top.video?.youtubeId else { return }
        let above = destination > 0 ? runs[destination - 1] : nil
        let position: QueuePosition? = if let above {
            above.top.video.map { .after(youtubeId: $0.youtubeId) }
        } else {
            runs.first?.top.video.map { .before(youtubeId: $0.youtubeId) }
        }
        guard let position else { return }
        editor.move(youtubeId, to: position)
    }

    /// A partly-imported queue looks like a complete one; this says more is still coming.
    private var syncRow: some View {
        NavigationLink {
            WatchSyncView()
        } label: {
            Group {
                if progress.isImporting(isSyncing: syncer.isSyncing) {
                    SyncingLabel(isImporting: true, share: progress.share(of: client.totals))
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "gearshape")
                        Text("watchSettings")
                    }
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
    }
}
