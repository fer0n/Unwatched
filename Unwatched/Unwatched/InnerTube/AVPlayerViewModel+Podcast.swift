import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    // MARK: - Direct media (podcast episodes)

    /// The picked stream, falling back to the audio.
    @MainActor
    func playPodcast(_ video: Video, audioUrl: URL, videoId: String, warmed asset: AVURLAsset? = nil) async {
        if let hlsUrl = video.hlsUrl {
            if PodcastVideoStream.shared.wantsVideo(video, audioMode: player.audioMode) {
                if await playPodcastVideo(hlsUrl, videoId: videoId, warmed: asset?.url == hlsUrl ? asset : nil) {
                    return
                }
                guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
                PodcastVideoStream.shared.setVideoFailed(true, youtubeId: videoId)
            }
            guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
            player.setPlaysPodcastVideo(false, youtubeId: videoId)
        }
        await playDirectMedia(url: audioUrl, videoId: videoId, warmed: asset?.url == audioUrl ? asset : nil)
    }

    @MainActor
    func playPodcastVideo(_ url: URL, videoId: String, warmed asset: AVURLAsset? = nil) async -> Bool {
        Log.player.info("[AVPlayerView] podcast video: \(videoId)")
        guard await attemptItem(
            AVPlayerItem(asset: asset ?? AVURLAsset(url: url)),
            videoId: videoId,
            timeout: Self.attemptTimeout
        ) else {
            Log.player.warning("[AVPlayerView] podcast video failed, playing the audio: \(videoId)")
            return false
        }
        player.setPlaysPodcastVideo(true, youtubeId: videoId)
        return true
    }

    @MainActor
    func isPodcastVideo(_ item: AVPlayerItem?) -> Bool {
        guard let hlsUrl = player.video?.hlsUrl else { return false }
        return (item?.asset as? AVURLAsset)?.url == hlsUrl
    }

    @MainActor
    func tryFallingBackToPodcastAudio(videoId: String) -> Bool {
        guard isPodcastVideo(avPlayer.currentItem), let video = player.video,
              let audioUrl = PodcastDownloadStore.audioUrl(for: video) else { return false }
        Log.player.warning("[AVPlayerView] podcast video failed mid-episode, playing the audio: \(videoId)")
        PodcastVideoStream.shared.setVideoFailed(true, youtubeId: videoId)
        player.setPlaysPodcastVideo(false, youtubeId: videoId)
        pendingSeekToTime = resumePosition
        player.isLoading = Date()
        loadError = nil
        loadTask?.cancel()
        loadTask = Task { await self.playDirectMedia(url: audioUrl, videoId: videoId) }
        return true
    }

    /// Hands over at the live position once the other stream is buffered.
    @MainActor
    func switchPodcastStream() {
        guard let video = player.video, video.youtubeId == loadedVideoId,
              let audioUrl = PodcastDownloadStore.audioUrl(for: video) else { return }
        let videoId = video.youtubeId
        let toVideo = PodcastVideoStream.shared.wantsVideo(video, audioMode: player.audioMode)
        loadError = nil
        loadTask?.cancel()
        let settled = player.isLoading == nil && pendingSeekToTime == nil
            && (avPlayer.currentItem != nil || isUsingPodcastEngine)
        if settled, toVideo == isPodcastVideo(avPlayer.currentItem) { return }

        let warmUrl = toVideo ? video.hlsUrl : (audioUrl.isFileURL ? nil : audioUrl)
        let asset = warmUrl.map { AVURLAsset(url: $0) }
        Log.player.info("[AVPlayerView] podcast stream switch to \(toVideo ? "video" : "audio"): \(videoId)")
        loadTask = Task {
            if let asset, !(await self.warmPodcastStream(asset, at: self.resumePosition)) {
                guard !Task.isCancelled, toVideo else { return }
                PodcastVideoStream.shared.setVideoFailed(true, youtubeId: videoId)
                return
            }
            guard !Task.isCancelled, self.player.video?.youtubeId == videoId else { return }
            self.pendingSeekToTime = self.resumePosition
            if self.isUsingPodcastEngine {
                self.podcastEngine.unload()
                self.setUsingPodcastEngine(false)
            }
            await self.playPodcast(video, audioUrl: audioUrl, videoId: videoId, warmed: asset)
        }
    }

    /// Buffers `asset` on a throwaway player; only the asset carries over.
    @MainActor
    private func warmPodcastStream(_ asset: AVURLAsset, at time: Double) async -> Bool {
        let (warmer, item) = Self.startWarming(asset, at: time)
        let warm = await Poll.until(timeout: 10) {
            if item.status == .failed { return .abort }
            return item.status == .readyToPlay && !item.loadedTimeRanges.isEmpty ? .done : .retry
        }
        Log.player.info("[AVPlayerView] podcast stream warmed: \(warm)")
        warmer.replaceCurrentItem(with: nil)
        return warm
    }

    /// Sync, so `seek` resolves to the handler-free overload, which is safe before the item is ready.
    @MainActor
    private static func startWarming(_ asset: AVURLAsset, at time: Double) -> (AVPlayer, AVPlayerItem) {
        let warmer = AVPlayer()
        warmer.isMuted = true
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 10
        warmer.replaceCurrentItem(with: item)
        if time > 1 {
            warmer.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        }
        return (warmer, item)
    }

    /// Podcast episodes ship with a stream URL, so there's nothing to resolve and nothing to fall back to: the
    /// enclosure either plays or the episode is unavailable.
    @MainActor
    func playDirectMedia(url: URL, videoId: String, warmed asset: AVURLAsset? = nil) async {
        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        Log.player.info("[AVPlayerView] direct media: \(videoId)")
        if canTrimSilence(url: url),
           startTrimmedPlayback(url: url, videoId: videoId, startAt: pendingSeekToTime ?? player.getStartPosition()) {
            return
        }

        let item = AVPlayerItem(asset: asset ?? AVURLAsset(url: url))
        if await playPodcastItem(item, videoId: videoId) {
            return
        }

        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        player.isLoading = nil
        loadError = item.error ?? VideoError.noVideoUrl
        clearPendingReposition()
    }

    // MARK: - Trim silence

    /// A stream can't be trimmed: the pauses are found by decoding ahead of the playhead.
    @MainActor
    func canTrimSilence(url: URL) -> Bool {
        UserDefaults.standard.bool(forKey: Const.trimSilence) && url.isFileURL
    }

    /// False means the file wouldn't decode, which sends it back to `avPlayer` untrimmed.
    @MainActor
    @discardableResult
    func startTrimmedPlayback(url: URL, videoId: String, startAt: Double) -> Bool {
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        do {
            try podcastEngine.load(url: url, startAt: startAt)
        } catch {
            Log.player.warning("[AVPlayerView] trim silence: \(videoId) wouldn't decode — \(error.localizedDescription)")
            podcastEngine.unload()
            setUsingPodcastEngine(false)
            return false
        }
        podcastEngine.onEnded = { [weak self] in
            Task { @MainActor in
                guard let self, self.isUsingPodcastEngine,
                      self.player.video?.youtubeId == videoId else { return }
                self.onVideoEnded()
            }
        }
        setUsingPodcastEngine(true)
        clearPendingReposition()
        lastObservedTime = startAt
        handOverToPlayback(elapsed: startAt, duration: podcastEngine.duration)
        return true
    }

    /// Applies a setting change without sending the episode back to the start.
    @MainActor
    func applyTrimSilence() {
        // banked against the setting as it stands, before `setTrimSilence` zeroes the totals
        stopCountingSecondsSaved()
        Task { await handleTrimSilenceChange() }
    }

    func handleTrimSilenceChange() async {
        guard let video = player.video, let url = PodcastDownloadStore.audioUrl(for: video),
              !isPodcastVideo(avPlayer.currentItem),
              avPlayer.currentItem != nil || isUsingPodcastEngine else {
            return
        }
        let videoId = video.youtubeId
        let position = resumePosition

        if canTrimSilence(url: url), startTrimmedPlayback(url: url, videoId: videoId, startAt: position) {
            return
        }
        guard isUsingPodcastEngine else { return }

        podcastEngine.unload()
        setUsingPodcastEngine(false)
        pendingSeekToTime = position
        _ = await playPodcastItem(AVPlayerItem(url: url), videoId: videoId)
    }

    @MainActor
    private func playPodcastItem(_ item: AVPlayerItem, videoId: String) async -> Bool {
        guard await attemptItem(item, videoId: videoId, timeout: 30) else { return false }
        // only once playing: asking for the same buffer up front would hold the start back
        item.preferredForwardBufferDuration = Self.podcastForwardBuffer
        return true
    }
}
