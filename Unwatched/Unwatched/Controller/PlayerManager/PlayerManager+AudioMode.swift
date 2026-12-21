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
        return PodcastVideoStream.shared.isAudioOnly(video, audioMode: audioMode)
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
        video.map { PodcastVideoStream.shared.wantsVideo($0, audioMode: audioMode) } ?? false
    }

    @MainActor
    func togglePodcastVideo() {
        guard let video else { return }
        if playsPodcastVideo {
            PlayerTypeSetting.select(.audio)
            return
        }
        PodcastVideoStream.shared.setVideoFailed(false, youtubeId: video.youtubeId)
        if PlayerTypeSetting.stored == .audio {
            PlayerTypeSetting.select(.storedBeforeAudio)
        } else {
            AVPlayerViewModel.shared.switchPodcastStream()
        }
    }

    @MainActor
    func handleAudioModeChanged() {
        AVPlayerViewModel.shared.updateVideoHidden()
        guard let video, video.isPodcast else {
            orientationLockCheck()
            return
        }
        PodcastVideoStream.shared.setVideoFailed(false, youtubeId: video.youtubeId)
        AVPlayerViewModel.shared.switchPodcastStream()
    }
}
