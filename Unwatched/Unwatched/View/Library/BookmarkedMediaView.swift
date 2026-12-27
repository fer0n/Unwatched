import SwiftUI
import SwiftData
import UnwatchedShared

struct BookmarkedMediaView: View {

    @State var mediaListVM = MediaListVM(listId: "bookmarked")

    var body: some View {
        ZStack {
            MyBackgroundColor()

            if mediaListVM.hasNoVideos {
                ContentUnavailableView("noBookmarkedVideosYet",
                                       systemImage: "bookmark.slash.fill",
                                       description: Text("noBookmarkedVideosYetDescription"))
            } else {
                VideosViewAsync(
                    mediaListVM: $mediaListVM,
                    sorting: [SortDescriptor<Video>(\.bookmarkedDate, order: .reverse)],
                    filter: #Predicate<Video> { $0.bookmarkedDate != nil }
                )
                .listStyle(.plain)
            }
        }
        .concentricMacWorkaround()
        .myNavigationTitle("bookmarkedVideos")
    }
}

#Preview {
    BookmarkedMediaView()
        .modelContainer(DataProvider.previewContainer)
        .environment(NavigationManager())
        .environment(RefreshManager())
        .environment(PlayerManager())
}
