//
//  WatchHistoryView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct WatchHistoryView: View {
    @State var mediaListVM = MediaListVM(listId: "watchHistory")

    var body: some View {
        ZStack {
            MyBackgroundColor()

            if mediaListVM.hasNoVideos {
                ContentUnavailableView("noHistoryItems",
                                       systemImage: Const.watchedSF,
                                       description: Text("noHistoryItemsDescription"))
            } else {
                VideosViewAsync(
                    mediaListVM: $mediaListVM,
                    sorting: [SortDescriptor<Video>(\.watchedDate, order: .reverse)],
                    filter: #Predicate<Video> {
                        $0.watchedDate != nil
                    }
                )
            }
        }
        .concentricMacWorkaround()
        .myNavigationTitle("history")
        .paneToolbar {
            ShowStatsItem()
        }
    }
}

#Preview {
    WatchHistoryView()
        .modelContainer(DataProvider.previewContainer)
        .environment(ImageCacheManager())
}
