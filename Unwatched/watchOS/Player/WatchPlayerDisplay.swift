//
//  WatchPlayerDisplay.swift
//  UnwatchedWatch
//

import Foundation
import UnwatchedShared

/// What the player page draws, whichever player it is pointed at: the watch's own or the phone's.
struct WatchPlayerDisplay {
    var isPlaying = false
    var isLoading = false
    var title: String?
    var chapterTitle: String?
    var channelTitle: String?
    var artworkUrls: [URL?] = []
    var isSquare = false
    var timeline = WatchTimeline()
    var chapters: [WatchRemoteChapter] = []
    var hasChapters = false
    var hasNextChapter = false
    var errorMessage: String?
    /// Nothing is loaded yet, so the controls offer what playing would start.
    var isUpNext = false
    /// How far the seek buttons move in what is playing.
    var seek = WatchSeek.default

    init(phone state: WatchRemoteState?) {
        guard let state else { return }
        isPlaying = state.isPlaying
        title = state.title
        chapterTitle = state.chapterTitle
        channelTitle = state.channelTitle
        artworkUrls = [state.chapterImageUrl, state.thumbnailUrl]
        isSquare = state.isAudioOnly
        timeline = WatchTimeline(phone: state)
        chapters = state.chapters ?? []
        hasChapters = state.hasChapters || !chapters.isEmpty
        hasNextChapter = state.hasNextChapter
        seek = WatchSeek(seconds: state.seekSeconds ?? state.defaultSeekSeconds)
    }

    @MainActor
    init(local player: WatchAudioPlayer, upNext: Video?) {
        let video = player.video ?? upNext
        isUpNext = player.video == nil && upNext != nil
        isPlaying = player.isPlaying
        isLoading = player.isLoading
        errorMessage = player.errorMessage
        title = video?.title
        let chapter = player.currentChapter
        chapterTitle = chapter?.title
        channelTitle = video?.subscription?.title
        artworkUrls = [chapter?.imageUrl, video?.displayThumbnailUrl]
        isSquare = video?.isAudioOnly == true
        timeline = isUpNext
            ? WatchTimeline(position: video?.elapsedSeconds ?? 0, duration: video?.duration)
            : player.timeline
        chapters = player.remoteChapters
        hasChapters = player.video != nil && !player.chapters.isEmpty
        hasNextChapter = player.hasNextChapter
        // What is playing was resolved when it started; nothing is playing yet in the up-next
        // state, so that one is looked up here, where no timeline is running.
        seek = isUpNext
            ? WatchSeek(seconds: video.flatMap(Tag.seekSecondsTag(for:))?.seekSeconds)
            : player.seekIntervals
    }

}

/// How far the seek buttons move, in either direction.
struct WatchSeek: Equatable {
    var back: Double
    var forward: Double

    /// 15/30 only until the phone has sent a duration.
    static var `default`: WatchSeek {
        let seconds = UserDefaults.standard.double(forKey: Const.doubleTapSeekDuration)
        return seconds > 0 ? WatchSeek(back: seconds, forward: seconds) : WatchSeek(back: 15, forward: 30)
    }

    init(back: Double, forward: Double) {
        self.back = back
        self.forward = forward
    }

    init(seconds: Double?) {
        guard let seconds, seconds > 0 else {
            self = .default
            return
        }
        self.init(back: seconds, forward: seconds)
    }
}

/// The controls, as something both players can be asked for.
enum WatchPlayerAction {
    case togglePlay
    case seek(Double)
    case previousChapter
    case nextChapter

    var remoteCommand: WatchRemoteCommand {
        switch self {
        case .togglePlay: .togglePlay
        case .seek(let seconds): .seek(seconds)
        case .previousChapter: .previousChapter
        case .nextChapter: .nextChapter
        }
    }
}
