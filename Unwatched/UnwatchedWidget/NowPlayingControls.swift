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
    static let sideSize: CGFloat = 36

    let state: NowPlayingWidgetState
    let isPlaying: Bool
    let sideButtons: NowPlayingSideButtons
    let color: Color

    var body: some View {
        HStack(spacing: 0) {
            sideButton(forward: false)
            playButton
            sideButton(forward: true)
        }
        .padding([.horizontal, .bottom], -NowPlayingWidgetView.padding)
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var playButton: some View {
        if state.playOpensApp, !isPlaying {
            Button(intent: NowPlayingWidgetOpenAndPlayIntent()) { playLabel(isPlaying: false) }
                .accessibilityLabel("play")
        } else {
            NowPlayingButton(action: isPlaying ? .pause : .play) { playLabel(isPlaying: isPlaying) }
                .accessibilityLabel(isPlaying ? "pause" : "play")
        }
    }

    private func playLabel(isPlaying: Bool) -> some View {
        Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
            .resizable()
            .symbolRenderingMode(.palette)
            .foregroundStyle(color, color.opacity(0.22))
            .fontWeight(.black)
            .contentTransition(.symbolEffect(.replace))
            .animation(.snappy, value: isPlaying)
            .frame(width: Self.playSize, height: Self.playSize)
            .padding(.bottom, NowPlayingWidgetView.padding)
            .contentShape(.rect)
    }

    private func sideButton(forward: Bool) -> some View {
        let action = sideAction(forward: forward)

        return NowPlayingButton(action: action) {
            sideLabel(forward: forward)
                .foregroundStyle(color)
                .frame(width: Self.sideSize, height: Self.sideSize)
                // near misses would open the app
                .frame(maxWidth: .infinity, alignment: forward ? .trailing : .leading)
                .frame(height: Self.playSize)
                .padding([forward ? .trailing : .leading, .bottom], NowPlayingWidgetView.padding)
                .contentShape(.rect)
        }
        .accessibilityLabel(accessibilityLabel(action))
    }

    private var showsChapters: Bool {
        sideButtons == .chapters && !state.chapters.isEmpty
    }

    private func sideAction(forward: Bool) -> NowPlayingWidgetAction {
        if showsChapters {
            return forward ? .nextChapter : .previousChapter
        }
        return forward ? .seekForward : .seekBackward
    }

    @ViewBuilder
    private func sideLabel(forward: Bool) -> some View {
        if showsChapters {
            Image(systemName: forward ? Const.nextChapterSF : Const.previousChapterSF)
                .font(.system(size: 19, weight: .bold))
        } else if state.seekButtonsShowNumber {
            Text(verbatim: "\(Int(state.seekSeconds.rounded()))")
                .font(.system(size: 21, weight: .black))
                .fontWidth(.compressed)
                .monospacedDigit()
                .lineLimit(1)
                .scaleEffect(x: forward ? 1 : -1, y: 1)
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
private struct NowPlayingButton<Label: View>: View {
    let action: NowPlayingWidgetAction
    @ViewBuilder let label: Label

    var body: some View {
        Toggle(isOn: false, intent: NowPlayingWidgetIntent(action)) { label }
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
