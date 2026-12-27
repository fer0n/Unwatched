//
//  HandleMediaListItemTab.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
import OSLog
import SwiftData

struct HandleMediaListItemTap: ViewModifier {
    @Environment(NavigationManager.self) private var navManager
    @Environment(\.modelContext) var modelContext
    @Environment(PlayerManager.self) private var player
    @Environment(\.videoListContext) private var listContext

    let videoData: VideoData
    let action: MediaListItemTapAction
    var onTap: (() -> Void)?
    var onDetailTap: (() -> Void)?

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
                .accessibilityAction(.default, onDetailTap ?? openDetail)
                .accessibilityAction(named: Text("play"), play)
        } else {
            tappable
        }
        #else
        content
            .modifier(MediaListItemMouseHandling(onClick: handleClick))
        #endif
    }

    private func handleTap() {
        onTap?()
        switch action {
        case .play: play()
        case .openDetail: (onDetailTap ?? openDetail)()
        }
    }

    #if os(macOS)
    private func handleClick(on area: MediaListItemMouseArea) {
        switch area {
        case .play: play()
        case .source: MediaListItemDetails.handleSourceTap(videoData, showsUploader: showsUploader)
        case .details: (onDetailTap ?? openDetail)()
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
        TapHaptic.play(mutingSheetHaptics: true)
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

enum MediaListItemTapAction {
    case play, openDetail
}

extension View {
    func handleMediaListItemTap(
        _ videoData: VideoData,
        _ action: MediaListItemTapAction,
        onTap: (() -> Void)? = nil,
        onDetailTap: (() -> Void)? = nil
    ) -> some View {
        self.modifier(HandleMediaListItemTap(videoData: videoData, action: action, onTap: onTap, onDetailTap: onDetailTap))
    }
}
