//
//  NowPlayingSkeleton.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI

struct NowPlayingSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: NowPlayingArtwork.cornerRadius)
                    .frame(width: NowPlayingArtwork.width, height: NowPlayingArtwork.height)
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().frame(width: 48, height: 9)
                    Capsule().frame(width: 34, height: 9)
                }
            }
            Spacer(minLength: 4)
            Capsule().frame(width: 96, height: 13)
            Spacer(minLength: 4)
            Capsule().frame(height: 8)
            Spacer(minLength: 4)
            HStack {
                sideButton
                Spacer()
                Circle()
                    .frame(width: NowPlayingControls.playSymbolSize, height: NowPlayingControls.playSymbolSize)
                    .frame(width: NowPlayingControls.playSize, height: NowPlayingControls.playSize)
                Spacer()
                sideButton
            }
        }
        .foregroundStyle(.primary.opacity(0.1))
        .unredacted()
        .accessibilityHidden(true)
    }

    private var sideButton: some View {
        Circle()
            .frame(width: 24, height: 24)
            .frame(width: NowPlayingControls.sideSize)
    }
}
#endif
