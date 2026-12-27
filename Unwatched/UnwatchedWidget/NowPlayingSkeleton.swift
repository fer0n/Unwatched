//
//  NowPlayingSkeleton.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI
import UnwatchedShared
import WidgetKit

struct NowPlayingSkeleton: View {
    let family: WidgetFamily

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                player
            case .systemLarge:
                VStack(spacing: NowPlayingQueueView.spacing) {
                    player
                        .frame(height: NowPlayingQueueView.playerHeight)
                    ForEach(0..<NowPlayingWidgetState.maxQueueItems, id: \.self) { _ in row }
                }
            default:
                small
            }
        }
        .foregroundStyle(.primary.opacity(0.1))
        .unredacted()
        .accessibilityHidden(true)
    }

    private var player: some View {
        HStack(spacing: NowPlayingWideView.spacing) {
            RoundedRectangle(cornerRadius: NowPlayingWideView.cornerRadius)
                .aspectRatio(1, contentMode: .fit)
            VStack(alignment: .leading, spacing: 0) {
                Capsule().frame(width: 60, height: 9)
                Spacer(minLength: 4)
                Capsule().frame(width: 120, height: 13)
                Spacer(minLength: 4)
                Capsule().frame(height: 8)
                Spacer(minLength: 4)
                Circle()
                    .frame(width: NowPlayingControls.playSymbolSize, height: NowPlayingControls.playSymbolSize)
                    .frame(maxWidth: .infinity)
                    .frame(height: NowPlayingControls.playSize)
            }
        }
    }

    private var row: some View {
        HStack(spacing: NowPlayingQueueRow.spacing) {
            RoundedRectangle(cornerRadius: NowPlayingQueueRow.cornerRadius)
                .frame(width: NowPlayingQueueRow.artworkWidth, height: NowPlayingQueueRow.artworkHeight)
            VStack(alignment: .leading, spacing: 6) {
                Capsule().frame(width: 150, height: 10)
                Capsule().frame(width: 80, height: 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var small: some View {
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
    }

    private var sideButton: some View {
        Circle()
            .frame(width: 24, height: 24)
            .frame(width: NowPlayingControls.sideSize)
    }
}
#endif
