import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    // MARK: - PlayerBackend

    func setAudioLanguage(_ code: String) {
        handleAudioLanguageChange(code)
    }

    func setVideoQuality(_ height: Int) {
        handleQualityChange(height: height)
    }

    // MARK: - Quality change

    @MainActor
    func handleQualityChange(height: Int) {
        qualityPicked = true
        if isUsingComposition, let info = currentPlayerInfo {
            let savedTime = resumePosition
            loadTask?.cancel()
            loadTask = Task {
                await self.rebuildCompositionForQuality(height: height, info: info, savedTime: savedTime)
            }
        } else if currentPlayerInfo?.hlsURL != nil {
            reloadHLSItem(height: height)
        } else {
            guard let item = avPlayer.currentItem else { return }
            applyQuality(height: height, to: item)
        }
    }

    /// Replaces the item: hints on a playing HLS item don't make AVPlayer renegotiate its variant.
    @MainActor
    func reloadHLSItem(height: Int) {
        guard isOnCurrentVideo else {
            Log.player.info("[AVPlayerView] reload skipped, not playing the current video")
            return
        }
        if podcastSwitch == .toVideo {
            restartLeadIn()
            return
        }
        let item: AVPlayerItem
        if isPodcastVideo(avPlayer.currentItem), let hlsUrl = player.video?.hlsUrl {
            item = AVPlayerItem(url: hlsUrl)
        } else if let hlsURL = currentPlayerInfo?.hlsURL {
            item = AVPlayerItem(asset: HLSAsset.make(master: hlsURL, headers: currentHLSHeaders))
        } else {
            return
        }
        let savedTime = resumePosition
        appliedQualityHeight = height
        applyQuality(height: height, to: item)
        if savedTime > 1 { pendingSeekToTime = savedTime }
        startObservingItem(item, videoId: player.video?.youtubeId ?? "")
        installItem(item)
    }

    #if !os(visionOS)
    /// An AirPlay receiver can't load a rewritten master, so starting AirPlay swaps in the plain one.
    @MainActor
    func handleExternalPlaybackChange() {
        updateVideoHidden()
        guard avPlayer.isExternalPlaybackActive,
              HLSMasterLoader.isRewritten(avPlayer.currentItem?.asset),
              !isUsingComposition else { return }
        Log.player.info("[AVPlayerView] AirPlay started — reloading without the rewritten master")
        reloadHLSItem(height: targetQualityHeight)
    }
    #endif

    /// False over a cable, where this device still loads and plays the stream.
    @MainActor
    var isAirPlaying: Bool {
        #if os(iOS)
        avPlayer.isExternalPlaybackActive && AirPlayRoute.isActive
        #elseif os(visionOS)
        false
        #else
        avPlayer.isExternalPlaybackActive
        #endif
    }

    @MainActor
    func applyQuality(height: Int, to item: AVPlayerItem) {
        StreamQualityHelper.apply(height: height, to: item)
        guard isVideoHidden else { return }
        if HLSMasterLoader.isRewritten(item.asset) {
            item.preferredPeakBitRate = Double(hlsAudioOnlyBandwidth + 5_000)
        } else if isPodcastVideo(item) {
            // below every variant, so AVPlayer takes the smallest
            item.preferredPeakBitRate = 1
        }
    }

    // MARK: - Quality preference

    @MainActor
    var targetQualityHeight: Int {
        qualityPicked
            ? player.selectedVideoQuality
            : StreamQualityHelper.preferredHeight(aspectRatio: player.videoAspectRatio)
    }

    /// Caps a new item at `targetQualityHeight` and shows where that lands in the quality menu.
    /// A composition plays one fixed stream and reports it itself.
    @MainActor
    func applyQualityPreference(to item: AVPlayerItem, qualities: [(height: Int, label: String)]) {
        let height = targetQualityHeight
        appliedQualityHeight = height
        applyQuality(height: height, to: item)
        if !qualityPicked && !isUsingComposition {
            player.reportVideoQuality(StreamQualityHelper.menuHeight(forCap: height, in: qualities))
        }
    }

    // MARK: - DASH composition quality switching

    func rebuildCompositionForQuality(height: Int, info: PlayerInfo, savedTime: Double) async {
        let videoId = await MainActor.run { player.video?.youtubeId ?? "" }
        let ua = InnerTubeClients.Android.userAgent

        // height == 0 means Auto: pick highest bitrate.
        let videoURL: URL?
        if height == 0 {
            videoURL = info.formats.filter {
                $0.mimeType.hasPrefix("video/mp4") && !$0.mimeType.contains(", ") &&
                    !$0.mimeType.contains("vp09") && $0.url != nil
            }.sorted { ($0.bitrate ?? 0) > ($1.bitrate ?? 0) }.first?.url
        } else {
            videoURL = info.formats.filter {
                $0.height == height && $0.mimeType.hasPrefix("video/") &&
                    !$0.mimeType.contains("vp09") && $0.url != nil
            }.sorted { ($0.bitrate ?? 0) > ($1.bitrate ?? 0) }.first?.url
        }

        guard let videoURL, let audioURL = info.bestAdaptiveAudioURL else {
            Log.player.error("[AVPlayerView] rebuildCompositionForQuality: no URL for height=\(height)")
            return
        }

        await MainActor.run { player.isLoading = Date() }

        let videoAsset = AVURLAsset(url: videoURL, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua]])
        let audioAsset = AVURLAsset(url: audioURL, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua]])

        do {
            async let videoTracks = videoAsset.loadTracks(withMediaType: .video)
            async let audioTracks = audioAsset.loadTracks(withMediaType: .audio)
            let (vTracks, aTracks) = try await (videoTracks, audioTracks)

            guard let sourceVideo = vTracks.first, let sourceAudio = aTracks.first else {
                Log.player.error("[AVPlayerView] rebuildCompositionForQuality: missing tracks: \(videoId)")
                await MainActor.run { player.isLoading = nil }
                return
            }

            let duration = try await videoAsset.load(.duration)
            let timeRange = CMTimeRange(start: .zero, duration: duration)

            let composition = AVMutableComposition()
            guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                await MainActor.run { player.isLoading = nil }
                return
            }

            try compVideo.insertTimeRange(timeRange, of: sourceVideo, at: .zero)
            try compAudio.insertTimeRange(timeRange, of: sourceAudio, at: .zero)

            if Task.isCancelled { return }

            Log.player.info("[AVPlayerView] rebuildCompositionForQuality built: \(videoId) height=\(height)")
            let item = AVPlayerItem(asset: composition)
            await MainActor.run {
                pendingSeekToTime = savedTime
                startObservingItem(item, videoId: videoId)
                installItem(item)
            }
        } catch {
            if Task.isCancelled { return }
            Log.player.error("[AVPlayerView] rebuildCompositionForQuality failed: \(videoId) height=\(height) — \(error.localizedDescription)")
            await MainActor.run { player.isLoading = nil }
        }
    }
}
