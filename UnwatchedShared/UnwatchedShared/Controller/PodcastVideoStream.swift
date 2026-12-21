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

    /// Read live: a restored backup writes the defaults directly.
    public var prefersVideo: Bool {
        get {
            access(keyPath: \.prefersVideo)
            return UserDefaults.standard.bool(forKey: Const.podcastPlaysVideo)
        }
        set {
            videoFailed.removeAll()
            withMutation(keyPath: \.prefersVideo) {
                UserDefaults.standard.set(newValue, forKey: Const.podcastPlaysVideo)
            }
        }
    }

    /// The cover art stands in for the picture.
    public func isAudioOnly(_ video: Video) -> Bool {
        guard video.isAudioOnly == true else { return false }
        if let settled, settled.youtubeId == video.youtubeId { return !settled.playsVideo }
        return !wantsVideo(video)
    }

    public func wantsVideo(_ video: Video) -> Bool {
        video.hlsUrl != nil && prefersVideo && !videoFailed.contains(video.youtubeId)
    }

    public func setVideoFailed(youtubeId: String) {
        videoFailed.insert(youtubeId)
    }

    public func setPlaysVideo(_ playsVideo: Bool, youtubeId: String) {
        guard settled?.youtubeId != youtubeId || settled?.playsVideo != playsVideo else { return }
        settled = (youtubeId, playsVideo)
    }
}
