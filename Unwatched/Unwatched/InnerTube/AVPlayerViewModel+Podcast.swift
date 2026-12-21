import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    // MARK: - Direct media (podcast episodes)

    @MainActor
    func shouldPlayPodcastVideo(_ video: Video, audioUrl: URL) -> Bool {
        PodcastVideoStream.shared.wantsVideo(video)
            && (!isVideoHidden || isRestoringAtLaunch)
            && !(audioUrl.isFileURL && NetworkCost.isOffline)
    }

    /// The view loads before its window is on screen. CarPlay restores without one.
    @MainActor
    private var isRestoringAtLaunch: Bool {
        #if os(iOS)
        player.videoSource == .restore && UIApplication.shared.connectedScenes.allSatisfy { $0 is UIWindowScene }
        #else
        false
        #endif
    }

    /// Follows what `shouldPlayPodcastVideo` depends on. A playing video stays when hidden: handing over is audible.
    @MainActor
    func updatePodcastStream(becameVisible: Bool = false) {
        guard let video = player.video, video.isPodcast, PodcastVideoStream.shared.wantsVideo(video),
              !isPodcastVideo(avPlayer.currentItem) else {
            resumeSkippedPrefetch()
            return
        }
        guard isPodcastStreamSettled || becameVisible else { return }
        switchPodcastStream(automatic: true)
    }

    @MainActor
    private var isPodcastStreamSettled: Bool {
        player.isLoading == nil && loadError == nil && pendingSeekToTime == nil
            && (avPlayer.currentItem != nil || isUsingPodcastEngine)
    }

    /// The picked stream, falling back to the audio.
    @MainActor
    func playPodcast(_ video: Video, audioUrl: URL, videoId: String, warmed asset: AVURLAsset? = nil) async {
        let toVideo = shouldPlayPodcastVideo(video, audioUrl: audioUrl)
        let warmed = asset != nil && asset?.url == (toVideo ? video.hlsUrl : audioUrl)
        podcastStart = player.isLoading == nil ? nil : (videoId, .now, warmed)
        if let hlsUrl = video.hlsUrl {
            if toVideo {
                if await startPodcastLeadIn(audioUrl: audioUrl, hlsUrl: hlsUrl, videoId: videoId, warmed: asset) {
                    return
                }
                if let asset, asset.url == hlsUrl,
                   await playPodcastVideo(hlsUrl, videoId: videoId, warmed: asset) {
                    return
                }
                if await playPodcastVideo(hlsUrl, videoId: videoId) {
                    return
                }
                guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
                PodcastVideoStream.shared.setVideoFailed(youtubeId: videoId)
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
            timeout: asset == nil ? Self.attemptTimeout : Self.quickAttemptTimeout
        ) else {
            Log.player.warning("[AVPlayerView] podcast video failed: \(videoId)")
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
        let position = resumePosition
        abandonPodcastSwitch()
        if isUsingPodcastEngine {
            podcastEngine.unload()
            setUsingPodcastEngine(false)
        }
        PodcastVideoStream.shared.setVideoFailed(youtubeId: videoId)
        player.setPlaysPodcastVideo(false, youtubeId: videoId)
        pendingSeekToTime = position
        player.isLoading = Date()
        loadError = nil
        loadTask?.cancel()
        loadTask = Task { await self.playDirectMedia(url: audioUrl, videoId: videoId) }
        return true
    }

    /// Hands over at the live position once the other stream is buffered.
    @MainActor
    func switchPodcastStream(automatic: Bool = false) {
        guard let video = player.video, video.youtubeId == loadedVideoId,
              let audioUrl = PodcastDownloadStore.audioUrl(for: video) else { return }
        let videoId = video.youtubeId
        let toVideo = shouldPlayPodcastVideo(video, audioUrl: audioUrl)
        let settled = isPodcastStreamSettled
        if toVideo, podcastSwitch == .toVideo { return }
        loadError = nil
        loadTask?.cancel()
        if settled, !toVideo, podcastSwitch == .toVideo, isUsingPodcastEngine {
            keepPodcastAudio(audioUrl: audioUrl, videoId: videoId)
            return
        }
        let playsVideo = isPodcastVideo(avPlayer.currentItem) && !isUsingPodcastEngine
        abandonPodcastSwitch()
        if settled, toVideo == playsVideo { return }

        if settled, !toVideo, audioUrl.isFileURL {
            podcastSwitch = .toAudio
            loadTask = Task { await self.bringInPodcastAudio(video, audioUrl: audioUrl) }
            return
        }

        if settled, toVideo, isUsingPodcastEngine {
            restartLeadIn()
            return
        }
        if !settled {
            player.isLoading = Date()
        }
        let warmUrl = !settled ? nil : toVideo ? video.hlsUrl : (audioUrl.isFileURL ? nil : audioUrl)
        let asset = warmUrl.map { AVURLAsset(url: $0) }
        Log.player.info("[AVPlayerView] podcast stream switch to \(toVideo ? "video" : "audio"): \(videoId)")
        podcastSwitch = toVideo ? asset.map { .warmingVideo($0) } : nil
        loadTask = Task {
            defer {
                if case .warmingVideo(let warming) = self.podcastSwitch, warming === asset {
                    self.podcastSwitch = nil
                }
            }
            if let asset, !(await self.warmPodcastStream(asset, at: self.resumePosition)) {
                guard !Task.isCancelled, toVideo, !automatic else { return }
                PodcastVideoStream.shared.setVideoFailed(youtubeId: videoId)
                return
            }
            guard !Task.isCancelled, self.player.video?.youtubeId == videoId else { return }
            if settled {
                self.pendingSeekToTime = self.resumePosition
            }
            if self.isUsingPodcastEngine {
                self.podcastEngine.unload()
                self.setUsingPodcastEngine(false)
            }
            await self.playPodcast(video, audioUrl: audioUrl, videoId: videoId, warmed: asset)
        }
    }

    @MainActor
    func logPodcastStart() {
        guard let start = podcastStart else { return }
        podcastStart = nil
        guard player.isPlaying, start.videoId == loadedVideoId else { return }
        let item = avPlayer.currentItem
        let isFile = isUsingPodcastEngine || (item?.asset as? AVURLAsset)?.url.isFileURL == true
        let source = isPodcastVideo(item) ? "video" : isFile ? "downloaded audio" : "audio"
        let elapsed = Int((ContinuousClock.now - start.time) / .milliseconds(1))
        Log.player.info("[AVPlayerView] podcast start: \(source) after \(elapsed) ms, warmed: \(start.warmed) — \(start.videoId)")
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
           await startEnginePlayback(url: url, videoId: videoId, startAt: pendingSeekToTime ?? player.getStartPosition(),
                               trimsSilence: true) {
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

    @MainActor
    func playPodcastItem(_ item: AVPlayerItem, videoId: String) async -> Bool {
        guard await attemptItem(item, videoId: videoId, timeout: 30) else { return false }
        // only once playing: asking for the same buffer up front would hold the start back
        item.preferredForwardBufferDuration = Self.podcastForwardBuffer
        return true
    }
}
