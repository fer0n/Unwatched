//
//  VideoListItemThumbnailOverlay.swift
//  Unwatched
//

import SwiftUI
import SwiftData

public struct VideoListItemThumbnailOverlay: View {

    let video: VideoData
    var videoDuration: Double?
    // workaround: doesn't update instantly otherwise

    var color: Color?
    var showDuration = true
    var fixedProgressbarHeight: CGFloat?
    /// Beside square cover art: the bar is an outlined capsule inset from the edges.
    var sideArtwork: Bool

    @ScaledMetric var progressbarHeight: CGFloat = 5
    @ScaledMetric var padding: CGFloat = 3
    @ScaledMetric var radius: CGFloat = 6

    public init(
        video: VideoData,
        videoDuration: Double? = nil,
        barHeight: CGFloat? = nil,
        sideArtwork: Bool
    ) {
        self.video = video
        self.videoDuration = videoDuration
        self.fixedProgressbarHeight = barHeight
        self.sideArtwork = sideArtwork
    }

    public var body: some View {
        let roughDuration = roughDuration
        let hasDuration = hasDuration(roughDuration)
        ZStack {
            progressOverlay(hasDuration: hasDuration)
            listItemDuration(hasDuration: hasDuration, roughDuration: roughDuration)
            if video.isPodcast {
                downloadIndicator
            }
        }
    }

    // MARK: - Progress Bar Overlay

    @ViewBuilder
    func progressOverlay(hasDuration: Bool) -> some View {
        let progress = cleanedProgress
        let download = downloadProgress
        // one branch keeps the bar's identity, so the download fill can fade
        if progress != nil || download != nil || hasDuration {
            if sideArtwork {
                SideProgressBar(color: color, progress: progress, download: download, height: trackHeight)
                    .padding([.horizontal, .bottom], insetPadding)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            } else {
                GeometryReader { geo in
                    ProgressBar(
                        color,
                        progress.map { max(radius * 3, geo.size.width * $0) },
                        barHeight,
                        downloadWidth: download.map { geo.size.width * $0 }
                    )
                }
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    func listItemDuration(hasDuration: Bool, roughDuration: Double?) -> some View {
        if hasDuration {
            VideoListItemDurationOverlay(
                video: video,
                videoDuration: videoDuration,
                roughDuration: roughDuration,
                radius: radius,
                padding: padding 
            )
            .padding(.bottom, sideArtwork ? insetPadding + trackHeight + padding : padding + barHeight + 1)
            .padding(.trailing, sideArtwork ? insetPadding : padding + 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }

    var downloadIndicator: some View {
        PodcastDownloadIndicator(video: video, radius: radius, padding: padding)
            .padding(sideArtwork
                ? EdgeInsets(top: insetPadding, leading: 0, bottom: 0, trailing: insetPadding)
                : EdgeInsets(top: 0, leading: padding + 1, bottom: padding + barHeight + 1, trailing: 0))
            .frame(
                maxWidth: .infinity,
                maxHeight: .infinity,
                alignment: sideArtwork ? .topTrailing : .bottomLeading
            )
    }

    // MARK: - Helpers

    private var trackHeight: CGFloat {
        sideArtwork ? barHeight + 1 : barHeight
    }

    private var insetPadding: CGFloat {
        #if os(tvOS)
        padding * 4
        #else
        padding * 2
        #endif
    }

    var barHeight: CGFloat {
        fixedProgressbarHeight ?? progressbarHeight
    }

    private var roughDuration: Double? {
        if videoDuration ?? video.duration == nil {
            return HelperService.getDurationFromChapters(video)
        }
        return nil
    }

    private func hasDuration(_ roughDuration: Double?) -> Bool {
        showDuration && (
            roughDuration != nil
            || (videoDuration ?? video.duration) != nil
            || video.isYtShort == true
            || video.noDuration == true
        )
    }

    /// Read only while downloading or finishing, so downloaded rows skip progress steps.
    private var downloadProgress: Double? {
        let manager = PodcastDownloadManager.shared
        guard video.isPodcast else { return nil }
        if manager.downloadedIds.contains(video.youtubeId),
           !manager.finishingIds.contains(video.youtubeId) {
            return nil
        }
        return manager.downloadProgress[video.youtubeId]
    }

    private var cleanedProgress: Double? {
        guard let elapsed = video.elapsedSeconds, let total = videoDuration ?? video.duration else { return nil }
        // a zero duration (livestream, unfetched) would make this infinite and hand a NaN width to
        // the progress bar's layout
        guard total > 0 else { return nil }
        let progress = elapsed / total
        guard progress.isFinite else { return nil }
        return (progress > 0 && progress < 0.1) ? 0.1 : progress
    }
}
