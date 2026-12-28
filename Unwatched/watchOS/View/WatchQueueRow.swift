//
//  WatchQueueRow.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared

/// One line of the queue, from a stored video or from what the phone says it is playing.
struct WatchQueueRow: View {
    private let title: String
    private let channel: String?
    private let artworkUrl: URL?
    private let isSquare: Bool
    private let trailingSymbol: String?
    private var hiddenCount = 0
    private var upcoming = [QueueStackDeckCard]()

    init(video: Video, isCurrent: Bool, hiddenCount: Int = 0, upcoming: [QueueStackDeckCard] = []) {
        title = video.title
        channel = video.subscription?.title
        artworkUrl = video.displayThumbnailUrl
        isSquare = video.isAudioOnly == true
        trailingSymbol = isCurrent ? Self.playingSymbol : nil
        self.hiddenCount = hiddenCount
        self.upcoming = upcoming
    }

    init(remote: WatchRemoteState) {
        title = remote.title ?? ""
        channel = remote.channelTitle
        artworkUrl = remote.thumbnailUrl
        isSquare = remote.isAudioOnly
        trailingSymbol = remote.isPlaying ? Self.playingSymbol : "iphone"
    }

    var body: some View {
        HStack(spacing: 8) {
            Color(white: 0.3)
                .overlay {
                    ArtworkFill(urls: [artworkUrl], isSquare: isSquare, maxPixelSize: Self.side * 3)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(.rect(cornerRadius: Self.cornerRadius))
                .overlay(alignment: .topTrailing) {
                    if hiddenCount > 0 {
                        Text(verbatim: "\(hiddenCount + 1)")
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .padding(.horizontal, 3)
                            .background(.thinMaterial, in: .rect(cornerRadius: 3))
                            .padding(2)
                            .accessibilityLabel("stackMore \(hiddenCount)")
                    }
                }
                .background {
                    QueueStackDeckCards(
                        upcoming: upcoming,
                        size: size,
                        imageSize: .medium,
                        cornerRadius: Self.cornerRadius,
                        peekHeight: Self.peekHeight,
                        sideInset: Self.peekHeight
                    )
                }
                .padding(.top, CGFloat(upcoming.count) * Self.peekHeight)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.footnote)
                    .lineLimit(2)
                if let channel {
                    Text(channel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            if let trailingSymbol {
                Image(systemName: trailingSymbol)
                    .font(.caption2)
                    .foregroundStyle(.tint)
            }
        }
    }

    private var size: CGSize {
        CGSize(width: Self.side, height: isSquare ? Self.side : Self.side / Const.defaultVideoAspectRatio)
    }

    private static let cornerRadius: CGFloat = 5
    private static let peekHeight: CGFloat = 3
    private static let playingSymbol = "speaker.wave.2.fill"
    private static let side: CGFloat = 44
}
