//
//  TagVideosView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

/// Every video a tag shows.
struct TagVideosView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(NavigationManager.self) private var navManager

    @Query(sort: \Tag.order) private var tags: [Tag]

    @State private var videoListVM = VideoListVM(listId: "tagVideos")
    @AppStorage(Const.tagShowsChannels) private var showsChannels = false

    let tag: Tag

    var body: some View {
        let membership = self.membership

        ZStack {
            MyBackgroundColor()

            if showsChannels {
                TagChannelsList(membership: membership, symbol: tag.displaySymbol)
            } else if membership.isEmpty || videoListVM.hasNoVideos {
                ContentUnavailableView("noVideosYet",
                                       systemImage: tag.displaySymbol,
                                       description: Text("noVideosForTagDescription"))
            } else {
                VideosViewAsync(
                    videoListVM: $videoListVM,
                    sorting: [SortDescriptor<Video>(\.publishedDate, order: .reverse)],
                    filter: membership.filter
                )
            }
        }
        .concentricMacWorkaround()
        .myNavigationTitle(.verbatim(tag.name))
        .paneToolbar(placement: .primaryAction) {
            Menu {
                CheckmarkToggle("videos", systemImage: Const.allVideosViewSF, isOn: !showsChannels) {
                    showsChannels = false
                }
                CheckmarkToggle("channels", systemImage: Const.channelSF, isOn: showsChannels) {
                    showsChannels = true
                }
                Divider()
                Button {
                    navManager.editedTag = .existing(tag)
                } label: {
                    Label("editTag", systemImage: Const.settingsViewSF)
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .accessibilityLabel("moreOptions")
        }
        .onChange(of: membership) { _, newMembership in
            videoListVM.filter = newMembership.filter
            Task {
                await videoListVM.updateData(force: true)
            }
        }
    }

    private var membership: TagMembership {
        var membership = modeMembership
        membership.podcasts = tag.effectivePodcasts(in: tags)
        return membership
    }

    private var modeMembership: TagMembership {
        switch tag.mode {
        case .include:
            TagMembership(
                subscriptionIds: (tag.subscriptions ?? []).map(\.persistentModelID),
                addedVideoIds: (tag.videos ?? []).map(\.youtubeId),
                channelExceptionIds: (tag.excludedVideos ?? []).map(\.youtubeId)
            )
        case .exclude:
            TagMembership(
                subscriptionIds: (tag.subscriptions ?? []).map(\.persistentModelID),
                removedVideoIds: (tag.videos ?? []).map(\.youtubeId),
                isExcluding: true
            )
        case .untagged:
            TagMembership(
                subscriptionIds: Tag.coveredSubscriptions(tags).map(\.persistentModelID),
                removedVideoIds: Tag.coveredVideos(tags).map(\.youtubeId),
                channelExceptionIds: Tag.releasedVideos(tags).map(\.youtubeId),
                isExcluding: true
            )
        }
    }
}

struct TagChannelsList: View {
    @Query(filter: #Predicate<Subscription> { !$0.isArchived })
    private var subscriptions: [Subscription]

    let membership: TagMembership
    let symbol: String

    var body: some View {
        let channels = channels

        if channels.isEmpty {
            ContentUnavailableView("noSubscriptions", systemImage: symbol)
        } else {
            List(channels, id: \.persistentModelID) { subscription in
                TagChannelRow(subscription: subscription)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var channels: [Subscription] {
        let ids = Set(membership.subscriptionIds)
        return subscriptions
            .filter { membership.includes($0, ids: ids) }
            .sorted { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
    }
}

private struct TagChannelRow: View {
    let subscription: Subscription

    var body: some View {
        if let sendable = subscription.toExport {
            NavigationLink(value: sendable) {
                SubscriptionListItem(subscription: sendable)
            }
            .listRowInsets(.vertical, 8)
            .myListRowBackground()
        }
    }
}

/// The videos a tag names one by one, or the ones it takes out of its channels, as a regular video list.
struct TaggedVideosList: View {
    @State private var videoListVM = VideoListVM(listId: "taggedVideos")

    let title: LocalizedStringKey
    let tag: Tag
    var members: KeyPath<Tag, [Video]?> = \.videos

    var body: some View {
        let videoIds = (tag[keyPath: members] ?? []).map(\.youtubeId)

        ZStack {
            MyBackgroundColor()

            if videoIds.isEmpty {
                ContentUnavailableView("noVideosYet",
                                       systemImage: tag.displaySymbol,
                                       description: Text("noVideosForTagDescription"))
            } else {
                VideosViewAsync(
                    videoListVM: $videoListVM,
                    sorting: [SortDescriptor<Video>(\.publishedDate, order: .reverse)],
                    filter: Self.filter(videoIds)
                )
            }
        }
        .concentricMacWorkaround()
        .myNavigationTitle(title)
        .onChange(of: videoIds) { _, newIds in
            videoListVM.filter = Self.filter(newIds)
            Task {
                await videoListVM.updateData(force: true)
            }
        }
    }

    private static func filter(_ videoIds: [String]) -> Predicate<Video>? {
        VideoListView.getVideoFilter(subscriptionIds: [], addedVideoIds: videoIds)
    }
}

/// One value so the view can watch it for changes in a single `onChange`.
struct TagMembership: Equatable {
    var subscriptionIds: [PersistentIdentifier] = []
    var addedVideoIds: [String] = []
    var removedVideoIds: [String] = []
    var channelExceptionIds: [String] = []
    var isExcluding: Bool = false
    var podcasts: TagPodcasts = .listed

    /// A subtractive tag always shows whatever it hasn't taken away.
    var isEmpty: Bool {
        !isExcluding && subscriptionIds.isEmpty && addedVideoIds.isEmpty && podcasts != .all
    }

    func includes(_ subscription: Subscription, ids: Set<PersistentIdentifier>) -> Bool {
        if subscription.isPodcast, podcasts != .listed {
            return podcasts == .all
        }
        return ids.contains(subscription.persistentModelID) != isExcluding
    }

    var filter: Predicate<Video>? {
        let slice = VideoListView.getVideoFilter(
            subscriptionIds: subscriptionIds,
            addedVideoIds: addedVideoIds,
            removedVideoIds: removedVideoIds,
            channelExceptionIds: channelExceptionIds,
            isExcluding: isExcluding
        )
        guard let slice else { return nil }
        switch podcasts {
        case .listed:
            return slice
        case .all:
            return #Predicate<Video> { video in video.mediaUrl != nil || slice.evaluate(video) }
        case .hidden:
            return #Predicate<Video> { video in video.mediaUrl == nil && slice.evaluate(video) }
        }
    }
}

#Preview {
    TagVideosView(tag: Tag(name: "Tech"))
        .modelContainer(DataProvider.previewContainer)
        .environment(NavigationManager())
        .environment(RefreshManager())
        .environment(PlayerManager())
        .environment(ImageCacheManager())
}
