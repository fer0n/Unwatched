//
//  NowPlayingControls.swift
//  UnwatchedWidget
//

#if os(iOS)
import AppIntents
import SwiftUI
import UnwatchedShared

struct NowPlayingControls: View {
    static let playSize: CGFloat = 46
    static let playSymbolSize: CGFloat = 28
    static let sideSize: CGFloat = 36
    static let wideSideSize: CGFloat = 26

    let state: NowPlayingWidgetState
    let isPlaying: Bool
    let sideButtons: NowPlayingSideButtons
    let color: Color
    var showsAllButtons = false
    /// Extends the tap areas, as near misses would open the app.
    var tapPadding = EdgeInsets(
        top: 0,
        leading: NowPlayingWidgetView.padding,
        bottom: NowPlayingWidgetView.padding,
        trailing: NowPlayingWidgetView.padding
    )

    var body: some View {
        HStack(spacing: 0) {
            ForEach(sideActions(forward: false), id: \.self) { sideButton($0, forward: false) }
            playButton
            ForEach(sideActions(forward: true).reversed(), id: \.self) { sideButton($0, forward: true) }
        }
        .padding(.bottom, -tapPadding.bottom)
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var playButton: some View {
        if state.playOpensApp, !isPlaying {
            Button(intent: NowPlayingWidgetOpenAndPlayIntent(videoId: nil)) { playLabel(isPlaying: false) }
                .accessibilityLabel("play")
        } else {
            NowPlayingButton(action: isPlaying ? .pause : .play) { playLabel(isPlaying: isPlaying) }
                .accessibilityLabel(isPlaying ? "pause" : "play")
        }
    }

    private func playLabel(isPlaying: Bool) -> some View {
        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
            .font(.system(size: Self.playSymbolSize, weight: .black))
            .foregroundStyle(color)
            .contentTransition(.symbolEffect(.replace))
            .animation(.snappy, value: isPlaying)
            .frame(width: Self.playSize, height: Self.playSize)
            .padding(.bottom, tapPadding.bottom)
            .contentShape(.rect)
    }

    private func sideButton(_ action: NowPlayingWidgetAction, forward: Bool) -> some View {
        let isOutermost = action == sideActions(forward: forward).first
        let edge: Alignment = forward ? .trailing : .leading
        let leading = isOutermost && !forward ? tapPadding.leading : 0
        let trailing = isOutermost && forward ? tapPadding.trailing : 0
        // without the chapter buttons, seek sits halfway to the edge
        let isAlone = showsAllButtons && state.chapters.isEmpty

        return NowPlayingButton(action: action) {
            sideLabel(action, forward: forward)
                .foregroundStyle(color)
                .frame(width: showsAllButtons ? Self.wideSideSize : Self.sideSize, height: Self.sideSize)
                .frame(maxWidth: .infinity, alignment: isOutermost && !isAlone ? edge : .center)
                .frame(height: Self.playSize)
                .padding(.leading, leading)
                .padding(.trailing, trailing)
                .padding(.bottom, tapPadding.bottom)
                .contentShape(.rect)
        }
        // not on the row, as uneven tap areas would push play off center
        .padding(.leading, -leading)
        .padding(.trailing, -trailing)
        .accessibilityLabel(accessibilityLabel(action))
    }

    /// From the edge inwards.
    private func sideActions(forward: Bool) -> [NowPlayingWidgetAction] {
        let chapter: NowPlayingWidgetAction = forward ? .nextChapter : .previousChapter
        let seek: NowPlayingWidgetAction = forward ? .seekForward : .seekBackward
        if state.chapters.isEmpty {
            return [seek]
        }
        if showsAllButtons {
            return [chapter, seek]
        }
        return [sideButtons == .chapters ? chapter : seek]
    }

    @ViewBuilder
    private func sideLabel(_ action: NowPlayingWidgetAction, forward: Bool) -> some View {
        if action == .nextChapter || action == .previousChapter {
            Image(systemName: forward ? Const.nextChapterSF : Const.previousChapterSF)
                .font(.system(size: 19, weight: .semibold))
        } else if state.seekButtonsShowNumber {
            SeekNumberLabel(seconds: state.seekSeconds, forward: forward, size: 14)
        } else {
            Image(systemName: SeekSymbol.name(forward: forward, seconds: state.seekSeconds))
                .font(.system(size: 22, weight: .semibold))
                .offset(y: -0.7)
        }
    }

    private func accessibilityLabel(_ action: NowPlayingWidgetAction) -> LocalizedStringKey {
        switch action {
        case .nextChapter: "nextChapter"
        case .previousChapter: "previousChapter"
        case .seekForward: "seekForward"
        case .seekBackward: "seekBackward"
        case .play: "play"
        case .pause: "pause"
        }
    }
}

/// A `Toggle` dims right on tap, a `Button` doesn't.
struct NowPlayingButton<Label: View>: View {
    let action: NowPlayingWidgetAction
    var videoId: String?
    @ViewBuilder let label: Label

    var body: some View {
        Toggle(isOn: false, intent: NowPlayingWidgetIntent(action, videoId: videoId)) { label }
            .toggleStyle(LabelOnlyStyle())
            .accessibilityRemoveTraits(.isToggle)
            .accessibilityAddTraits(.isButton)
    }
}

private struct LabelOnlyStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
#endif
