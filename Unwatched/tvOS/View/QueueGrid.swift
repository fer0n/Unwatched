//
//  QueueGrid.swift
//  UnwatchedTV
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct QueueGrid: View {
    @Query private var queue: [QueueEntry]
    @FocusState private var focusedVideo: QueueEntry?

    let isFiltered: Bool
    let tagMenu: QueueTagMenu?
    let openYouTube: (String?) async -> Bool
    let playInApp: (Video) -> Void

    let width: Double = 380
    private let headerMinHeight: Double = 40

    init(
        filter: QueueFilter,
        tagMenu: QueueTagMenu?,
        openYouTube: @escaping (String?) async -> Bool,
        playInApp: @escaping (Video) -> Void
    ) {
        // Not animated: sync imports re-diffing every item made focus stutter on older Apple TVs
        _queue = Query(filter.descriptor())
        self.isFiltered = filter.isActive
        self.tagMenu = tagMenu
        self.openYouTube = openYouTube
        self.playInApp = playInApp
    }

    var body: some View {
        if queue.isEmpty && isFiltered {
            VStack(spacing: 40) {
                tagMenu?.equatable()
                ContentUnavailableView {
                    Label("noQueueItemsInTag", systemImage: "tag")
                } description: {
                    Text("noQueueItemsInTagDescription")
                }
            }
        } else if queue.isEmpty {
            EmptyQueueView()
        } else {
            grid
        }
    }

    private var header: some View {
        HStack {
            tagMenu?.equatable()
            Spacer()
            SyncStatusLabel()
                .font(.caption)
        }
        .frame(minHeight: headerMinHeight)
        .padding(.horizontal, 30)
    }

    private var grid: some View {
        ScrollView {
            // Fixed so the sync label can't move the grid
            VStack(spacing: 24) {
                header
                LazyVGrid(
                    columns: [GridItem(
                        .adaptive(
                            minimum: width + 10
                        )
                    )],
                    alignment: .center,
                    spacing: 10
                ) {
                    ForEach(runs) { run in
                        let entry = run.top
                        QueueEntryListItem(
                            entry,
                            width: width,
                            hiddenCount: run.hiddenCount,
                            upcoming: run.upcoming,
                            openYouTube: openYouTube,
                            playInApp: playInApp,
                            beforeRemove: beforeRemove
                        )
                        .focused($focusedVideo, equals: entry)
                        .padding()
                    }
                }
                .padding()
            }
        }
        .onAppear {
            if focusedVideo == nil,
               let firstEntry = queue.first {
                focusedVideo = firstEntry
            }
        }
    }

    private var runs: [QueueStackRun] {
        QueueStackRun.collapse(queue)
    }

    func beforeRemove(_ entry: QueueEntry) {
        let runs = runs
        guard let currentIndex = runs.firstIndex(where: { $0.top == entry }) else { return }
        let run = runs[currentIndex]
        if run.entries.count > 1 {
            focusedVideo = run.entries[1]
        } else if currentIndex + 1 < runs.endIndex {
            focusedVideo = runs[currentIndex + 1].top
        } else if currentIndex > runs.startIndex {
            focusedVideo = runs[currentIndex - 1].top
        } else {
            focusedVideo = nil
        }
    }
}
