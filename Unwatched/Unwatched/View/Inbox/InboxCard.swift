//
//  InboxCard.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
import SwiftData

/// A single inbox video, shown as a card in the inbox card stack
struct InboxCard: View, Equatable {
    nonisolated static func == (lhs: InboxCard, rhs: InboxCard) -> Bool {
        lhs.content == rhs.content && lhs.layout == rhs.layout
    }

    @Environment(NavigationManager.self) private var navManager
    @Environment(PlayerManager.self) private var player
    @Environment(\.modelContext) private var modelContext
    @AppStorage(Const.podcastSideArtwork) private var podcastSideArtwork = false

    let video: Video
    let layout: Layout
    private let content: Content

    @ScaledMetric private var titleSize = 19
    @ScaledMetric private var infoSize = 13
    @ScaledMetric(wrappedValue: InboxCardActionBar.buttonSize) private var actionBarSize
    @ScaledMetric private var durationRadius: CGFloat = 8
    @ScaledMetric private var durationPadding: CGFloat = 5
    @ScaledMetric private var durationFontSize: CGFloat = 16

    private static let cornerRadius: CGFloat = 28
    static let contentPadding: CGFloat = 14

    init(video: Video, layout: Layout) {
        self.video = video
        self.layout = layout
        self.content = Content(video: video)
    }

    var body: some View {
        layout.container {
            thumbnail
            details(video.sortedChapterData)
        }
        #if os(visionOS)
        // the window is glass already: a plate gives the depth the shadow stands in for elsewhere
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        #else
        .background(Color.insetBackgroundColor)
        .clipShape(.rect(cornerRadius: Self.cornerRadius, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        #endif
    }

    /// Everything below the title gives way from the bottom up as the card gets shorter: the
    /// description first, then the chapters, and the title itself sheds lines last
    private func details(_ chapters: [SendableChapter]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            info
                .padding(.top, 8)

            if !chapters.isEmpty {
                // chips can't shrink, they go as a whole rather than clipping mid-row
                CollapsingSectionLayout(spacing: 8) {
                    InboxCardChapters(video: video, chapters: chapters, bleedEdges: layout.chapterBleedEdges)
                }
                .layoutPriority(-1)
            }

            description
                .layoutPriority(-2)
        }
        .padding(.horizontal, Self.contentPadding)
        .padding(.top, 12)
        .padding(.bottom, InboxCardActionBar.topPadding + actionBarSize + InboxCardActionBar.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture(perform: openDetail)
    }

    private var thumbnail: some View {
        Color.clear
            .frame(width: layout.mediaSize.width, height: layout.mediaSize.height)
            .overlay { media }
            .overlay(alignment: .bottomTrailing) {
                if video.duration != nil || video.isYtShort == true || video.noDuration == true {
                    VideoListItemDurationOverlay(
                        video: video,
                        videoDuration: video.duration,
                        roughDuration: nil,
                        radius: durationRadius,
                        padding: durationPadding,
                        font: .system(size: durationFontSize)
                    )
                    .padding(10)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: playVideo)
            .accessibilityElement()
            .accessibilityLabel("play")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, playVideo)
    }

    /// Podcast cover art is square, the same as in the video lists: it keeps its own shape in the card's video-shaped
    /// slot instead of being cropped to fill it.
    private var squareArtwork: Bool {
        video.isAudioOnly == true
    }

    /// Cover alone on the card, like the detail page
    private var floatingArtwork: Bool {
        squareArtwork && podcastSideArtwork
    }

    @ViewBuilder
    private var media: some View {
        if floatingArtwork {
            floatingCover
        } else {
            Color.clear
                .overlay {
                    ZStack {
                        if squareArtwork {
                            ArtworkBackdrop(urls: content.imageUrls)
                        }
                        artwork
                    }
                }
                .clipped()
        }
    }

    private var floatingCover: some View {
        artwork
            .clipShape(.rect(cornerRadius: Self.cornerRadius - Self.contentPadding, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
            .padding([.top, .horizontal], Self.contentPadding)
            .padding(.bottom, layout.isHorizontal ? Self.contentPadding : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: layout.isHorizontal ? .topLeading : .top)
    }

    private var artwork: some View {
        // 4:3 thumbnails have black bars baked in, fill 16:9 first to crop them off
        Color.clear
            .aspectRatio(squareArtwork ? 1 : Const.defaultVideoAspectRatio,
                         contentMode: squareArtwork ? .fit : .fill)
            .overlay {
                CachedImageView(urls: content.imageUrls) { image in
                    image
                        .resizable()
                        .scaledToFill()
                } placeholder: {
                    Color.backgroundColor
                }
            }
    }

    private var title: some View {
        Text(verbatim: content.title)
            .font(.system(size: titleSize, weight: .semibold))
            .multilineTextAlignment(.leading)
            .foregroundStyle(.primary)
            .lineLimit(1...3)
            .frame(idealWidth: 200)
    }

    private var info: some View {
        HStack(spacing: 5) {
            source

            if let published = content.published {
                Text(verbatim: Const.dotString)
                Text(verbatim: published)
                    .lineLimit(1)
                    .fixedSize()
            } else if let start = content.scheduledStart {
                Text(verbatim: Const.dotString)
                // a Button, not a Menu: a Menu label would swallow the card's swipe
                Button {
                    navManager.deferRequest = DeferRequest(video: video, context: .inboxCards)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "clock")
                            .accessibilityHidden(true)
                        Text(verbatim: start)
                            .lineLimit(1)
                    }
                    .fixedSize()
                    .foregroundStyle(Color.deferred)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("deferVideo")
            }
        }
        .font(.system(size: infoSize))
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var source: some View {
        if let playlistTitle = content.playlistTitle, let subscriptionTitle = content.subscriptionTitle {
            PlaylistAndChannel {
                sourceButton(playlistTitle, action: openPlaylist)
            } channel: {
                sourceButton(subscriptionTitle, action: openChannel)
            }
        } else if let subscriptionTitle = content.subscriptionTitle {
            sourceButton(subscriptionTitle, action: openChannel)
        }
    }

    private func sourceButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .lineLimit(1)
                .textCase(.uppercase)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    @ViewBuilder
    private var description: some View {
        if let description = content.description {
            CollapsingSectionLayout(spacing: 10) {
                Text(description)
                    .font(.system(size: infoSize))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(1...)
            }
            .clipped()
        }
    }

    private func playVideo() {
        VideoService.insertQueueEntries(videos: [video], modelContext: modelContext)
        player.playVideo(video)
        navManager.handlePlay()
        Signal.videoAction("play", .inboxCards)
        Signal.playbackStarted(VideoListContext.inboxCards.rawValue)
    }

    private func openDetail() {
        navManager.pushVideoDetail(video)
        video.isNew = false
    }

    private func openChannel() {
        navManager.pushChannel(of: video)
    }

    private func openPlaylist() {
        navManager.pushSubscription(subscription: video.playlistSubscription)
    }

    /// Everything the card shows, read from the video once per update instead of during layout
    private struct Content: Equatable {
        /// more than can fit onto a card
        static let descriptionLimit = 600

        let title: String
        let playlistTitle: String?
        let subscriptionTitle: String?
        let description: AttributedString?
        let published: String?
        let scheduledStart: String?
        let imageUrls: [URL?]
        /// Not shown, keeps `==` from missing chapters that arrive after the card was built
        let chapterCount: Int

        init(video: Video) {
            title = video.title.isEmpty ? video.youtubeId : video.title
            if let playlistTitle = video.playlistTitle, video.uploaderChannelId != nil,
               let uploader = video.uploaderTitle {
                self.playlistTitle = playlistTitle
                subscriptionTitle = uploader
            } else {
                playlistTitle = nil
                subscriptionTitle = video.channelDisplayTitle
            }

            if let text = video.videoDescription, !text.isEmpty {
                description = AttributedString(inlineMarkdown: text, limit: Self.descriptionLimit)
            } else {
                description = nil
            }

            scheduledStart = video.formattedScheduledStart
            published = scheduledStart == nil ? video.publishedDate?.formattedRelative : nil

            imageUrls = [
                UrlService.getImageUrl(video.displayThumbnailUrl, .large),
                UrlService.getImageUrl(video.displayThumbnailUrl, .medium)
            ]
            chapterCount = (video.chapters?.count ?? 0) + (video.mergedChapters?.count ?? 0)
        }
    }
}

private func dummyLayout(_ size: CGSize) -> InboxCard.Layout {
    InboxCard.Layout(available: size, minDetailHeight: InboxCard.Layout.baseDetailHeight)
}

#Preview {
    let size = CGSize(width: 350, height: 500)

    InboxCard(video: DataProvider.dummyVideo, layout: dummyLayout(size))
        .previewEnvironments()
        .frame(width: size.width, height: size.height)
        .padding()
        .background(Color.backgroundColor)
}

#Preview("landscape") {
    let size = CGSize(width: 780, height: 300)

    InboxCard(video: DataProvider.dummyVideo, layout: dummyLayout(size))
        .previewEnvironments()
        .frame(width: size.width, height: size.height)
        .padding()
        .background(Color.backgroundColor)
}
