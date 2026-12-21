//
//  PodcastArtwork.swift
//  Unwatched
//

import SwiftUI
import AVKit
import SwiftData
import UnwatchedShared

struct PodcastArtworkTapArea: View {
    @Environment(PlayerManager.self) private var player
    private let openFromPlayer = OpenFromPlayerAction()

    let isPinching: Bool

    var body: some View {
        HStack(spacing: 0) {
            half(slowDown: true)
            half(slowDown: false)
        }
    }

    private func half(slowDown: Bool) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                guard let subscription = player.video?.subscription else { return }
                openFromPlayer.open(subscription)
            }
            .modifier(TemporarySpeedPress(slowDown: slowDown, enabled: !isPinching))
    }
}

/// Shared geometry for an audio episode's cover art and the subscription badge that sits on it, so the badge stays
/// concentric with the art it's tucked inside.
private enum PodcastArtworkLayout {
    /// Cover art inset from the player surface.
    static let artInset: CGFloat = 10
    /// Gap between the cover art's edge and the badge.
    static let badgeGap: CGFloat = 12
    static let badgeImageSize: CGFloat = 45
    /// A touch rounder than the standard channel image shape (`ChannelImageShape.cornerFactor`), since the badge
    /// has no other chrome to soften its corners.
    static let badgeImageCornerFactor: CGFloat = ChannelImageShape.cornerFactor + 0.04

    static var badgeImageCornerRadius: CGFloat {
        badgeImageSize * badgeImageCornerFactor
    }

    /// Concentric with the badge sitting `badgeGap` inside the art.
    static var artCornerRadius: CGFloat {
        badgeImageCornerRadius + badgeGap
    }
}

/// The show's cover over an episode's own artwork, standing in for the subscription row that the podcast
/// controls leave out.
struct PodcastSubscriptionBadge: View {
    @Environment(\.displayScale) private var displayScale

    let subscription: Subscription

    private let imageSize = PodcastArtworkLayout.badgeImageSize

    /// The image itself, not an inset within it — the glass has nothing to show but the cover.
    private var shape: AnyShape {
        subscription.isPodcast
            ? AnyShape(RoundedRectangle(cornerRadius: PodcastArtworkLayout.badgeImageCornerRadius,
                                        style: .continuous))
            : AnyShape(Circle())
    }

    var body: some View {
        // Without a cover there's nothing left to show, so the glass would just be an empty tile.
        if let thumbnailUrl = subscription.thumbnailUrl {
            CachedImageView(
                imageUrl: thumbnailUrl,
                maxPixelSize: ceil(imageSize * displayScale)
            ) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.clear
            }
            .frame(width: imageSize, height: imageSize)
            .clipShape(shape)
            .playerControlBackground(in: shape)
            .padding(PodcastArtworkLayout.badgeGap)
            .allowsHitTesting(false)
        }
    }
}

/// Stands in for the video surface of an audio-only episode: the cover art on black, the way a podcast player looks
/// while it plays.
struct PodcastArtwork: View {
    @Environment(\.displayScale) private var displayScale

    /// Tried in order, see `PlayerManager.displayArtworkUrls`.
    let imageUrls: [URL?]
    /// The mini bar is barely taller than the art itself; the full player's inset and rounding would eat it, so there
    /// the art keeps the player's own shape.
    var isMiniPlayer: Bool = false
    /// Badges the art's corner.
    var badgeSubscription: Subscription?
    /// Fills the surface like a video.
    var fillsSurface: Bool = false

    private var cornerRadius: CGFloat {
        isMiniPlayer || fillsSurface ? Const.videoPlayerCornerRadius : PodcastArtworkLayout.artCornerRadius
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    }

    private var inset: CGFloat {
        isMiniPlayer || fillsSurface ? 0 : PodcastArtworkLayout.artInset
    }

    /// Cover art ships at 1400-3000px square, and the mini bar draws it into 75pt: scaling that down happens in the
    /// render pass, unmipmapped, which is what the aliasing on the collapsed art is.
    private var maxPixelSize: CGFloat {
        isMiniPlayer
            ? ceil(Const.playerAboveSheetHeight * displayScale)
            : Const.maxDecodedImagePixelSize
    }

    var body: some View {
        ZStack {
            Color.black
            CachedImageView(urls: imageUrls, maxPixelSize: maxPixelSize) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: fillsSurface ? .fill : .fit)
                    .frame(maxWidth: fillsSurface ? .infinity : nil, maxHeight: fillsSurface ? .infinity : nil)
                    .overlay(alignment: .bottomLeading) {
                        if let badgeSubscription {
                            // fades rather than vanishing, so it goes with the art shrinking
                            PodcastSubscriptionBadge(subscription: badgeSubscription)
                                .opacity(isMiniPlayer ? 0 : 1)
                        }
                    }
            } placeholder: {
                Color.clear
            }
            .clipShape(shape)
            .artworkBorder(shape)
            .padding(.horizontal, inset)
        }
        .allowsHitTesting(false)
    }
}

#Preview("Podcast Artwork") {
    let subscription = Subscription(
        link: URL(string: "https://www.nytimes.com/column/the-daily"),
        title: "The Daily",
        isPodcast: true,
        thumbnailUrl: URL(string:
            "https://image.simplecastcdn.com/images/4f9f4ad8-7fbe-4f56-9f36-780d6d38d9f1/"
            + "4f9f4ad8-7fbe-4f56-9f36-780d6d38d9f1/3000x3000/the-daily-artwork.jpg")
    )

    PodcastArtwork(imageUrls: [subscription.thumbnailUrl], badgeSubscription: subscription)
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(
            cornerRadius: Const.videoPlayerCornerRadius,
            style: .continuous))
        .padding()
}
