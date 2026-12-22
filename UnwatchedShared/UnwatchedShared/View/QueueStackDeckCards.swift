//
//  QueueStackDeckCards.swift
//  UnwatchedShared
//

import SwiftUI

public struct QueueStackDeckCard: Equatable {
    let url: URL?
    /// Podcast cover art, drawn square at the leading edge like the row's own thumbnail.
    let isSquare: Bool

    public init(_ video: Video?) {
        url = video?.displayThumbnailUrl
        isSquare = video?.isAudioOnly == true
    }

    public init(thumbnailUrl: URL?, isSquare: Bool) {
        url = thumbnailUrl
        self.isSquare = isSquare
    }
}

public struct QueueStackDeckCards: View {
    let upcoming: [QueueStackDeckCard]
    let size: CGSize?
    let imageSize: ThumbnailUrlService.Size
    let cornerRadius: CGFloat
    let peekHeight: CGFloat
    let sideInset: CGFloat

    @Environment(\.displayScale) private var displayScale

    public init(
        upcoming: [QueueStackDeckCard],
        size: CGSize?,
        imageSize: ThumbnailUrlService.Size,
        cornerRadius: CGFloat = Const.videoCornerRadius,
        peekHeight: CGFloat = 6,
        sideInset: CGFloat = 8
    ) {
        self.upcoming = upcoming
        self.size = size
        self.imageSize = imageSize
        self.cornerRadius = cornerRadius
        self.peekHeight = peekHeight
        self.sideInset = sideInset
    }

    public var body: some View {
        ZStack(alignment: .top) {
            if upcoming.count > 1 {
                card(upcoming[1], dimming: 0.5)
                    .padding(.horizontal, sideInset * 2)
                    .offset(y: -peekHeight * 2)
                    .transition(slideOut(peekHeight * 2))
            }
            if let first = upcoming.first {
                card(first, dimming: 0.3)
                    .padding(.horizontal, sideInset)
                    .offset(y: -peekHeight)
                    .transition(slideOut(peekHeight))
            }
        }
        // lower than the thumbnail, whose top they stick out of
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// The thumbnail's shape, so a card that's narrower is lower as well, cover art included.
    private var aspectRatio: CGFloat {
        guard let size, size.height > 0 else { return Const.defaultVideoAspectRatio }
        return size.width / size.height
    }

    /// From behind the row's thumbnail.
    private func slideOut(_ distance: CGFloat) -> AnyTransition {
        .offset(y: distance).combined(with: .opacity)
    }

    private func card(_ card: QueueStackDeckCard, dimming: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return shape
            .fill(Color.insetBackgroundColor)
            .overlay {
                if let url = card.url {
                    let urls = urls(url)
                    if card.isSquare {
                        // blurred art is larger than the card, which the cover would be sized by
                        Color.clear
                            .overlay { ArtworkBackdrop(urls: urls, maxPixelSize: maxPixelSize) }
                            .overlay(alignment: .leading) {
                                image(urls)
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(shape)
                            }
                    } else {
                        // crops the black bars of 4:3 YouTube images
                        Color.clear
                            .aspectRatio(Const.defaultVideoAspectRatio, contentMode: .fill)
                            .overlay { image(urls) }
                    }
                }
            }
            .overlay(Color.black.opacity(dimming))
            .clipShape(shape)
            .aspectRatio(aspectRatio, contentMode: .fit)
    }

    private func image(_ urls: [URL?]) -> some View {
        CachedImageView(urls: urls, maxPixelSize: maxPixelSize) { image in
            Color.clear
                .overlay {
                    image
                        .resizable()
                        .scaledToFill()
                }
                .clipped()
        } placeholder: {
            Color.clear
        }
    }

    /// As the row's own thumbnail asks for them, to share its cache entry.
    private func urls(_ url: URL) -> [URL?] {
        [ThumbnailUrlService.getImageUrl(url, imageSize), ThumbnailUrlService.getImageUrl(url, .medium)]
    }

    private var maxPixelSize: CGFloat {
        guard let size else { return Const.maxDecodedImagePixelSize }
        return min(ceil(max(size.width, size.height) * displayScale), Const.maxDecodedImagePixelSize)
    }
}
