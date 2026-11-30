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
            .overlay(TapHandler(onTap: handleTap))
        #endif
    }

    private func handleTap() {
        switch action {
        case .play: play()
        case .openDetail: openDetail()
        }
    }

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

#if os(macOS)
// workaround: .tapGesture breaks .onMove on macOS
class TapHandlerView: NSView {
    var onTap: () -> Void

    init(onTap: @escaping () -> Void) {
        self.onTap = onTap
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        var keepOn = true
        var hasDraggedBeyondThreshold = false
        let startLocation = event.locationInWindow

        // Use a mouse-tracking loop as otherwise mouseUp events are not delivered
        while keepOn {
            guard let nextEvent = self.window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) else { continue }

            switch nextEvent.type {
            case .leftMouseDragged:
                if !hasDraggedBeyondThreshold {
                    let deltaX = abs(nextEvent.locationInWindow.x - startLocation.x)
                    let deltaY = abs(nextEvent.locationInWindow.y - startLocation.y)
                    if deltaX > 3 || deltaY > 3 {
                        hasDraggedBeyondThreshold = true
                        super.mouseDown(with: event)
                        keepOn = false
                    }
                }

            case .leftMouseUp:
                onTap()
                keepOn = false
                return

            default: break
            }
        }
    }
}

struct TapHandler: NSViewRepresentable {
    let onTap: () -> Void

    func makeNSView(context: Context) -> TapHandlerView {
        TapHandlerView(onTap: onTap)
    }

    func updateNSView(_ nsView: TapHandlerView, context: Context) {
        nsView.onTap = onTap
    }
}
#endif

extension View {
    func handleVideoListItemTap(_ videoData: VideoData, _ action: VideoListItemTapAction) -> some View {
        self.modifier(HandleVideoListItemTap(videoData: videoData, action: action))
    }
}
