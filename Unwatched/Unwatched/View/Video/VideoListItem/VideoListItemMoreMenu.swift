//
//  VideoListItemMoreMenu.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct VideoListItemMoreMenuView: View {
    @AppStorage(Const.themeColor) var theme = ThemeColor()
    @Environment(\.pageForegroundColor) var pageForegroundColor
    @AppStorage(Const.browserDisplayMode) var browserDisplayMode: BrowserDisplayMode = .inApp

    var videoData: VideoData
    var config: VideoListItemConfig
    var setWatched: (Bool) -> Void
    var addVideoToTopQueue: () -> Void
    var addVideoToBottomQueue: () -> Void
    var clearVideoEverywhere: () -> Void
    var canBeCleared: Bool
    var toggleBookmark: () -> Void
    var toggleIsNew: () -> Void
    var moveToInbox: () -> Void
    var addToStack: (QueueStackTarget) -> Void
    var openUrlInApp: (String) -> Void
    var clearList: ((ClearList, ClearDirection) -> Void)?
    /// nil hides delete, e.g. on the video's own detail page
    var deleteVideo: (() -> Void)?
    var viewChannel: (() -> Void)?
    var viewPlaylist: (() -> Void)?
    var deferVideo: (() -> Void)?

    private var playlistAction: (() -> Void)? {
        videoData.subscriptionData?.youtubePlaylistId != nil ? viewPlaylist : nil
    }

    /// Older playlist rows don't know their uploader
    private var hasOwnChannel: Bool {
        playlistAction == nil || videoData.channelTitle != nil
    }

    @ViewBuilder
    private var viewPlaylistButton: some View {
        if let playlistAction {
            Button(action: playlistAction) {
                Label("viewPlaylist", systemImage: "rectangle.stack.fill")
            }
        }
    }

    var body: some View {
        VStack {
            #if os(iOS)
            ControlGroup {
                VideoListItemActions(
                    setWatched: setWatched,
                    addVideoToTopQueue: addVideoToTopQueue,
                    addVideoToBottomQueue: addVideoToBottomQueue,
                    clearVideoEverywhere: clearVideoEverywhere,
                    canBeCleared: canBeCleared
                )
            }
            .controlGroupStyle(.compactMenu)
            if playlistAction != nil {
                viewPlaylistButton
                Divider()
            }
            #else
            VideoListItemActions(
                setWatched: setWatched,
                addVideoToTopQueue: addVideoToTopQueue,
                addVideoToBottomQueue: addVideoToBottomQueue,
                clearVideoEverywhere: clearVideoEverywhere,
                canBeCleared: canBeCleared
            )
            Divider()
            if let subscription = videoData.subscriptionData {
                if hasOwnChannel {
                    Button {
                        viewChannel?()
                    } label: {
                        if subscription.isPodcast {
                            Label("viewPodcast", systemImage: Const.podcastSF)
                        } else {
                            Label("viewChannel", systemImage: Const.channelSF)
                        }
                    }
                }
                viewPlaylistButton
                Divider()
            }
            #endif

            Button(action: toggleBookmark) {
                if videoData.bookmarkedDate != nil {
                    Label("bookmarked", systemImage: "bookmark.fill")
                } else {
                    Label("addBookmark", systemImage: "bookmark")
                }
            }
            Button(action: toggleIsNew) {
                if videoData.isNew == true {
                    Label("statusNew", systemImage: "circle.fill")
                } else {
                    Label("addIsNew", systemImage: "circle")
                }
            }
            if config.watched ?? (videoData.watchedDate != nil) {
                Button {
                    setWatched(false)
                } label: {
                    Label("markUnwatched", image: "custom.checkmark.circle.slash.fill")
                }
            }

            if let deferVideo {
                Button(action: deferVideo) {
                    if let deferDate = videoData.deferDate {
                        Label("deferredUntil \(deferDate.formatted(.dateTime.day().month(.abbreviated)))",
                              systemImage: "clock.fill")
                    } else {
                        Label("deferVideo", systemImage: "clock")
                    }
                }
            }

            VideoTagMenu(videoData: videoData)
                .symbolVariant(.fill)

            QueueStackMenu(videoData: videoData, addToStack: addToStack)

            Divider()

            if videoData.hasInboxEntry != true {
                Button("moveToInbox", systemImage: "tray.and.arrow.down.fill", action: moveToInbox)
            }

            if browserDisplayMode != .disabled, let url = videoData.url {
                Button("openInAppBrowser", systemImage: Const.viewInBrowserSF) {
                    openUrlInApp(url.absoluteString)
                }
                .fontWeight(.black)
            }

            if let shareUrl {
                ShareLink(item: shareUrl)
                    .symbolVariant(.fill)
            }

            if let clearList {
                ClearAboveBelowButtons(clearList: clearList, config: config, videoId: videoData.youtubeId)
                    .tint(.red)
            }

            if let deleteVideo, config.showDelete || videoData.subscriptionData == nil {
                Divider()

                ConfirmableMenuButton(helperText: "reallyDeleteVideo") {
                    deleteVideo()
                } label: {
                    Label("delete", systemImage: "trash.fill")
                        .foregroundStyle(.red, .red, .red)
                }
            }
        }
        // swipe actions fill their symbols; the entries pick their own variant
        .environment(\.symbolVariants, .none)
        #if os(macOS)
        .tint(Color.automaticBlack)
        #else
        .tint(pageForegroundColor ?? theme.color)
        #endif
    }

    var shareUrl: URL? {
        UrlService.getShareUrl(videoData).flatMap(URL.init(string:))
    }
}

struct ClearAboveBelowButtons: View {
    @Environment(NavigationManager.self) var navManager
    @Environment(\.scrollViewProxy) var scrollProxy
    @AppStorage(Const.requireClearConfirmation) var requireClearConfirmation: Bool = true

    var clearList: (ClearList, ClearDirection) -> Void
    var config: VideoListItemConfig
    var videoId: String

    var body: some View {
        if let list = config.clearAboveBelowList {
            if requireClearConfirmation {
                ConfirmableMenuButton {
                    clearAbove(list)
                } label: {
                    Label("clearAbove", systemImage: "arrowtriangle.up.fill")
                }

                ConfirmableMenuButton {
                    clearBelow(list)
                } label: {
                    Label("clearBelow", systemImage: "arrowtriangle.down.fill")
                }
            } else {
                Button(role: .destructive) {
                    clearAbove(list)
                } label: {
                    Label("clearAbove", systemImage: "arrowtriangle.up.fill")
                }
                Button(role: .destructive) {
                    clearBelow(list)
                } label: {
                    Label("clearBelow", systemImage: "arrowtriangle.down.fill")
                }
            }
        }
    }

    func clearAbove(_ list: ClearList) {
        withAnimation {
            clearList(list, .above)
        }
        navManager.setScrollId(videoId, list.rawValue)
        if let topElementId = navManager.topListItemId {
            Task {
                try? await Task.sleep(s: 0.3)
                withAnimation {
                    scrollProxy?.scrollTo(topElementId, anchor: .top)
                }
            }
        }
    }

    func clearBelow(_ list: ClearList) {
        withAnimation {
            clearList(list, .below)
        }
    }
}
