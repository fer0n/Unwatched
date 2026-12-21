import AVKit
import OSLog
import UnwatchedShared

/// The way back from the video: the downloaded audio starts in step behind it, then takes over.
extension AVPlayerViewModel {

    @MainActor
    func bringInPodcastAudio(_ video: Video, audioUrl: URL) async {
        guard isBringingInAudio else { return }
        let videoId = video.youtubeId
        let trims = canTrimSilence(url: audioUrl)
        let engine = podcastEngine
        let position = resumePosition
        let isLoaded = (try? await engine.load(url: audioUrl, startAt: position, trimsSilence: trims)) != nil
        guard isBringingInAudio else { return }
        let inStep = isLoaded ? await playAudioInStep(trims: trims) : false
        guard isBringingInAudio else { return }
        podcastSwitch = nil
        guard inStep, let item = avPlayer.currentItem else {
            Log.player.info("[AVPlayerView] audio switch: not in step, reloading — \(videoId)")
            engine.unload()
            pendingSeekToTime = resumePosition
            await playPodcast(video, audioUrl: audioUrl, videoId: videoId)
            return
        }
        await finishAudioSwitch(item, videoId: videoId, trims: trims)
        if !Task.isCancelled, canTrimSilence(url: audioUrl) != trims { await handleTrimSilenceChange() }
    }

    @MainActor
    private var isBringingInAudio: Bool {
        !Task.isCancelled && podcastSwitch == .toAudio && !isUsingPodcastEngine && isPodcastVideo(avPlayer.currentItem)
    }

    /// Starts over when the video was paused, moved or sped up meanwhile.
    @MainActor
    private func playAudioInStep(trims: Bool) async -> Bool {
        let lead: Double = 0.4
        podcastEngine.volume = 0
        for _ in 0..<5 {
            podcastEngine.pause()
            guard avPlayer.timeControlStatus == .playing else {
                podcastEngine.seek(to: resumePosition)
                return true
            }
            let rate = Double(avPlayer.rate)
            let start = (position: resumePosition, time: ContinuousClock.now)
            podcastEngine.seek(to: start.position + lead * rate)
            podcastEngine.play(rate: rate, in: lead)
            try? await Task.sleep(for: .seconds(lead + 0.15))
            guard isBringingInAudio else { return false }
            guard avPlayer.timeControlStatus == .playing, Double(avPlayer.rate) == rate, seekAnchor.time == nil else {
                continue
            }
            let position = avPlayer.currentTime().seconds
            let drift = podcastEngine.currentTime - position
            Log.player.info("[AVPlayerView] audio switch: audio is \(Int(drift * 1000)) ms off")
            if abs(drift) < Self.audibleDrift { return true }
            // trimmed audio may have skipped a pause by now
            let expected = start.position + (ContinuousClock.now - start.time) / .seconds(1) * rate
            if trims, drift > 0, abs(position - expected) < 0.2 { return true }
        }
        return false
    }

    @MainActor
    private func finishAudioSwitch(_ item: AVPlayerItem, videoId: String, trims: Bool) async {
        adoptPodcastEngine(videoId: videoId, trimsSilence: trims)
        endObserverTask?.cancel()
        statusObserverTask?.cancel()
        presentationSizeObserver?.invalidate()
        lastObservedTime = podcastEngine.currentTime
        clearPendingReposition()
        player.setPlaysPodcastVideo(false, youtubeId: videoId)
        if player.isPlaying, !podcastEngine.isPlaying {
            // the file ended before it had the transport
            if podcastEngine.currentTime >= podcastEngine.duration - 0.1 { return onVideoEnded() }
            syncPlayPause(persistTime: false)
        }
        updateNowPlayingInfo()
        if let video = player.video {
            VideoService.updateDurationAndChapters(video, duration: podcastEngine.duration)
        }
        player.handleChapterRefresh()
        Log.player.info("[AVPlayerView] audio switch: handed over to the audio — \(videoId)")

        guard await crossFade(toVideo: false, item: item) else { return }
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        avPlayer.volume = 1
        updateSpeedCap()
        if podcastEngine.isPlaying, Float(podcastEngine.reading.rate) != Float(player.playbackSpeed) {
            podcastEngine.setRate(player.playbackSpeed)
        }
        updateNowPlayingInfo()
    }
}
