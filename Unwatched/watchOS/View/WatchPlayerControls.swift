//
//  WatchPlayerControls.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared

enum WatchSeekNumberSize: Int, CaseIterable, Identifiable {
    case small = 16
    case medium = 20
    case large = 24
    case extraLarge = 28

    static let key = "watchSeekNumberSize"

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Large"
        case .extraLarge: "Extra large"
        }
    }
}

enum WatchSeekNumberWeight: String, CaseIterable, Identifiable {
    case semibold, bold, heavy, black

    static let key = "watchSeekNumberWeight"

    var id: String { rawValue }

    var title: String { rawValue.capitalized }

    var weight: Font.Weight {
        switch self {
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        }
    }
}

struct WatchPlayerControls: View {
    let display: WatchPlayerDisplay
    let perform: (WatchPlayerAction) -> Void

    @AppStorage(Const.seekButtonsShowNumber) private var showNumber = Const.seekButtonsShowNumberDefault
    @AppStorage(WatchSeekNumberSize.key) private var sizeRaw = WatchSeekNumberSize.medium.rawValue
    @AppStorage(WatchSeekNumberWeight.key) private var weightRaw = WatchSeekNumberWeight.black.rawValue

    @State private var tapped = false
    @State private var backTapped = false
    @State private var forwardTapped = false

    var body: some View {
        HStack(spacing: 0) {
            seekButton(forward: false)
            Spacer(minLength: 0)
            playButton
            Spacer(minLength: 0)
            seekButton(forward: true)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact, trigger: tapped)
        .padding(.horizontal, 10)
    }

    private var playButton: some View {
        Button {
            tapped.toggle()
            perform(.togglePlay)
        } label: {
            Image(systemName: display.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 35, weight: .black))
                // On the image rather than the tap: `isPlaying` also turns over on its own.
                .contentTransition(.symbolEffect(.replace, options: .speed(2)))
                .animation(.snappy(duration: 0.2), value: display.isPlaying)
                .symbolEffect(.pulse, isActive: display.isLoading)
                .frame(width: 50, height: Self.height)
                .contentShape(.rect)
        }
        .disabled(display.isLoading)
    }

    private func seekButton(forward: Bool) -> some View {
        let seconds = forward ? display.seek.forward : display.seek.back
        return Button {
            tapped.toggle()
            if forward { forwardTapped.toggle() } else { backTapped.toggle() }
            perform(.seek(forward ? seconds : -seconds))
        } label: {
            seekLabel(forward: forward, seconds: seconds)
                .frame(width: 40, height: Self.height)
                .contentShape(.rect)
        }
        .disabled(display.isUpNext)
    }

    @ViewBuilder
    private func seekLabel(forward: Bool, seconds: Double) -> some View {
        if !showNumber {
            Image(systemName: WatchSeek.symbol(forward: forward, seconds: seconds))
                .font(.system(size: 25, weight: .semibold))
        } else {
            SeekNumberLabel(
                seconds: seconds,
                forward: forward,
                size: CGFloat((WatchSeekNumberSize(rawValue: sizeRaw) ?? .medium).rawValue),
                weight: (WatchSeekNumberWeight(rawValue: weightRaw) ?? .black).weight,
                tapTrigger: forward ? forwardTapped : backTapped
            )
        }
    }

    private static let height: CGFloat = 40
}
