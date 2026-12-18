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

    /// What the loaded episode settled on.
    private var settled: (youtubeId: String, playsVideo: Bool)?
    /// Play their audio until the video is picked again.
    private var videoFailed = Set<String>()

    private init() {}

    /// The cover art stands in for the picture.
    public func isAudioOnly(_ video: Video, audioMode: Bool) -> Bool {
        guard video.isAudioOnly == true else { return false }
        if let settled, settled.youtubeId == video.youtubeId { return !settled.playsVideo }
        return !wantsVideo(video, audioMode: audioMode)
    }

    public func wantsVideo(_ video: Video, audioMode: Bool) -> Bool {
        video.hlsUrl != nil && !audioMode && !videoFailed.contains(video.youtubeId)
    }

    public func setVideoFailed(_ failed: Bool, youtubeId: String) {
        if failed {
            videoFailed.insert(youtubeId)
        } else {
            videoFailed.remove(youtubeId)
        }
    }

    public func setPlaysVideo(_ playsVideo: Bool, youtubeId: String) {
        guard settled?.youtubeId != youtubeId || settled?.playsVideo != playsVideo else { return }
        settled = (youtubeId, playsVideo)
    }
}
