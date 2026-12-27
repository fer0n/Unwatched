import SwiftUI
import SwiftData
import UnwatchedShared

struct AllMediaView: View {
    @State var mediaListVM = MediaListVM(listId: "allVideos")
    @State var text = DebouncedText(0.5)

    var body: some View {
        ZStack {
            MyBackgroundColor()
            #if os(iOS)
            SearchableVideos(text: $text)
            #endif
            ContentUnavailableView("noMediaYet",
                                   systemImage: Const.allVideosViewSF,
                                   description: Text("noVideosYetDescription"))
                .opacity(mediaListVM.hasNoVideos ? 1 : 0)
            VStack(spacing: 0) {
                #if os(macOS)
                SearchField(text: $text)
                #endif
                VideosViewAsync(
                    mediaListVM: $mediaListVM,
                    sorting: [SortDescriptor<Video>(\.publishedDate, order: .reverse)],
                    filter: MediaListView.getVideoFilter()
                )
                .opacity(mediaListVM.hasNoVideos ? 0 : 1)
            }
        }
        .onChange(of: text.debounced) {
            mediaListVM.setSearchText(text.debounced)
        }
        .myNavigationTitle("allMedia")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

#Preview {
    NavigationStack {
        AllMediaView()
            .modelContainer(DataProvider.previewContainer)
            .environment(NavigationManager())
            .environment(RefreshManager())
            .environment(PlayerManager())
            .environment(ImageCacheManager())
    }
}
