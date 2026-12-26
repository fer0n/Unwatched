import AVKit
import OSLog
import UnwatchedShared

enum PodcastSwitch: Equatable {
    /// The video loads behind the engine.
    case toVideo
    /// The engine loads behind the video.
    case toAudio
    /// The video buffers on a throwaway player.
    case warmingVideo(AVURLAsset)
}

/// A downloaded episode starts on its audio, in `podcastEngine`, while `avPlayer` loads the video behind it.
extension AVPlayerViewModel {

    private static let longestLengthDifference: Double = 3
    static let audibleDrift: Double = 0.08
    private static let crossFade: Double = 0.2
    /// AVPlayer starts too far along when scheduled further ahead at any speed but 1.
    private static let longestSchedule: Double = 0.2

    /// False when the file can't lead in, which leaves the video to load on its own.
    @MainActor
    func startPodcastLeadIn(
        audioUrl: URL, hlsUrl: URL, videoId: String, warmed: AVURLAsset? = nil
    ) async -> Bool {
        guard audioUrl.isFileURL, player.video?.isAudioOnly == true, player.isLoading != nil, !Task.isCancelled, isOnCurrentVideo,
              !leadInMismatches.contains(videoId) else { return false }
        podcastSwitch = .toVideo
        let startAt = pendingSeekToTime ?? player.getStartPosition()
        guard await startEnginePlayback(url: audioUrl, videoId: videoId, startAt: startAt, trimsSilence: false) else {
            if !Task.isCancelled { podcastSwitch = nil }
            return false
        }
        await bringInPodcastVideo(hlsUrl, audioUrl: audioUrl, videoId: videoId, warmed: warmed)
        return true
    }

    /// Hands over from the running engine without a gap. The engine stays in charge until the video plays in step.
    @MainActor
    func bringInPodcastVideo(_ hlsUrl: URL, audioUrl: URL, videoId: String, warmed: AVURLAsset? = nil) async {
        guard !Task.isCancelled else { return }
        podcastSwitch = .toVideo
        var item = installLeadInItem(warmed?.url == hlsUrl ? warmed : nil, hlsUrl: hlsUrl)
        var isReady = await isLeadInReady(item, timeout: warmed == nil ? 30 : 10)
        if !isReady, warmed != nil, !Task.isCancelled, isLeadingIn(item) {
            item = installLeadInItem(nil, hlsUrl: hlsUrl)
            isReady = await isLeadInReady(item, timeout: 30)
        }
        if isReady { await selectOriginalAudioTrack(for: item) }
        let inStep = isReady ? await playInStep(item) : false
        guard !Task.isCancelled, isLeadingIn(item) else { return }
        guard inStep, !isVideoHidden else {
            Log.player.warning("[AVPlayerView] lead-in: staying on the audio, hidden: \(self.isVideoHidden) — \(videoId)")
            if !isVideoHidden { PodcastVideoStream.shared.setVideoFailed(youtubeId: videoId) }
            keepPodcastAudio(audioUrl: audioUrl, videoId: videoId)
            return
        }
        await finishLeadIn(item, videoId: videoId)
    }

    /// Loads the video anew; the audio plays on.
    @MainActor
    func restartLeadIn() {
        guard isUsingPodcastEngine, let video = player.video, let hlsUrl = video.hlsUrl,
              let audioUrl = PodcastDownloadStore.audioUrl(for: video) else { return }
        let videoId = video.youtubeId
        loadTask?.cancel()
        loadTask = Task { await self.bringInPodcastVideo(hlsUrl, audioUrl: audioUrl, videoId: videoId) }
    }

    @MainActor
    private func installLeadInItem(_ asset: AVURLAsset?, hlsUrl: URL) -> AVPlayerItem {
        let item = AVPlayerItem(asset: asset ?? AVURLAsset(url: hlsUrl))
        applyQualityPreference(to: item, qualities: player.availableVideoQualities)
        avPlayer.isMuted = true
        avPlayer.replaceCurrentItem(with: item)
        return item
    }

    @MainActor
    private func isLeadInReady(_ item: AVPlayerItem, timeout: Double) async -> Bool {
        await Poll.until(timeout: timeout, step: 0.1) {
            guard isLeadingIn(item) else { return .abort }
            return switch item.status {
            case .readyToPlay: .done
            case .failed: .abort
            default: .retry
            }
        }
    }

    @MainActor
    private func isLeadingIn(_ item: AVPlayerItem) -> Bool {
        podcastSwitch == .toVideo && isUsingPodcastEngine && isOnCurrentVideo && avPlayer.currentItem === item
    }

    /// Starts over when the audio was paused, moved or sped up meanwhile.
    @MainActor
    private func playInStep(_ item: AVPlayerItem) async -> Bool {
        var lead: Double = 1.5
        var misses = 0
        while misses < 5 {
            guard !Task.isCancelled, isLeadingIn(item), item.status == .readyToPlay else { return false }
            let start = podcastEngine.reading
            let isPlaying = start.rate > 0
            let target = podcastEngine.currentTime + (isPlaying ? lead * start.rate : 0)
            avPlayer.pause()
            await avPlayer.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                                toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, isLeadingIn(item) else { return false }
            if !isPlaying {
                guard isUnchanged(since: start) else { continue }
                return true
            }
            let isBuffered = await Poll.until(timeout: 15, step: 0.05) {
                guard isLeadingIn(item), item.status == .readyToPlay else { return .abort }
                return item.isPlaybackLikelyToKeepUp ? .done : .retry
            }
            guard isBuffered, !Task.isCancelled else { return false }
            guard isUnchanged(since: start) else { continue }
            var wait = (target - podcastEngine.currentTime) / start.rate
            guard wait > 0.1 else {
                misses += 1
                lead *= 2
                continue
            }
            if wait > Self.longestSchedule {
                try? await Task.sleep(for: .seconds(wait - Self.longestSchedule))
                guard !Task.isCancelled, isLeadingIn(item) else { return false }
                guard isUnchanged(since: start) else { continue }
                wait = max(0, (target - podcastEngine.currentTime) / start.rate)
            }
            updateSpeedCap()
            startVideo(at: target, in: wait)
            try? await Task.sleep(for: .seconds(wait + 0.3))
            guard !Task.isCancelled, isLeadingIn(item) else { return false }
            guard isUnchanged(since: start) else { continue }

            let drift = avPlayer.currentTime().seconds - podcastEngine.currentTime
            let isSameSpeed = Float(effectivePlaybackSpeed) == Float(start.rate)
            Log.player.info("[AVPlayerView] lead-in: video is \(Int(drift * 1000)) ms off")
            if avPlayer.timeControlStatus == .playing, !isSameSpeed || abs(drift) < Self.audibleDrift { return true }
            misses += 1
        }
        // a trimmed engine skips ahead: never quite in step, still closer than a gap
        return avPlayer.timeControlStatus == .playing
    }

    @MainActor
    private func isUnchanged(since start: TrimSilenceStats.Reading) -> Bool {
        let now = podcastEngine.reading
        return now.epoch == start.epoch && now.rate == start.rate
    }

    @MainActor
    private func startVideo(at time: Double, in seconds: Double) {
        let rate = Float(effectivePlaybackSpeed)
        avPlayer.defaultRate = rate
        // `setRate(_:time:atHostTime:)` raises an exception otherwise
        avPlayer.automaticallyWaitsToMinimizeStalling = false
        let now = CMClockGetTime(CMClockGetHostTimeClock())
        avPlayer.setRate(
            rate,
            time: CMTime(seconds: time, preferredTimescale: 600),
            atHostTime: now + CMTime(seconds: seconds, preferredTimescale: 1_000_000)
        )
        avPlayer.automaticallyWaitsToMinimizeStalling = true
    }

    @MainActor
    private func finishLeadIn(_ item: AVPlayerItem, videoId: String) async {
        setUsingPodcastEngine(false)
        let mismatch = abs(item.duration.seconds - podcastEngine.duration)
        if mismatch > Self.longestLengthDifference {
            Log.player.warning("[AVPlayerView] lead-in: audio and video differ by \(Int(mismatch))s — \(videoId)")
            leadInMismatches.insert(videoId)
        }
        setupSecondaryObservers(item: item, videoId: videoId)
        startFailureObserver(item: item, videoId: videoId)
        podcastSwitch = nil
        updateSpeedCap()
        player.setPlaysPodcastVideo(true, youtubeId: videoId)
        updateNowPlayingInfo()
        handleNetworkCostChange()
        resumeSkippedPrefetch()
        Log.player.info("[AVPlayerView] lead-in: handed over to the video — \(videoId)")

        avPlayer.volume = 0
        avPlayer.isMuted = false
        let isFaded = await crossFade(toVideo: true, item: item)
        guard !Task.isCancelled, !isUsingPodcastEngine else { return }
        podcastEngine.unload()
        if isFaded, avPlayer.rate != 0, avPlayer.rate != Float(effectivePlaybackSpeed) {
            startAtCurrentSpeed()
        }
    }

    /// False when something else took over the players meanwhile.
    @MainActor
    func crossFade(toVideo: Bool, item: AVPlayerItem) async -> Bool {
        let steps = 10
        for step in 1...steps {
            let share = Float(step) / Float(steps)
            avPlayer.volume = toVideo ? share : 1 - share
            podcastEngine.volume = toVideo ? 1 - share : share
            try? await Task.sleep(for: .seconds(Self.crossFade / Double(steps)))
            guard !Task.isCancelled else { return false }
            guard avPlayer.currentItem === item, isUsingPodcastEngine != toVideo else {
                avPlayer.volume = 1
                podcastEngine.volume = 1
                return false
            }
        }
        return true
    }

    @MainActor
    func keepPodcastAudio(audioUrl: URL, videoId: String) {
        player.setPlaysPodcastVideo(false, youtubeId: videoId)
        abandonPodcastSwitch()
        updateSpeedCap()
        updateNowPlayingInfo()
        resumeSkippedPrefetch()
        let trims = canTrimSilence(url: audioUrl)
        guard trims != engineTrimsSilence else { return }
        let position = podcastEngine.currentTime
        loadTask = Task {
            await self.startEnginePlayback(url: audioUrl, videoId: videoId, startAt: position, trimsSilence: trims)
        }
    }

    /// Leaves only the player that has the transport.
    @MainActor
    func abandonPodcastSwitch() {
        if isUsingPodcastEngine {
            if isPodcastVideo(avPlayer.currentItem) {
                avPlayer.pause()
                avPlayer.replaceCurrentItem(with: nil)
            }
        } else if podcastSwitch == .toAudio || podcastEngine.isPlaying {
            podcastEngine.unload()
        }
        podcastSwitch = nil
        avPlayer.isMuted = false
        avPlayer.volume = 1
        podcastEngine.volume = 1
    }
}
