import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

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
}
