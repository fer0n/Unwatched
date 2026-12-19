//
//  WatchPlayerControls.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared

struct WatchPlayerControls: View {
    let display: WatchPlayerDisplay
    let perform: (WatchPlayerAction) -> Void

    var body: some View {
        HStack(spacing: 0) {
            seekButton(forward: false)
            Spacer(minLength: 0)
            playButton
            Spacer(minLength: 0)
            seekButton(forward: true)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }

    private var playButton: some View {
        Button {
            perform(.togglePlay)
        } label: {
            Image(systemName: display.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 31, weight: .bold))
                // On the image rather than the tap: `isPlaying` also turns over on its own.
                .contentTransition(.symbolEffect(.replace))
                .animation(.default, value: display.isPlaying)
                .symbolEffect(.pulse, isActive: display.isLoading)
                .frame(width: 46, height: Self.height)
                .contentShape(.rect)
        }
        .disabled(display.isLoading)
    }

    private func seekButton(forward: Bool) -> some View {
        let seconds = forward ? display.seek.forward : display.seek.back
        return Button {
            perform(.seek(forward ? seconds : -seconds))
        } label: {
            Image(systemName: WatchSeek.symbol(forward: forward, seconds: seconds))
                .font(.system(size: 25, weight: .semibold))
                .frame(width: 40, height: Self.height)
                .contentShape(.rect)
        }
        .disabled(display.isUpNext)
    }

    private static let height: CGFloat = 38
}
