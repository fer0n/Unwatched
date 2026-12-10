import AVKit
import OSLog
import UnwatchedShared
import WebKit

// Manages background pre-building of AVPlayerItems for the next queued video.
//
// Shared rather than owned by the view model: `PlayerSwitchManager` warms up the current video
// through here before any view model exists to consume it.
final class AVPlayerPrefetchManager {
    @MainActor static let shared = AVPlayerPrefetchManager(api: InnerTubeAPI())

    struct PrefetchResult {
        let videoId: String
        /// The warmed asset, not a ready-made `AVPlayerItem`: an item may only ever be attached
        /// to one `AVPlayer`, and `replaceCurrentItem(with: nil)` does not detach it
        /// synchronously — re-attaching one that was warmed on another player raises
        /// `AVPlayerItem cannot be associated with more than one instance of AVPlayer`.
        /// The consumer builds a fresh item from this asset; the asset keeps what warming
        /// loaded (manifest/variant playlists, moov, live connections, cached segments).
        let asset: AVURLAsset
        let playerInfo: PlayerInfo?
        /// Which InnerTube client `playerInfo` came from; `nil` when `playerInfo` is nil.
        let client: String?
        let headers: [String: String]
        let originalAudioLanguage: String
        let isWebViewHLS: Bool
        /// The 360p muxed MP4 last resort — see `AVPlayerViewModel.muxedFallbackStartedAt`.
        let isMuxed: Bool
        let masterURL: URL?
        let nSolver: (unsolved: String, solved: String)?
        let poToken: String?
        let proxyLoader: YTHLSProxyLoader?
        let audioTracks: [AudioTrack]
        let qualities: [(height: Int, label: String)]
    }

    private var prefetchTask: Task<Void, Never>?
    private var retryTask: Task<Void, Never>?
    private var retryVideoId: String?
    private var pausedUntil: Date?
    private var prefetchingVideoId: String?
    private(set) var result: PrefetchResult?

    private let api: InnerTubeAPI

    init(api: InnerTubeAPI) {
        self.api = api
    }

    // MARK: - Public interface

    /// `at` is the position playback will resume at, so warming buffers the segments needed next.
    @MainActor
    func prefetchNext(videoId: String, at time: Double? = nil, retryIfEmpty: Bool = false) {
        if retryIfEmpty, retryVideoId == videoId { return }
        startPrefetch(videoId: videoId, at: time, retryIfEmpty: retryIfEmpty, attempt: 0)
    }

    private static let botCheckPause: TimeInterval = 300

    @MainActor
    func pauseForBotCheck() {
        Log.player.info("[AVPlayerView] prefetch paused for \(Int(Self.botCheckPause))s after a bot check")
        pausedUntil = .now + Self.botCheckPause
        cancelAll()
    }

    @MainActor
    func resumeAfterBotCheck() {
        pausedUntil = nil
    }

    @MainActor
    private func startPrefetch(videoId: String, at time: Double?, retryIfEmpty: Bool, attempt: Int) {
        if retryIfEmpty, let pausedUntil, pausedUntil > .now { return }
        if result?.videoId == videoId { return }
        if prefetchingVideoId == videoId { return }
        cancelRetry()
        prefetchTask?.cancel()
        prefetchTask = nil
        stopWarming()
        result = nil
        prefetchingVideoId = videoId
        prefetchTask = Task {
            let built = await buildResult(videoId: videoId)
            await MainActor.run {
                guard !Task.isCancelled, self.prefetchingVideoId == videoId else { return }
                self.result = built
                self.prefetchingVideoId = nil
                if let built {
                    self.startWarming(built.asset, videoId: videoId, at: time)
                    self.probeStream(built)
                } else if retryIfEmpty {
                    self.scheduleRetry(videoId: videoId, at: time, attempt: attempt)
                }
            }
        }
    }

    private static let probeTimeout: Double = 10

    /// Clients that refuse a video often serve it a minute later.
    private static let retryDelays: [Double] = [20, 60, 180]

    @MainActor
    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
        retryVideoId = nil
    }

    @MainActor
    private func scheduleRetry(videoId: String, at time: Double?, attempt: Int) {
        guard attempt < Self.retryDelays.count else {
            Log.player.info("[AVPlayerView] prefetch gave up: \(videoId)")
            return
        }
        let delay = Self.retryDelays[attempt]
        Log.player.info("[AVPlayerView] prefetch retry \(attempt + 1) in \(Int(delay))s: \(videoId)")
        retryVideoId = videoId
        retryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            retryTask = nil
            retryVideoId = nil
            startPrefetch(videoId: videoId, at: time, retryIfEmpty: true, attempt: attempt + 1)
        }
    }

    /// Warms `videoId` and returns whether handing playback over to it won't stall. The result is
    /// left in place either way, for `consumeResult` to pick up.
    @MainActor
    func warmUp(videoId: String, at time: Double?, timeout: Double) async -> Bool {
        prefetchNext(videoId: videoId, at: time)
        return await Poll.until(timeout: timeout) {
            guard result?.videoId == videoId else {
                // the build finished without a playable stream
                return prefetchingVideoId == nil && result == nil ? .abort : .retry
            }
            guard !warmupProbeFailed, let item = warmupItem else {
                return warmupProbeFailed ? .abort : .retry
            }
            if item.status == .readyToPlay || !item.loadedTimeRanges.isEmpty {
                return .done
            }
            return item.status == .failed ? .abort : .retry
        }
    }

    /// Returns and clears the prefetched result for `videoId`, cancelling any in-flight task.
    /// Returns `nil` if no matching result is ready.
    @MainActor
    func consumeResult(for videoId: String) -> PrefetchResult? {
        guard result?.videoId == videoId else { return nil }
        let pre = result
        result = nil
        stopWarming()
        cancelRetry()
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchingVideoId = nil
        return pre
    }

    /// Drops whatever is held unless it is for `videoId`. See `AVPlayerViewModel.discardPrefetch`.
    @MainActor
    func discardUnlessHolding(_ videoId: String?) {
        guard let held = result?.videoId ?? prefetchingVideoId ?? retryVideoId, held != videoId else { return }
        Log.player.info("[AVPlayerView] discarding stale prefetch: \(held)")
        cancelAll()
    }

    @MainActor
    func cancelAll() {
        cancelRetry()
        prefetchTask?.cancel()
        prefetchTask = nil
        prefetchingVideoId = nil
        stopWarming()
        result = nil
    }

    // MARK: - Warm-up

    /// Paused, muted player whose only job is to make AVFoundation actually load the prefetched
    /// asset. An `AVPlayerItem` that is never some player's `currentItem` performs no I/O at
    /// all — it stays `.unknown` until it is attached — so without this the "prefetch" would
    /// only save the InnerTube round-trip and the manifest would still be fetched at switch time.
    ///
    /// The warmed item is a throwaway; only the *asset* is handed on (see `PrefetchResult`).
    /// What survives is what dominates start-up latency: parsed master/variant playlists or the
    /// moov atom, an established TLS connection to the CDN, and the initial segments in
    /// AVFoundation's HTTP cache.
    @MainActor private var warmupPlayer: AVPlayer?
    @MainActor private var warmupItem: AVPlayerItem?
    /// Set once the stream URL has answered with something unusable — see `probeStream`.
    @MainActor private var warmupProbeFailed = false
    @MainActor private var probeTask: Task<Void, Never>?

    /// Caps how much bandwidth warming steals from the video that is actually playing.
    private static let warmupBufferSeconds: Double = 10

    @MainActor
    private func startWarming(_ asset: AVURLAsset, videoId: String, at time: Double?) {
        let player = warmupPlayer ?? {
            let new = AVPlayer()
            new.isMuted = true
            new.volume = 0
            warmupPlayer = new
            return new
        }()
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = Self.warmupBufferSeconds
        warmupItem = item
        player.replaceCurrentItem(with: item)
        player.pause()
        if let time, time > 1 {
            player.seek(to: CMTime(seconds: time, preferredTimescale: 600))
        }
        Log.player.info("[AVPlayerView] prefetch warming started")
    }

    /// Whether the stream URL can be fetched at all — the fast "no" the warmed item can't give:
    /// its `status` stays `.unknown` while its player is paused, and playing it to force the issue
    /// would take over the audio session from the player the switch is meant to hand over.
    @MainActor
    private func probeStream(_ pre: PrefetchResult) {
        warmupProbeFailed = false
        probeTask?.cancel()
        guard !pre.isWebViewHLS else {
            // its manifest was already fetched and status-checked while the result was built
            return
        }
        let url = pre.asset.url
        var headers = pre.headers
        if headers["User-Agent"] == nil {
            headers["User-Agent"] = AVPlayerViewModel.userAgent(forStreamURL: url)
        }
        let videoId = pre.videoId
        probeTask = Task { @MainActor [weak self] in
            var request = URLRequest(url: url, timeoutInterval: Self.probeTimeout)
            for (field, value) in headers {
                request.setValue(value, forHTTPHeaderField: field)
            }
            request.setValue("bytes=0-1", forHTTPHeaderField: "Range")
            // `bytes` returns on the response head, so a server that ignores the range header
            // doesn't get to send the stream body to a request that only wants its status
            let response = try? await URLSession.app.bytes(for: request)
            response?.0.task.cancel()
            let status = (response?.1 as? HTTPURLResponse)?.statusCode ?? 0
            guard let self, !Task.isCancelled, self.result?.videoId == videoId else {
                return
            }
            Log.player.info("[AVPlayerView] prefetch stream probe: \(status) — \(videoId)")
            self.warmupProbeFailed = !(200...299).contains(status)
        }
    }

    @MainActor
    private func stopWarming() {
        warmupPlayer?.replaceCurrentItem(with: nil)
        warmupItem = nil
        warmupProbeFailed = false
        probeTask?.cancel()
        probeTask = nil
    }
}

// MARK: - Building

extension AVPlayerPrefetchManager {

    private struct ClientResult: @unchecked Sendable {
        let priority: Int
        let client: String
        let info: PlayerInfo
    }

    private func buildResult(videoId: String) async -> PrefetchResult? {
        Log.player.info("[AVPlayerView] prefetch starting: \(videoId)")

        if let cached = await MainActor.run(body: { WKHLSManager.shared.validEntry(for: videoId) }) {
            Log.player.info("[AVPlayerView] prefetch wkHLS cache hit: \(videoId)")
            return await buildWebViewHLSResult(url: cached.url, nSolver: cached.nSolver,
                                               poToken: cached.poToken, originalAudioLanguage: "",
                                               videoId: videoId)
        }

        // Deliberately no WKWebView extraction here: it takes up to 40 s, it can only ever
        // finish long after the user has moved on, and it monopolises the shared singleton
        // extractor that the foreground `primaryRace` needs.
        let results = await fetchAllClients(videoId: videoId)
        guard !Task.isCancelled else { return nil }

        // 1. HLS, in the same client-priority order the playback loop prefers.
        if let hit = results.first(where: { $0.info.hlsURL != nil }), let hlsURL = hit.info.hlsURL {
            let headers = StreamHeaders.hls(forClient: hit.client)
            let asset = AVURLAsset(url: hlsURL, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
            Log.player.info("[AVPlayerView] prefetch built asset (HLS/\(hit.client)): \(videoId)")
            return PrefetchResult(videoId: videoId, asset: asset,
                                  playerInfo: hit.info, client: hit.client, headers: headers,
                                  originalAudioLanguage: hit.info.originalAudioLanguage,
                                  isWebViewHLS: false, isMuxed: false, masterURL: nil, nSolver: nil,
                                  poToken: nil, proxyLoader: nil, audioTracks: [],
                                  qualities: StreamQualityHelper.videoQualities(from: hit.info))
        }

        // 2. Muxed direct MP4 (360p) — `exhaustiveRetry`'s last resort. Android only, exactly
        //    as the playback loop does it: other clients hand out muxed URLs that AVPlayer
        //    cannot open (observed: MWEB's itag=18 fails with -11829 "Cannot Open"), which
        //    would burn the prefetch on a stream that is guaranteed to fail.
        //    SABR URLs serve binary UMP data rather than a playable MP4, so they're excluded.
        for hit in results where hit.client == "Android" {
            guard let muxedURL = hit.info.bestMuxedDownloadURL,
                  !muxedURL.absoluteString.contains("c=TVHTML5") else { continue }
            let userAgent = AVPlayerViewModel.userAgent(forStreamURL: muxedURL)
            let asset = AVURLAsset(url: muxedURL,
                                   options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": userAgent]])
            Log.player.info("[AVPlayerView] prefetch built asset (muxed/\(hit.client)): \(videoId)")
            return PrefetchResult(videoId: videoId, asset: asset,
                                  playerInfo: hit.info, client: hit.client, headers: [:],
                                  originalAudioLanguage: hit.info.originalAudioLanguage,
                                  isWebViewHLS: false, isMuxed: true, masterURL: nil, nSolver: nil,
                                  poToken: nil, proxyLoader: nil, audioTracks: [],
                                  qualities: StreamQualityHelper.videoQualities(from: hit.info, muxedOnly: true))
        }

        Log.player.info("[AVPlayerView] prefetch found no playable stream: \(videoId)")
        return nil
    }

    /// Fires the same InnerTube clients as `AVPlayerViewModel.exhaustiveRetry`, in parallel,
    /// and returns every success ordered by preference (lower = preferred).
    ///
    /// Deliberately a separate implementation rather than a shared helper: `exhaustiveRetry`
    /// is kept structurally aligned with upstream SmartTubeIOS so syncs stay a straight
    /// diff-and-apply, and it plays items as they arrive — which a prefetch must not do.
    /// A single pass only; when it comes up empty the normal load path runs as usual.
    private func fetchAllClients(videoId: String) async -> [ClientResult] {
        let api = self.api
        var results: [ClientResult] = []

        await withTaskGroup(of: Optional<ClientResult>.self) { group in
            group.addTask {
                (try? await retryWithBackoff(label: "prefetch/MWEB") {
                    try await api.fetchPlayerInfoMWEB(videoId: videoId)
                }).map { ClientResult(priority: 1, client: "MWEB", info: $0) }
            }
            group.addTask {
                (try? await retryWithBackoff(label: "prefetch/TVEmbedded") {
                    try await api.fetchPlayerInfoTVEmbedded(videoId: videoId)
                }).map { ClientResult(priority: 2, client: "TVEmbedded", info: $0) }
            }
            group.addTask {
                (try? await retryWithBackoff(label: "prefetch/WebSafari") {
                    try await api.fetchPlayerInfoWebSafari(videoId: videoId)
                }).map { ClientResult(priority: 3, client: "WebSafari", info: $0) }
            }
            group.addTask {
                (try? await retryWithBackoff(label: "prefetch/iOS") {
                    try await api.fetchPlayerInfo(videoId: videoId)
                }).map { ClientResult(priority: 4, client: "iOS", info: $0) }
            }
            group.addTask {
                (try? await retryWithBackoff(label: "prefetch/Android") {
                    try await api.fetchPlayerInfoAndroid(videoId: videoId)
                }).map { ClientResult(priority: 5, client: "Android", info: $0) }
            }
            group.addTask {
                (try? await retryWithBackoff(label: "prefetch/AndroidVR") {
                    try await api.fetchPlayerInfoAndroidVR(videoId: videoId)
                }).map { ClientResult(priority: 6, client: "AndroidVR", info: $0) }
            }

            for await maybe in group {
                if Task.isCancelled { group.cancelAll(); return }
                if let hit = maybe { results.append(hit) }
            }
        }

        results.sort { $0.priority < $1.priority }
        return results
    }

    private func buildWebViewHLSResult(url: URL, nSolver: (unsolved: String, solved: String)?,
                                       poToken: String? = nil, originalAudioLanguage: String,
                                       videoId: String, playerInfo: PlayerInfo? = nil) async -> PrefetchResult? {
        let ua = WKHLSManager.desktopSafariUA
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.app.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let manifestText = String(data: data, encoding: .utf8), !manifestText.isEmpty else {
            Log.player.info("[AVPlayerView] prefetch wkHLS manifest probe failed: \(videoId)")
            return nil
        }
        guard let proxyURL = url.proxyURL else { return nil }
        let proxyLoader = YTHLSProxyLoader(ua: ua, nSolver: nSolver, poToken: poToken)
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(proxyLoader, queue: .global(qos: .userInitiated))
        let qualities = StreamQualityHelper.qualitiesFromHLSManifest(manifestText)
        let audioTracks = parseHLSAudioLanguages(from: manifestText)
        Log.player.info("[AVPlayerView] prefetch built asset (wkHLS): \(videoId)")
        return PrefetchResult(videoId: videoId, asset: asset,
                              playerInfo: playerInfo, client: nil, headers: [:],
                              originalAudioLanguage: originalAudioLanguage,
                              isWebViewHLS: true, isMuxed: false, masterURL: url, nSolver: nSolver,
                              poToken: poToken, proxyLoader: proxyLoader, audioTracks: audioTracks,
                              qualities: qualities)
    }
}
