import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    /// A stream can't be trimmed: the pauses are found by decoding ahead of the playhead.
    @MainActor
    func canTrimSilence(url: URL) -> Bool {
        UserDefaults.standard.bool(forKey: Const.trimSilence) && url.isFileURL
    }

    /// False means the file wouldn't decode, which sends it back to `avPlayer`.
    @MainActor
    @discardableResult
    func startEnginePlayback(url: URL, videoId: String, startAt: Double, trimsSilence: Bool) async -> Bool {
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        // neither player knows the position while the file opens
        pendingSeekToTime = startAt
        seekAnchor.time = startAt
        setUsingPodcastEngine(false)
        do {
            try await podcastEngine.load(url: url, startAt: startAt, trimsSilence: trimsSilence)
            guard !Task.isCancelled, isOnCurrentVideo else { return false }
        } catch {
            guard !Task.isCancelled, isOnCurrentVideo else { return false }
            Log.player.warning("[AVPlayerView] podcast engine: \(videoId) wouldn't decode — \(error.localizedDescription)")
            podcastEngine.unload()
            return false
        }
        let position = pendingSeekToTime ?? startAt
        if position != startAt { podcastEngine.seek(to: position) }
        adoptPodcastEngine(videoId: videoId, trimsSilence: trimsSilence)
        clearPendingReposition()
        lastObservedTime = position
        handOverToPlayback(elapsed: position, duration: podcastEngine.duration)
        return true
    }

    @MainActor
    func adoptPodcastEngine(videoId: String, trimsSilence: Bool) {
        podcastEngine.onEnded = { [weak self] in
            Task { @MainActor in
                guard let self, self.isUsingPodcastEngine,
                      self.player.video?.youtubeId == videoId else { return }
                self.onVideoEnded()
            }
        }
        engineTrimsSilence = trimsSilence
        setUsingPodcastEngine(true)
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
        let trims = canTrimSilence(url: url)
        guard trims || isUsingPodcastEngine else { return }

        if trims, await startEnginePlayback(url: url, videoId: videoId, startAt: position, trimsSilence: true) {
            return
        }
        guard isOnCurrentVideo else { return }

        podcastEngine.unload()
        setUsingPodcastEngine(false)
        pendingSeekToTime = position
        _ = await playPodcastItem(AVPlayerItem(url: url), videoId: videoId)
    }
}
