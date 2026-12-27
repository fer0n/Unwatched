//
//  TrailingSwipeMoreMenu.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct TrailingSwipeMoreMenu: View {
    @Environment(NavigationManager.self) private var navManager

    var videoData: VideoData
    var color: Color
    var config: MediaListItemConfig
    var setWatched: (Bool) -> Void
    var addVideoToTopQueue: () -> Void
    var addVideoToBottomQueue: () -> Void
    var clearVideoEverywhere: () -> Void
    var canBeCleared: Bool
    var toggleBookmark: () -> Void
    var toggleIsNew: () -> Void
    var moveToInbox: () -> Void
    var addToStack: (QueueStackTarget) -> Void
    var clearList: (ClearList, ClearDirection) -> Void
    var deleteVideo: () -> Void
    var deferMedia: () -> Void

    var body: some View {
        Menu {
            MediaListItemMoreMenuView(
                videoData: videoData,
                config: config,
                setWatched: setWatched,
                addVideoToTopQueue: addVideoToTopQueue,
                addVideoToBottomQueue: addVideoToBottomQueue,
                clearVideoEverywhere: clearVideoEverywhere,
                canBeCleared: canBeCleared,
                toggleBookmark: toggleBookmark,
                toggleIsNew: toggleIsNew,
                moveToInbox: moveToInbox,
                addToStack: addToStack,
                openUrlInApp: { urlString in
                    navManager.openUrlInApp(.url(urlString))
                },
                clearList: clearList,
                deleteVideo: deleteVideo,
                deferMedia: deferMedia
            )
        } label: {
            Label("moreOptions", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .tint(color.swipeShade(.medium))
    }
}
