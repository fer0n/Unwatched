//
//  SubscriptionTitleFitlerPreview.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct SubscriptionTitleFitlerPreview: View {
    @State var mediaListVM = MediaListVM(listId: "subscriptionTitleFilterPreview", initialBatchSize: 800)
    @Bindable var subscription: Subscription

    var body: some View {
        TitleFilterContent(
            filterText: $subscription.filterText,
            mediaListVM: $mediaListVM,
            allowOnMatch: $subscription.allowOnMatch,
            filter: videoFilter
        )

        Spacer()
            .frame(height: mediaListVM.hasNoVideos ? 300 : 0)
            .myListRowBackground()
    }

    var videoFilter: Predicate<Video>? {
        MediaListView.getVideoFilter(subscription.persistentModelID)
    }
}
