//
//  PlayerManager+Transition.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

@MainActor
extension PlayerManager {
    static let videoTransitionFade: Double = 0.4
    private static let videoTransitionTimeout: Double = 5
    private static let firstFrameTimeout: Double = 10

    /// Callers switch videos via `setNextVideo`, which is what triggers this.
    func fadeToNextVideo(_ swap: @escaping @MainActor () -> Void) {
        transitionTask?.cancel()
        transitionCovered = true
        transitionPendingSwap = true
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.videoTransitionFade))
            guard !Task.isCancelled else { return }
            swap()
            self?.transitionPendingSwap = false
            // fallback for a video that never gets going
            try? await Task.sleep(for: .seconds(Self.videoTransitionTimeout))
            if self?.unstarted == false {
                try? await Task.sleep(for: .seconds(Self.firstFrameTimeout))
            }
            guard !Task.isCancelled else { return }
            self?.endVideoTransition()
        }
    }

    func endVideoTransition() {
        // the outgoing video reporting in doesn't end a transition that's still waiting to swap
        guard !transitionPendingSwap else { return }
        transitionTask?.cancel()
        transitionTask = nil
        if transitionCovered { transitionCovered = false }
    }

    func cancelVideoTransition() {
        incomingVideo = nil
        transitionPendingSwap = false
        endVideoTransition()
    }

    var willAutoStartNextVideo: Bool {
        guard transitionCovered else { return false }
        return switch incomingVideo == nil ? videoSource : incomingSource {
        case .userInteraction, .playWhenReady: true
        case .continuousPlay: UserDefaults.standard.bool(forKey: Const.continuousPlay)
        default: false
        }
    }

    var isPlayingOrStarting: Bool {
        willAutoStartNextVideo || isPlaying && incomingVideo == nil
    }

    var isMiniPlayerCovered: Bool {
        transitionCovered && isMiniPlayerShown
    }

    private var isMiniPlayerShown: Bool {
        let sheetPos = SheetPositionReader.shared
        return !sheetPos.bigScreen && !sheetPos.hideMiniPlayer(
            showMenu: NavigationManager.shared.showMenu,
            landscapeFullscreen: sheetPos.landscapeFullscreen
        )
    }

    /// The mini player's artwork grows into the player, so it stays.
    func shouldFadeToBlack(to nextVideo: Video) -> Bool {
        guard let video, !isMiniPlayerShown, !transitionCovered || transitionIsBlack else { return false }
        return showsPicture(video) && showsPicture(nextVideo)
    }

    private func showsPicture(_ video: Video) -> Bool {
        !video.isPodcast && !isAudioOnly(video)
    }

    var showsLoadingThumbnail: Bool {
        isLoading != nil && !(transitionCovered && transitionIsBlack)
    }

    /// A podcast and a video play in different places of the view hierarchy.
    var transitionMovesPlayer: Bool {
        guard let video, let incomingVideo else { return false }
        return video.isPodcast != incomingVideo.isPodcast
            || isAudioOnly != (isAudioOnly(incomingVideo) || startsOnArtwork(incomingVideo))
    }
}

// MARK: - Artwork of the current or the incoming video

@MainActor
extension PlayerManager {
    var displayedVideo: Video? {
        incomingVideo ?? video
    }

    func showsArtworkLayout(_ video: Video) -> Bool {
        usesArtworkLayout(video) || !isCurrent(video) && startsOnArtwork(video)
    }

    /// The current chapter's own image, then the episode's artwork.
    /// YouTube: maxres first (no letterbox), the original as fallback.
    func artworkUrls(for video: Video) -> [URL] {
        let thumbnail = video.displayThumbnailUrl
        let maxres = video.isPodcast ? nil : UrlService.getImageUrl(thumbnail, .max)
        return [chapterImageUrl(for: video), maxres == thumbnail ? nil : maxres, thumbnail].compactMap { $0 }
    }

    /// The show's cover, where the artwork is the episode's or the chapter's own.
    func badgeSubscription(for video: Video) -> Subscription? {
        let hasOwnArtwork = video.thumbnailUrl != nil || chapterImageUrl(for: video) != nil
        return showsArtworkLayout(video) && hasOwnArtwork ? video.subscription : nil
    }

    func miniPlayerWidth(for video: Video) -> CGFloat {
        PlayerView.miniPlayerHeight * miniPlayerAspectRatio(for: video)
    }

    private func miniPlayerAspectRatio(for video: Video) -> Double {
        if showsArtworkLayout(video) { return 1 }
        let playsNatively = video.isPodcast || PlayerSwitchManager.shared.selectedType.playsNatively
        guard playsNatively else { return Const.defaultVideoAspectRatio }
        if isCurrent(video) { return surfaceAspectRatio }
        guard !isAudioOnly(video),
              let ratio = video.settingsSubscription?.customAspectRatio,
              ratio.isUsableAspectRatio else { return Const.defaultVideoAspectRatio }
        return ratio
    }

    private func isCurrent(_ video: Video) -> Bool {
        video.youtubeId == self.video?.youtubeId
    }

    private func chapterImageUrl(for video: Video) -> URL? {
        isCurrent(video) ? currentChapter?.imageUrl : nil
    }
}
