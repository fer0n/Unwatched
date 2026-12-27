//
//  LibraryMediaSection.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct LibraryMediaSection: View {
    var body: some View {
        MySection("mediaItems", hasPadding: false) {
            NavigationLink(value: LibraryDestination.watchHistory) {
                LibraryNavListItem("history",
                                   systemName: "checkmark")
            }
            NavigationLink(value: LibraryDestination.bookmarkedVideos) {
                LibraryNavListItem("bookmarkedVideos",
                                   systemName: "bookmark.fill")
            }
            NavigationLink(value: LibraryDestination.sideloading) {
                LibraryNavListItem("sideloads",
                                   systemName: "arrow.forward.circle.fill")
            }
        }
        .symbolVariant(.fill)
    }
}

#Preview {
    LibraryMediaSection()
        .modelContainer(DataProvider.previewContainer)
        .environment(NavigationManager())
        .environment(PlayerManager())
        .environment(RefreshManager())
        .environment(ImageCacheManager())
        .tint(.teal)
}
