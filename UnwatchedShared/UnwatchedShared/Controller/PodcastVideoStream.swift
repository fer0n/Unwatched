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

    /// What each episode's last load settled on; until then a download means the audio.
    private var playsVideo = [String: Bool]()

    private init() {}

    /// The cover art stands in for the picture.
    public func isAudioOnly(_ video: Video) -> Bool {
        guard video.isAudioOnly == true else { return false }
        guard video.hlsUrl != nil else { return true }
        if let playsVideo = playsVideo[video.youtubeId] { return !playsVideo }
        return PodcastDownloadManager.shared.downloadedIds.contains(video.youtubeId)
    }

    public func setPlaysVideo(_ playsVideo: Bool, youtubeId: String) {
        guard self.playsVideo[youtubeId] != playsVideo else { return }
        self.playsVideo[youtubeId] = playsVideo
    }
}
