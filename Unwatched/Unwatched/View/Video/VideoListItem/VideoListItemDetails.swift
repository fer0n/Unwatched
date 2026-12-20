//
//  VideoListItemDetails.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct VideoListItemDetails: View {
    @Environment(\.videoListShowsUploader) private var showsUploader

    let video: VideoData
    var episodeNumber: Int?
    var stackLabel: String?

    @ScaledMetric private var titleSize = 15
    @ScaledMetric private var subSize = 14
    @ScaledMetric private var timeSize = 12

    private var sourceTitle: String? {
        (showsUploader ? video.uploaderTitle : video.playlistTitle) ?? video.channelDisplayTitle
    }

    private var videoTitle: String {
        video.title.isEmpty ? video.youtubeId : video.title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(videoTitle)
                .font(.system(size: titleSize, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(3)
                .foregroundStyle(.primary)

            VStack(alignment: .leading, spacing: 3) {
                let infoParts = infoParts
                if !infoParts.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(infoParts.indices, id: \.self) { index in
                            if index > 0 {
                                Text(verbatim: " · ")
                                    .accessibilityHidden(true)
                            }
                            infoParts[index]
                        }
                    }
                    .lineLimit(1)
                    .font(.system(size: timeSize))
                }

                if let subTitle = sourceTitle {
                    Text(subTitle)
                        .font(.system(size: subSize))
                        .lineLimit(1)
                        .textCase(.uppercase)
                        #if os(iOS)
                        .onTapGesture {
                            VideoListItemDetails.handleSourceTap(video, showsUploader: showsUploader)
                        }
                    #elseif os(macOS)
                    .videoListItemMouseArea(.source)
                    #endif
                }
            }
            .foregroundStyle(.secondary)
        }
    }

    private var infoParts: [Text] {
        var parts = [Text]()
        if let stackLabel {
            parts.append(Text("\(Image(systemName: "square.stack")) \(stackLabel)").fontWeight(.semibold))
        }
        if let episodeNumber {
            parts.append(Text(verbatim: "#\(episodeNumber)"))
        }
        if let published = video.publishedDate {
            parts.append(
                Text(published.formattedRelative)
                    .accessibilityLabel(published.formatted(.relative(presentation: .numeric, unitsStyle: .spellOut)))
            )
        }
        if let viewCount = video.viewCount, viewCount > 0 {
            parts.append(Text(verbatim: VideoStatsFormat.views(viewCount)))
        }
        return parts
    }

    static func handleSourceTap(_ video: VideoData, showsUploader: Bool) {
        let navManager = NavigationManager.shared
        let opensPlaylist = !showsUploader && video.playlistTitle != nil
        if !opensPlaylist,
           let video = VideoService.existingVideoModel(from: video, modelContext: DataProvider.mainContext) {
            navManager.pushChannel(of: video)
            return
        }
        guard let sub = video.subscriptionData, opensPlaylist || sub.youtubePlaylistId == nil else { return }
        if let sendable = sub as? SendableSubscription {
            navManager.pushSubscription(sendableSubscription: sendable)
        } else if let subscription = sub as? Subscription {
            navManager.pushSubscription(subscription: subscription)
        }
    }
}

#Preview {
    VideoListItemDetails(video: Video.getDummy())
        .environment(NavigationManager())
        .environment(PlayerManager())
        .environment(ImageCacheManager())
        .padding()
}
