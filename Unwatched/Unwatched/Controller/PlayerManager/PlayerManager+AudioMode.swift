//
//  PlayerManager+AudioMode.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

extension PlayerManager {
    /// No picture: the art stands in for the video, so anything that sizes itself to the video is sizing to a
    /// placeholder. An episode unless its HLS video plays, a YouTube video with the audio player type.
    @MainActor
    var isAudioOnly: Bool {
        video.map(isAudioOnly) ?? false
    }

    @MainActor
    func isAudioOnly(_ video: Video) -> Bool {
        guard video.isPodcast else { return audioMode }
        return PodcastVideoStream.shared.isAudioOnly(video)
    }

    /// Audio-only with a podcast's square cover: the player is laid out around the art rather than a video surface.
    @MainActor
    var usesArtworkLayout: Bool {
        video.map(usesArtworkLayout) ?? false
    }

    @MainActor
    func usesArtworkLayout(_ video: Video) -> Bool {
        video.isPodcast && isAudioOnly(video)
    }

    @MainActor
    var audioMode: Bool {
        PlayerSwitchManager.shared.selectedType == .audio
    }

    @MainActor
    func setPlaysPodcastVideo(_ playsVideo: Bool, youtubeId: String) {
        withAnimation {
            PodcastVideoStream.shared.setPlaysVideo(playsVideo, youtubeId: youtubeId)
        }
        orientationLockCheck()
    }

    @MainActor
    var offersPodcastVideo: Bool {
        guard let video, video.isPodcast else { return false }
        return video.isAudioOnly == true && video.hlsUrl != nil
    }

    @MainActor
    var playsPodcastVideo: Bool {
        video.map { PodcastVideoStream.shared.wantsVideo($0) } ?? false
    }

    @MainActor
    func togglePodcastVideo() {
        setPrefersPodcastVideo(!playsPodcastVideo)
    }

    @MainActor
    func setPrefersPodcastVideo(_ prefersVideo: Bool) {
        PodcastVideoStream.shared.prefersVideo = prefersVideo
        guard offersPodcastVideo else { return }
        AVPlayerViewModel.shared.switchPodcastStream()
    }

    @MainActor
    func handleAudioModeChanged() {
        AVPlayerViewModel.shared.updateVideoHidden()
        orientationLockCheck()
    }
}
