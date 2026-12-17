//
//  PodcastVideoStream.swift
//  UnwatchedShared
//

import Foundation

/// Which podcast episodes play their HLS video (`Video.hlsUrl`) rather than their audio.
@MainActor
@Observable
public final class PodcastVideoStream {
    public static let shared = PodcastVideoStream()

    /// What each episode's last load settled on.
    private var playsVideo = [String: Bool]()
    private var chosen = [String: Bool]()

    private init() {}

    /// The cover art stands in for the picture.
    public func isAudioOnly(_ video: Video) -> Bool {
        guard video.isAudioOnly == true else { return false }
        guard video.hlsUrl != nil else { return true }
        if let playsVideo = playsVideo[video.youtubeId] { return !playsVideo }
        return !wantsVideo(video, isDownloaded: PodcastDownloadManager.shared.downloadedIds.contains(video.youtubeId))
    }

    public func wantsVideo(_ video: Video, isDownloaded: Bool) -> Bool {
        chosen[video.youtubeId] ?? !isDownloaded
    }

    public func setChosen(_ video: Bool, youtubeId: String) {
        chosen[youtubeId] = video
    }

    public func chosenOrPlayingVideo(_ video: Video) -> Bool {
        chosen[video.youtubeId] ?? !isAudioOnly(video)
    }

    public func setPlaysVideo(_ playsVideo: Bool, youtubeId: String) {
        if chosen[youtubeId] != nil {
            chosen[youtubeId] = playsVideo
        }
        guard self.playsVideo[youtubeId] != playsVideo else { return }
        self.playsVideo[youtubeId] = playsVideo
    }
}
