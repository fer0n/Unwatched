//
//  NowPlayingQueueView.swift
//  UnwatchedWidget
//

#if os(iOS)
import AppIntents
import SwiftUI
import UIKit
import UnwatchedShared
import WidgetKit

struct NowPlayingQueueView: View {
    static let playerHeight: CGFloat = 118
    static let spacing: CGFloat = 8

    let entry: NowPlayingEntry
    let state: NowPlayingWidgetState
    let accent: Color?
    let isOnColor: Bool

    var body: some View {
        let queue = state.queue ?? []

        VStack(spacing: Self.spacing) {
            NowPlayingWideView(
                entry: entry,
                state: state,
                accent: accent,
                isOnColor: isOnColor,
                bottomTapPadding: Self.spacing / 2
            )
            .frame(height: Self.playerHeight)

            Divider()

            if queue.isEmpty {
                Text("noQueueItems")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    ForEach(queue) { item in
                        NowPlayingQueueRow(
                            item: item,
                            artwork: entry.queueArtwork[item.id],
                            isOnColor: isOnColor
                        )
                    }
                    // rows keep their height in a short queue
                    ForEach(queue.count..<max(queue.count, NowPlayingWidgetState.maxQueueItems), id: \.self) { _ in
                        Color.clear
                    }
                }
            }
        }
    }
}

struct NowPlayingQueueArtwork {
    let image: UIImage
    let backdrop: ArtworkBackdrop.Backdrop?

    init(image: UIImage, isSquare: Bool) {
        self.image = image
        backdrop = isSquare ? .init(for: image) : nil
    }
}

struct NowPlayingQueueRow: View {
    static let spacing: CGFloat = 10
    static let cornerRadius: CGFloat = 6
    static let artworkHeight: CGFloat = 36
    static let artworkWidth = artworkHeight * Const.defaultVideoAspectRatio

    let item: NowPlayingWidgetState.QueueItem
    let artwork: NowPlayingQueueArtwork?
    let isOnColor: Bool

    var body: some View {
        Group {
            if item.playOpensApp {
                Button(intent: NowPlayingWidgetOpenAndPlayIntent(videoId: item.id)) { label }
            } else {
                NowPlayingButton(action: .play, videoId: item.id) { label }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.title))
        .accessibilityHint("play")
    }

    private var label: some View {
        HStack(spacing: Self.spacing) {
            thumbnail
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: item.title)
                    .font(.system(size: 14, weight: .semibold))
                Text(verbatim: details)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(NowPlayingWidgetView.secondaryStyle(isOnColor: isOnColor))
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    /// Like `MediaListItemThumbnail`, without the overlays.
    private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius)

        return ZStack(alignment: .leading) {
            if item.hasSquareArtwork {
                backdrop
                NowPlayingArtworkImage(image: artwork?.image)
                    .frame(width: Self.artworkHeight)
                    .clipShape(shape)
            } else {
                NowPlayingArtworkImage(image: artwork?.image)
            }
        }
        .frame(width: Self.artworkWidth, height: Self.artworkHeight)
        .clipShape(shape)
        .artworkBorder(shape)
    }

    @ViewBuilder
    private var backdrop: some View {
        switch artwork?.backdrop {
        case .gradient(let edge, let center):
            ArtworkBackdrop.gradient(edge: edge, center: center)
        case .blurredArt:
            NowPlayingArtworkImage(image: artwork?.image)
                .blur(radius: 8, opaque: true)
        default:
            Color.primary.opacity(0.1)
        }
    }

    private var details: String {
        [item.remaining.map(NowPlayingWidgetView.format), item.channelTitle]
            .compactMap(\.self)
            .joined(separator: " · ")
    }
}
#endif
