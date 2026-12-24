//
//  NowPlayingWidgetIntents.swift
//  UnwatchedWidget
//

#if os(iOS)
import AppIntents

enum NowPlayingWidgetAction: String, AppEnum {
    case play
    case pause
    case previousChapter
    case nextChapter
    case seekBackward
    case seekForward

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "nowPlaying" }

    static var caseDisplayRepresentations: [NowPlayingWidgetAction: DisplayRepresentation] {
        [
            .play: "play",
            .pause: "pause",
            .previousChapter: "previousChapter",
            .nextChapter: "nextChapter",
            .seekBackward: "seekBackward",
            .seekForward: "seekForward"
        ]
    }

    @MainActor static var handler: ((NowPlayingWidgetAction, _ inForeground: Bool) async throws -> Void)?
}

/// Runs in the app and may start background audio.
struct NowPlayingWidgetIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "nowPlaying" }
    static let isDiscoverable = false

    @Parameter(title: "nowPlaying")
    var action: NowPlayingWidgetAction

    init() {}

    init(_ action: NowPlayingWidgetAction) {
        self.action = action
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await NowPlayingWidgetAction.handler?(action, false)
        return .result()
    }
}

struct NowPlayingWidgetOpenAndPlayIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource { "play" }
    static let isDiscoverable = false
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        try await NowPlayingWidgetAction.handler?(.play, true)
        return .result()
    }
}
#endif
