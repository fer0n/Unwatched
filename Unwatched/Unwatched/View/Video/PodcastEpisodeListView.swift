//
//  PodcastEpisodeListView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

/// A show's episodes: the catalogue comes from the local cache, the state from the `Video` rows
/// that exist for the episodes the user has acted on.
struct PodcastEpisodeListView: View {
    @Environment(RefreshManager.self) private var refresher
    @Query private var touchedVideos: [Video]
    private let viewModel: PodcastEpisodeListVM
    private let feedUrl: URL?
    private let show: SendableSubscription?
    /// Empty: the whole list
    private let searchText: String

    init(subscription: Subscription, viewModel: PodcastEpisodeListVM, searchText: String = "") {
        self.viewModel = viewModel
        self.searchText = searchText
        let subscriptionId = subscription.persistentModelID
        _touchedVideos = Query(
            filter: #Predicate<Video> { $0.subscription?.persistentModelID == subscriptionId },
            animation: .default
        )
        feedUrl = subscription.link
        show = subscription.toExport
    }

    var body: some View {
        let touched = touchedById
        let isSearch = !searchText.isEmpty
        let episodes = isSearch ? (viewModel.searchResults?.episodes ?? []) : viewModel.episodes

        SeriesVideoRows(
            items: episodes.map { item($0, video: touched[$0.youtubeId]) },
            matches: isSearch ? viewModel.searchResults?.matches : nil,
            series: isSearch ? viewModel.searchResults?.series : nil
        ) {
            if !isSearch {
                viewModel.loadMore()
            }
        }

        if isSearch && !viewModel.isSearching && viewModel.searchResults?.matches.isEmpty == true {
            ContentUnavailableView.search(text: searchText)
                .listRowSeparator(.hidden)
                .myListRowBackground()
        }

        // a modifier on `ForEach` applies per row, so the load has to hang off a row that exists
        // before there are any episodes
        loadingRow(isSearch: isSearch)
            .task {
                await viewModel.setUp(feedUrl: feedUrl, show: show)
            }
            // episodes live in `PodcastEpisodeCache`, not in the `Video` rows `@Query` watches,
            // so a refresh that fetched new ones needs to be picked up by hand
            .onChange(of: refresher.isLoading) { _, isLoading in
                guard !isLoading else { return }
                Task {
                    await viewModel.reloadLoadedPages()
                }
            }
    }

    private func item(_ episode: SendableVideo, video: Video?) -> SeriesVideoRows.Item {
        SeriesVideoRows.Item(
            id: episode.youtubeId,
            video: video ?? episode,
            config: VideoListItemConfig(
                hasInboxEntry: video?.inboxEntry != nil,
                hasQueueEntry: video?.queueEntry != nil,
                videoDuration: episode.duration,
                watched: video?.watchedDate != nil,
                deferred: video?.deferDate != nil,
                isNew: video?.isNew ?? false,
                episodeNumber: episode.episodeNumber
            )
        )
    }

    @ViewBuilder
    private func loadingRow(isSearch: Bool) -> some View {
        Group {
            if isSearch ? viewModel.isSearching : (viewModel.isLoading || !viewModel.hasLoadedFirstPage) {
                ProgressView()
                    .frame(maxWidth: .infinity)
            } else {
                Color.clear
                    .frame(height: 0)
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .myListRowBackground()
    }

    private var touchedById: [String: Video] {
        Dictionary(touchedVideos.map { ($0.youtubeId, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
