import AVKit
import OSLog
import UnwatchedShared

extension AVPlayerViewModel {

    @MainActor
    func observeAppState() {
        if appLifecycleTasks.isEmpty {
            appLifecycleTasks = [observe(NetworkCost.pathChanged) {
                $0.handleNetworkCostChange()
                $0.updatePodcastStream()
            }]
            #if os(iOS)
            // the route can turn into AirPlay after external playback has started
            appLifecycleTasks.append(observe(AVAudioSession.routeChangeNotification) { $0.reloadForAirPlay() })
            appLifecycleTasks += [
                (UIApplication.didEnterBackgroundNotification, true),
                (UIApplication.willEnterForegroundNotification, false),
                (UIApplication.didBecomeActiveNotification, false)
            ].map { name, inBackground in
                observe(name) { $0.updateVideoHidden(inBackground: inBackground) }
            }
            #endif
        }
        updateVideoHidden(whileLoading: true)
    }

    private func observe(
        _ name: Notification.Name,
        _ handle: @escaping @MainActor (AVPlayerViewModel) -> Void
    ) -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: name) {
                guard let self else { return }
                handle(self)
            }
        }
    }

    /// Waits for what Wi-Fi buffered to play out: a reload drops it. `keepBuffer` false after audio only.
    @MainActor
    func handleNetworkCostChange(keepBuffer: Bool = true) {
        guard let item = avPlayer.currentItem, loadedVideoId != nil, !qualityPicked, isPlayingHLS else { return }
        guard NetworkCost.isMetered else {
            guard let task = networkReloadTask else { return }
            task.cancel()
            networkReloadTask = nil
            Log.player.info("[AVPlayerView] back on Wi-Fi, keeping the stream")
            applyQuality(height: appliedQualityHeight ?? targetQualityHeight, to: item)
            return
        }
        let height = targetQualityHeight
        guard networkReloadTask == nil, Self.isLower(height, than: appliedQualityHeight),
              !isVideoHidden, player.isLoading == nil else { return }
        let buffered = keepBuffer ? item.loadedTimeRanges.map(\.timeRangeValue).first { $0.containsTime(item.currentTime()) } : nil
        applyQuality(height: height, to: item)
        Log.player.info("[AVPlayerView] metered network, \(height)p after the buffered \(Int(buffered?.duration.seconds ?? 0))s")
        networkReloadTask = Task { @MainActor [weak self] in
            while true {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                guard avPlayer.currentItem === item, loadedVideoId != nil, !isVideoHidden, !qualityPicked else {
                    networkReloadTask = nil
                    return
                }
                let leftInBuffer = Self.bufferedAhead(of: item, within: buffered)
                guard player.isLoading == nil, leftInBuffer < Self.networkSwitchBufferMargin else { continue }
                networkReloadTask = nil
                let height = targetQualityHeight
                Log.player.info("[AVPlayerView] buffer low, reloading at \(height)p")
                reloadHLSItem(height: height)
                player.reportVideoQuality(StreamQualityHelper.menuHeight(forCap: height, in: player.availableVideoQualities))
                return
            }
        }
    }

    private static let networkSwitchBufferMargin: Double = 6

    private static func isLower(_ height: Int, than applied: Int?) -> Bool {
        let isAuto = height == 0
        let appliedAuto = (applied ?? 0) == 0
        return !isAuto && (appliedAuto || height < applied ?? 0)
    }

    /// Only what was buffered before the switch counts: what the item adds later came over mobile data.
    private static func bufferedAhead(of item: AVPlayerItem, within buffered: CMTimeRange?) -> Double {
        let now = item.currentTime()
        guard let buffered, buffered.containsTime(now),
              let range = item.loadedTimeRanges.map(\.timeRangeValue).first(where: { $0.containsTime(now) }) else { return 0 }
        if (item.duration - buffered.end).seconds < 1 { return .infinity }
        return (min(range.end, buffered.end) - now).seconds
    }

    /// `currentPlayerInfo` has an HLS URL even while its muxed fallback plays.
    @MainActor
    private var isPlayingHLS: Bool {
        guard let asset = avPlayer.currentItem?.asset as? AVURLAsset else { return false }
        if isPodcastVideo(avPlayer.currentItem) { return true }
        guard let hlsURL = currentPlayerInfo?.hlsURL else { return false }
        return HLSMasterLoader.streamURL(of: asset) == hlsURL
    }

    /// `inBackground` from the lifecycle notifications, which arrive before scenes change state;
    /// `applicationState` reads background throughout launch. `whileLoading` when a load is about to pick its stream.
    @MainActor
    func updateVideoHidden(inBackground: Bool? = nil, whileLoading: Bool = false) {
        let showsArtInstead = player.audioMode && player.video?.isPodcast != true
        #if os(iOS)
        let onScreen = UIApplication.shared.connectedScenes.contains {
            $0 is UIWindowScene && [.foregroundActive, .foregroundInactive].contains($0.activationState)
        }
        let hidden = showsArtInstead
            || (inBackground ?? !onScreen) && !player.pipEnabled && !avPlayer.isExternalPlaybackActive
        #else
        let hidden = showsArtInstead
        #endif
        guard hidden != isVideoHidden else { return }
        isVideoHidden = hidden
        Log.player.info("[AVPlayerView] video hidden: \(hidden)")
        if !whileLoading {
            updatePodcastStream(becameVisible: !hidden)
        }
        guard let item = avPlayer.currentItem, HLSMasterLoader.isRewritten(item.asset) || isPodcastVideo(item) else {
            return
        }
        // an item that started audio-only stays black when the cap is lifted
        if !hidden, item.presentationSize == .zero, player.isLoading == nil {
            Log.player.info("[AVPlayerView] no picture yet, reloading for the video")
            reloadHLSItem(height: targetQualityHeight)
            return
        }
        applyQuality(height: targetQualityHeight, to: item)
        if !hidden { handleNetworkCostChange(keepBuffer: false) }
    }
}
