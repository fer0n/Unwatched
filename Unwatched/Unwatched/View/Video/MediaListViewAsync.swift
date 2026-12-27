//
//  MediaListViewAsync.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
import SwiftData

struct VideosViewAsync: View {
    @Environment(\.modelContext) var modelContext

    @Binding var mediaListVM: MediaListVM
    var sorting: [SortDescriptor<Video>] = []
    var filter: Predicate<Video>?

    var body: some View {
        List {
            MediaListViewAsync(mediaListVM: $mediaListVM)
            AsyncPlaceholderWorkaround(mediaListVM: $mediaListVM)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .task {
            mediaListVM.filter = filter
            mediaListVM.setSorting(sorting)
            await mediaListVM.updateData()
        }
        .onChange(of: sorting) {
            mediaListVM.setSorting(sorting, refresh: true)
        }
    }
}

struct AsyncPlaceholderWorkaround: View {
    @Binding var mediaListVM: MediaListVM

    var body: some View {
        // workaround: UITabBar scrollEdgeAppearance pops in and out. Reason: the parent view is showing the
        // regular appearance. (if the parent is showing the scrollEdgeAppearance, it works correctly)
        // When the child appears, the view is initially empty and the tabbar transitions over to a transparent
        // background (e.g. the scrollEdgeAppearance). During the transition, the child has items show up and
        // they appear beneath the tab bar. then the tab bar transition is done and it pops back to being opaque.

        if mediaListVM.videos.isEmpty && mediaListVM.isLoading {
            Spacer()
                // sizing by the list itself loops
                .frame(height: SheetPositionReader.shared.sheetHeight)
                .myListRowBackground()
        }
    }
}

struct MediaListViewAsync: View {
    @Binding var mediaListVM: MediaListVM

    var body: some View {
        ForEach(mediaListVM.videos, id: \.persistentId) { video in
            let config = MediaListItemConfig(
                hasInboxEntry: video.hasInboxEntry,
                hasQueueEntry: video.queueEntry != nil,
                watched: video.watchedDate != nil,
                deferred: video.deferDate != nil,
                isNew: video.isNew,
                async: true
            )

            MediaListItem(
                video,
                video.youtubeId,
                config: config,
                onChange: { _, _ in
                    mediaListVM.updateVideo(video)
                },
                )
            .equatable()
            .mediaListItemEntry()
            .onAppear {
                mediaListVM.loadMoreContentIfNeeded(currentItem: video)
            }
        }
        .myListRowBackground()

        if mediaListVM.isLoading && !mediaListVM.videos.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity)
                .listRowSeparator(.hidden)
                .myListRowBackground()
        }
    }
}
