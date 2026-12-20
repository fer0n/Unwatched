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
    var onTap: (() -> Void)?
    var onDetailTap: (() -> Void)?

    #if os(macOS)
    @Environment(\.videoListShowsUploader) private var showsUploader
    #endif
    @State private var playHaptic = 0

    func body(content: Content) -> some View {
        #if os(iOS) || os(visionOS)
        let tappable = content
            .contentShape(Rectangle())
            .onTapGesture(perform: handleTap)
            .sensoryFeedback(Const.sensoryFeedback, trigger: playHaptic)
        if action == .openDetail {
            tappable
                .accessibilityAction(.default, onDetailTap ?? openDetail)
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
        onTap?()
        switch action {
        case .play: play()
        case .openDetail: (onDetailTap ?? openDetail)()
        }
    }

    #if os(macOS)
    private func handleClick(on area: VideoListItemMouseArea) {
        switch area {
        case .play: play()
        case .source: VideoListItemDetails.handleSourceTap(videoData, showsUploader: showsUploader)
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
        guard let video else { return }
        Signal.videoAction("play", listContext)
        Signal.playbackStarted(listContext.rawValue)
        if listContext == .queue {
            player.playbackTag = navManager.queueTag
        }
        Task {
            VideoService.insertQueueEntries(videos: [video], modelContext: modelContext)
        }
        let sheetPos = SheetPositionReader.shared
        let sheetPlayedHaptic = sheetPos.sheetPlaysHaptic {
            player.playVideo(video)
            navManager.handlePlay()
        }
        let sheetShown = navManager.showMenu && !sheetPos.bigScreen
        if !(sheetPlayedHaptic && sheetShown) {
            playHaptic += 1
        }
    }
}

enum VideoListItemTapAction {
    case play, openDetail
}

extension View {
    func handleVideoListItemTap(
        _ videoData: VideoData,
        _ action: VideoListItemTapAction,
        onTap: (() -> Void)? = nil,
        onDetailTap: (() -> Void)? = nil
    ) -> some View {
        self.modifier(HandleVideoListItemTap(videoData: videoData, action: action, onTap: onTap, onDetailTap: onDetailTap))
    }
}
