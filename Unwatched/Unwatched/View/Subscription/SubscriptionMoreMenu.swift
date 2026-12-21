//
//  SubscriptionMoreMenu.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct SubscriptionMoreMenu: View {
    @Bindable var subscription: Subscription
    @Binding var showFilter: Bool

    @Environment(\.pageForegroundColor) var pageForegroundColor
    @Environment(\.modelContext) var modelContext
    @Environment(RefreshManager.self) var refresher
    @Environment(NavigationManager.self) var navManager
    @AppStorage(Const.browserDisplayMode) var browserDisplayMode: BrowserDisplayMode = .inApp
    @State private var pendingEpisodeLimit: PendingEpisodeLimit?

    var body: some View {
        Menu {
            Group {
                if !subscription.isArchived {
                    Button("refresh", systemImage: Const.refreshSF, action: refresh)
                        .disabled(refresher.isLoading)
                }
                Section {
                    if !subscription.isWatchLater {
                        SubscriptionEpisodeLimitSetting(subscription: subscription, pending: $pendingEpisodeLimit)
                        SubscriptionAutoStackSetting(subscription: subscription)
                    }
                    if !subscription.isPodcast && subscription.youtubeChannelId != nil {
                        SubscriptionLiveStreamSetting(subscription: subscription)
                    }
                }
                Section {
                    SubscriptionSkipSetting(subscription: subscription, edge: .intro)
                    SubscriptionSkipSetting(subscription: subscription, edge: .outro)
                    SubscriptionAutoSkipSetting(subscription: subscription)
                }
                Section {
                    SubscriptionSegmentSetting(subscription: subscription, category: .sponsor)
                    SubscriptionSegmentSetting(subscription: subscription, category: .selfPromo)
                    SubscriptionChapterGenerationSetting(subscription: subscription)
                }
                if !subscription.isWatchLater, let imageUrl = subscription.thumbnailUrl {
                    Section {
                        SubscriptionTintSetting(subscription: subscription, imageUrl: imageUrl)
                    }
                }
                Section {
                    SubscriptionTitleFilterButton(
                        showFilter: $showFilter,
                        hasFilter: !subscription.filterText.isEmpty
                    )
                    .containsPremium()
                }
                Section {
                    if browserDisplayMode != .disabled, !subscription.isPodcast,
                       let url = subscription.youtubeUrl() {
                        Button("openInAppBrowser", systemImage: Const.viewInBrowserSF) {
                            navManager.openUrlInApp(.url(url))
                        }
                    }
                    if let shareURL = subscription.youtubeUrl(mobile: false).flatMap(URL.init(string:)) {
                        ShareLink(item: shareURL) {
                            Label("shareVideo", systemImage: Const.shareSF)
                        }
                    }
                    if let rssFeedUrl = subscription.link {
                        ShareLink(item: rssFeedUrl) {
                            Label("shareRssFeed", systemImage: "dot.radiowaves.up.forward")
                        }
                    }
                }
            }
            .environment(\.settingControlStyle, .menuItem)
        } label: {
            CapsuleLabel(text: "") {
                Image(systemName: "ellipsis")
                    .fontWeight(.bold)
            }
        }
        .menuIndicator(.hidden)
        .tint(pageForegroundColor)
        .accessibilityLabel("moreOptions")
        .buttonStyle(CapsuleButtonStyle(primary: false))
        .modifier(EpisodeLimitConfirmation(subscription: subscription, pending: $pendingEpisodeLimit))
    }

    private func refresh() {
        try? modelContext.save()
        let subscriptionId = subscription.persistentModelID
        Task { @MainActor in
            await refresher.refreshSubscription(subscriptionId: subscriptionId, ignoreCache: true)
        }
    }
}
