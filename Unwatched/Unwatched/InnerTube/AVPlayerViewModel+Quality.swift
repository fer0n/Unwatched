import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    // MARK: - Audio language change

    @MainActor
    // MARK: - PlayerBackend

    func setAudioLanguage(_ code: String) {
        handleAudioLanguageChange(code)
    }

    func setVideoQuality(_ height: Int) {
        handleQualityChange(height: height)
    }

    func handleAudioLanguageChange(_ lang: String) {
        guard !lang.isEmpty else { return }
        guard let item = avPlayer.currentItem else { return }
        Task { await self.selectAudioTrack(lang, for: item) }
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
        guard let hlsURL = currentPlayerInfo?.hlsURL else { return }
        let savedTime = resumePosition
        let item = AVPlayerItem(asset: HLSAsset.make(master: hlsURL, headers: currentHLSHeaders))
        applyQuality(height: height, to: item)
        if savedTime > 1 { pendingSeekToTime = savedTime }
        startObservingItem(item, videoId: player.video?.youtubeId ?? "")
        installItem(item)
    }

    /// An AirPlay receiver can't load a rewritten master, so starting AirPlay swaps in the plain one.
    @MainActor
    func handleExternalPlaybackChange() {
        guard avPlayer.isExternalPlaybackActive,
              HLSMasterLoader.isRewritten(avPlayer.currentItem?.asset),
              !isUsingComposition else { return }
        Log.player.info("[AVPlayerView] AirPlay started — reloading without the rewritten master")
        reloadHLSItem(height: targetQualityHeight)
    }

    // MARK: - Audio only while hidden

    @MainActor
    func observeVideoVisibility() {
        #if os(iOS)
        if appLifecycleTasks.isEmpty {
            appLifecycleTasks = [
                (UIApplication.didEnterBackgroundNotification, true),
                (UIApplication.willEnterForegroundNotification, false),
                (UIApplication.didBecomeActiveNotification, false)
            ].map { name, inBackground in
                Task { @MainActor [weak self] in
                    for await _ in NotificationCenter.default.notifications(named: name) {
                        self?.updateVideoHidden(inBackground: inBackground)
                    }
                }
            }
        }
        #endif
        updateVideoHidden()
    }

    /// `inBackground` from the lifecycle notifications, which arrive before scenes change state;
    /// `applicationState` reads background throughout launch.
    @MainActor
    func updateVideoHidden(inBackground: Bool? = nil) {
        #if os(iOS)
        let onScreen = UIApplication.shared.connectedScenes.contains {
            $0 is UIWindowScene && [.foregroundActive, .foregroundInactive].contains($0.activationState)
        }
        let hidden = (inBackground ?? !onScreen) && !player.pipEnabled
        #else
        let hidden = false
        #endif
        guard hidden != isVideoHidden else { return }
        isVideoHidden = hidden
        Log.player.info("[AVPlayerView] video hidden: \(hidden)")
        guard let item = avPlayer.currentItem, HLSMasterLoader.isRewritten(item.asset) else { return }
        applyQuality(height: targetQualityHeight, to: item)
    }

    @MainActor
    private func applyQuality(height: Int, to item: AVPlayerItem) {
        StreamQualityHelper.apply(height: height, to: item)
        if isVideoHidden, HLSMasterLoader.isRewritten(item.asset) {
            item.preferredPeakBitRate = Double(hlsAudioOnlyBandwidth + 5_000)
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

    // MARK: - Audio track selection

    func selectOriginalAudioTrack(for item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
        guard group.options.count > 1 else { return }

        let languages = group.options.compactMap { opt -> (code: String, name: String)? in
            guard let code = opt.locale?.language.languageCode?.identifier else { return nil }
            return (code: code, name: opt.displayName)
        }
        let (detectedLang, currentLang) = await MainActor.run { (originalAudioLanguage, player.selectedAudioLanguage) }
        await MainActor.run { player.availableAudioLanguages = languages }

        // On a quality switch the item is replaced but the user's language choice should survive.
        if !currentLang.isEmpty,
           let existing = group.options.first(where: { $0.locale?.language.languageCode?.identifier == currentLang }) {
            await MainActor.run { item.select(existing, in: group) }
            return
        }

        // Initial load: prefer the video's detected original language.
        if let lang = detectedLang,
           let byLang = group.options.first(where: { $0.locale?.language.languageCode?.identifier == lang || $0.locale?.identifier == lang }) {
            Log.player.info("[AVPlayerView] selecting audio by lang '\(lang)': \(byLang.displayName)")
            await MainActor.run {
                item.select(byLang, in: group)
                player.reportAudioLanguage(byLang.locale?.language.languageCode?.identifier ?? "")
            }
            return
        }

        // Language unknown or not found — use AVFoundation characteristics to identify
        // the original (non-dubbed) track, mirroring SmartTubeIOS's approach.
        let option = originalAudioOption(in: group)
        if let option {
            Log.player.info("[AVPlayerView] selecting audio via characteristic detection: \(option.displayName) locale=\(option.locale?.identifier ?? "nil")")
            await MainActor.run {
                item.select(option, in: group)
                player.reportAudioLanguage(option.locale?.language.languageCode?.identifier ?? "")
            }
        }
    }

    private func originalAudioOption(in group: AVMediaSelectionGroup) -> AVMediaSelectionOption? {
        // Phase 1: isMainProgramContent — authoritative, but only when it discriminates.
        // YouTube sometimes sets it on every dubbed track, making it useless in that case.
        let mainContent = group.options.filter { $0.hasMediaCharacteristic(.isMainProgramContent) }
        if !mainContent.isEmpty && mainContent.count < group.options.count {
            return mainContent.first
        }
        // Phase 2: HLS DEFAULT=YES — the track the manifest marks as default.
        if let def = group.defaultOption, group.options.contains(where: { $0 === def }) {
            return def
        }
        // Phase 3: non-auxiliary — AI-dubbed tracks carry isAuxiliaryContent; the original does not.
        let nonAuxiliary = group.options.filter { !$0.hasMediaCharacteristic(.isAuxiliaryContent) }
        if nonAuxiliary.count == 1 { return nonAuxiliary.first }
        // Phase 4: YouTube appends the creator's original audio last when AI dubs are present.
        return group.options.last
    }

    private func selectAudioTrack(_ lang: String, for item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
        let option = group.options.first { $0.locale?.language.languageCode?.identifier == lang || $0.locale?.identifier == lang }
        if let option {
            await MainActor.run { item.select(option, in: group) }
        }
    }
}
