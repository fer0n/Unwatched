//
//  HandleVideoListItemTab.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
import OSLog
import SwiftData

struct HandleVideoListItemTap: ViewModifier {
    @Environment(NavigationManager.self) private var navManager
    @Environment(\.modelContext) var modelContext
    @Environment(PlayerManager.self) private var player
    @Environment(\.videoListContext) private var listContext

    let videoData: VideoData
    let action: VideoListItemTapAction

    #if os(macOS)
    @Environment(\.videoListShowsUploader) private var showsUploader
    #endif

    func body(content: Content) -> some View {
        #if os(iOS) || os(visionOS)
        let tappable = content
            .contentShape(Rectangle())
            .onTapGesture(perform: handleTap)
        if action == .openDetail {
            tappable
                .accessibilityAction(.default, openDetail)
                .accessibilityAction(named: Text("play"), play)
        } else {
            tappable
        }
        #else
        content
            .modifier(VideoListItemMouseHandling(onClick: handleClick))
        #endif
    }

    private func handleTap() {
        switch action {
        case .play: play()
        case .openDetail: openDetail()
        }
    }

    #if os(macOS)
    private func handleClick(on area: VideoListItemMouseArea) {
        switch area {
        case .play: play()
        case .source: VideoListItemDetails.handleSourceTap(videoData, showsUploader: showsUploader)
        case .details: openDetail()
        }
    }
    #endif

    private var video: Video? {
        let video = VideoService.getVideoModel(from: videoData, modelContext: modelContext)
        if video == nil {
            Log.error("no video to tap")
        }
        return video
    }

    private func openDetail() {
        guard let video else { return }
        navManager.pushVideoDetail(video)
        video.isNew = false
    }

    private func play() {
        guard let video else { return }
        Signal.videoAction("play", listContext)
        Signal.playbackStarted(listContext.rawValue)
        if listContext == .queue {
            player.playbackTag = navManager.queueTag
        }
        Task {
            VideoService.insertQueueEntries(videos: [video], modelContext: modelContext)
        }
        player.playVideo(video)
        navManager.handlePlay()
    }
}

enum VideoListItemTapAction {
    case play, openDetail
}

extension View {
    func handleVideoListItemTap(_ videoData: VideoData, _ action: VideoListItemTapAction) -> some View {
        self.modifier(HandleVideoListItemTap(videoData: videoData, action: action))
    }
}
