//
//  VideoListItemThumbnail.swift
//  UnwatchedShared
//

import SwiftUI

/// Renders a video's thumbnail (with duration/progress overlay) from anything conforming to
/// `VideoData` — a live `Video` model or a lightweight `SendableVideo` preview both work, so this
/// is shared between the main app's video lists and the Share Extension's link preview.
public struct VideoListItemThumbnail: View {
    let video: VideoData
    let config: VideoListItemConfig
    let fixedSize: CGSize?
    let largeThumbnail: Bool
    let cornerRadius: CGFloat
    let barHeight: CGFloat?

    let imageUrls: [URL?]

    @Environment(\.displayScale) private var displayScale
    @AppStorage(Const.podcastSideArtwork) private var podcastSideArtwork = false

    public init(
        _ video: VideoData,
        config: VideoListItemConfig,
        size: CGSize? = nil,
        largeThumbnail: Bool = false,
        cornerRadius: CGFloat = Const.videoCornerRadius,
        barHeight: CGFloat? = nil
    ) {
        self.video = video
        self.config = config
        self.fixedSize = size
        self.largeThumbnail = largeThumbnail
        self.cornerRadius = cornerRadius
        self.barHeight = barHeight
        self.imageUrls = [
            ThumbnailUrlService.getImageUrl(video.displayThumbnailUrl, largeThumbnail ? .large : .small),
            ThumbnailUrlService.getImageUrl(video.displayThumbnailUrl, .medium)
        ]
    }

    public var body: some View {
        if squareArtwork {
            // the slot the rest of the list uses, so rows keep lining up, with the cover's own background filling
            // the space the art leaves.
            slot
                .overlay { ArtworkBackdrop(urls: imageUrls, maxPixelSize: maxPixelSize) }
                .overlay { squareArtworkContent }
                .clipShape(shape)
                .artworkBorder(shape)
        } else {
            artwork
                .overlay { thumbnailOverlay() }
                .clipShape(shape)
                .artworkBorder(shape)
        }
    }

    private var maxPixelSize: CGFloat {
        guard let fixedSize else { return Const.maxDecodedImagePixelSize }
        return min(ceil(max(fixedSize.width, fixedSize.height) * displayScale), Const.maxDecodedImagePixelSize)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius)
    }

    @ViewBuilder
    private var squareArtworkContent: some View {
        if podcastSideArtwork {
            HStack(spacing: 0) {
                artwork
                    .layoutPriority(1)
                thumbnailOverlay(sideArtwork: true)
            }
        } else {
            artwork
            thumbnailOverlay()
        }
    }

    private func thumbnailOverlay(sideArtwork: Bool = false) -> some View {
        VideoListItemThumbnailOverlay(
            video: video,
            videoDuration: config.videoDuration,
            barHeight: barHeight,
            sideArtwork: sideArtwork
        )
    }

    /// Podcast cover art is square: filling a 16:9 thumbnail with it cuts off the top and the bottom, so it keeps its
    /// own shape and only the space around it is given up.
    private var squareArtwork: Bool {
        video.isAudioOnly == true
    }

    private var artwork: some View {
        CachedImageView(urls: imageUrls, maxPixelSize: maxPixelSize) { image in
            sized(Color.clear)
                .overlay {
                    image
                        .resizable()
                        .scaledToFill()
                }
        } placeholder: {
            sized(Color.insetBackgroundColor)
        }
        .clipShape(shape)
    }

    @ViewBuilder
    private var slot: some View {
        if let fixedSize {
            Color.clear
                .frame(width: fixedSize.width, height: fixedSize.height)
        } else {
            Color.clear
                .aspectRatio(Const.defaultVideoAspectRatio, contentMode: .fit)
        }
    }

    /// Without a fixed size the thumbnail fills the available width and derives its height from
    /// the video aspect ratio. Measuring the rendered width instead (and feeding it back in via
    /// `@State`) reports the height one layout pass late, which leaves list rows too short for
    /// their content.
    @ViewBuilder
    private func sized(_ content: Color) -> some View {
        if squareArtwork {
            content
                .aspectRatio(1, contentMode: .fit)
        } else if let fixedSize {
            content
                .frame(width: fixedSize.width, height: fixedSize.height)
        } else {
            content
                .aspectRatio(Const.defaultVideoAspectRatio, contentMode: .fit)
        }
    }
}

#Preview {
    VideoListItemThumbnail(
        Video.getDummy(),
        config: VideoListItemConfig(
            hasInboxEntry: false,
            hasQueueEntry: true,
            watched: true,
            isNew: true
        ),
        size: nil
    )
    .environment(ImageCacheManager())
    .environment(\.sizeCategory, .accessibilityExtraExtraExtraLarge)
    .modelContainer(DataProvider.previewContainer)
    .frame(width: 300, height: 300)
    .background(.gray)
}
