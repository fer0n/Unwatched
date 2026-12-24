//
//  SeriesVideoRows.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

/// A show's videos, the parts of a series stacked where its newest part is.
struct SeriesVideoRows: View {
    @AppStorage(Const.stackSeries) private var stackSeries: Bool = true
    @CloudStorage(Const.unwatchedPremiumAcknowledged) private var premium: Bool = false
    @Environment(\.modelContext) private var modelContext
    @Environment(PlayerManager.self) private var player
    @Environment(\.scrollViewProxy) private var scrollProxy
    @State private var finder = SeriesFinder()
    /// Any part's id, so a stack stays open when it gets more of them
    @State private var expanded = Set<String>()
    @State private var closedByHand = ClosedStacks()

    let items: [Item]
    var isStacked = true
    /// While searching, the items found
    var matches: Set<String>?
    var series: [SeriesFinder.Series]?
    var onNearEnd: (() -> Void)?

    private struct ClosedStacks {
        var matches: Set<String>?
        var ids = Set<String>()
    }

    struct Item: Identifiable {
        let id: String
        let video: any VideoData
        /// Reads relationships, so only the rows shown pay for it
        var config: VideoListItemConfig { makeConfig() }
        private let makeConfig: () -> VideoListItemConfig

        init(id: String, video: any VideoData, config: @escaping @autoclosure () -> VideoListItemConfig) {
            self.id = id
            self.video = video
            makeConfig = config
        }

        init(notInLibrary video: SendableVideo) {
            self.init(id: video.youtubeId, video: video, config: VideoListItemConfig(
                videoDuration: video.duration,
                showAllStatus: false,
                showContextMenu: false,
                showDelete: false
            ))
        }
    }

    var body: some View {
        let rows = rows
        let lastIds = Set(rows.suffix(5).map(\.id))
        ForEach(rows) { row in
            // always a single view: the list builds every row when their number isn't known upfront
            ZStack {
                switch row {
                case .video(let item), .part(let item):
                    VideoListItem(item.video, item.id, config: item.config)
                        .equatable()
                case .deck(let stack):
                    deckRow(stack)
                case .header(let stack):
                    StackHeader {
                        toggle(stack)
                    } title: {
                        Text(stack.listName)
                    } menuItems: {
                        Button("queueNext", systemImage: Const.queueNextSF) { queue(stack, at: 1) }
                        Button("queueLast", systemImage: Const.queueLastSF) { queue(stack, at: -1) }
                    }
                case .footer(let stack):
                    StackFooter(text: stack.summary) {
                        toggle(stack)
                        scrollProxy?.revealCollapsedStack(stack.top.id)
                    }
                }
            }
            .videoListItemEntry()
            .background {
                if case .part = row {
                    QueueStackLine()
                }
            }
            .onAppear {
                if lastIds.contains(row.id) { onNearEnd?() }
            }
            // what was added may all be in a stack that's on screen already
            .onChange(of: items.count) {
                if lastIds.contains(row.id) { onNearEnd?() }
            }
        }
        .myListRowBackground()
    }

    private func deckRow(_ stack: SeriesStack) -> some View {
        VideoListItem(
            stack.top.video,
            stack.top.id,
            config: stack.top.config,
            deck: VideoListItemDeck(
                label: stack.listName,
                hiddenCount: stack.parts.count - 1,
                upcoming: stack.upcoming
            ),
            onDetailTap: { toggle(stack) },
            onQueue: { queue(stack, at: $0) }
        )
        .equatable()
    }

    private var rows: [SeriesRow] {
        guard isStacked, stackSeries, premium else { return items.filter(isMatch).map(SeriesRow.video) }
        let series = series ?? finder.series(in: items.map { SeriesFinder.Release($0.video) })
        guard !series.isEmpty else { return items.filter(isMatch).map(SeriesRow.video) }

        let byId = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var stackOf = [String: Int]()
        for (index, series) in series.enumerated() {
            for id in series.ids { stackOf[id] = index }
        }
        var shown = Set<Int>()
        return items.flatMap { item -> [SeriesRow] in
            guard let index = stackOf[item.id] else { return isMatch(item) ? [.video(item)] : [] }
            guard shown.insert(index).inserted else { return [] }
            let stack = SeriesStack(name: series[index].name, parts: series[index].ids.compactMap { byId[$0] })
            guard stack.parts.contains(where: isMatch) else { return [] }
            guard isExpanded(stack) else { return [.deck(stack)] }
            return [.header(stack)] + stack.parts.map(SeriesRow.part) + [.footer(stack)]
        }
    }

    private func isMatch(_ item: Item) -> Bool {
        matches?.contains(item.id) ?? true
    }

    /// Opens on its own when what was found would be hidden behind the top part.
    private func isExpanded(_ stack: SeriesStack) -> Bool {
        let ids = stack.parts.map(\.id)
        if !expanded.isDisjoint(with: ids) { return true }
        guard !isMatch(stack.top) else { return false }
        return closedByHand.ids.isDisjoint(with: ids) || closedByHand.matches != matches
    }

    private func toggle(_ stack: SeriesStack) {
        let ids = stack.parts.map(\.id)
        withAnimation(.snappy) {
            if isExpanded(stack) {
                expanded.subtract(ids)
                if closedByHand.matches != matches {
                    closedByHand = ClosedStacks(matches: matches)
                }
                closedByHand.ids.formUnion(ids)
            } else {
                expanded.formUnion(ids)
            }
        }
    }

    private func queue(_ stack: SeriesStack, at position: Int) {
        let current = player.video?.youtubeId
        let fillsEmptyQueue = player.isQueueEmpty(modelContext)
        withAnimation {
            let parts = stack.parts
                .filter { $0.id != current }
                .compactMap { VideoService.getVideoModel(from: $0.video, modelContext: modelContext) }
            let unwatched = parts.filter { $0.watchedDate == nil }
            let videos = unwatched.isEmpty ? parts : unwatched
            guard !videos.isEmpty else { return }
            for video in videos { video.isNew = false }
            let queued = QueueStackService.queueAsStack(videos, name: nil, at: position, modelContext: modelContext)
            queued?.name = QueueStackNamer.seriesName(in: videos.map(\.title))
            try? modelContext.save()
        }
        QueueStackNamer.shared.schedule(modelContext)
        if fillsEmptyQueue {
            player.loadTopmostVideoFromQueue()
        }
    }
}
