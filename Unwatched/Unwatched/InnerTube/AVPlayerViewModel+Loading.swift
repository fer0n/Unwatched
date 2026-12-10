import AVKit
import OSLog
import SwiftUI
import UnwatchedShared
import WebKit

/// One row of `AVPlayerViewModel.retryClients`.
struct RetryClient: Sendable {
    let priority: Int
    let name: String
    let fetch: @Sendable (InnerTubeAPI, String) async throws -> PlayerInfo
}

extension AVPlayerViewModel {

    // MARK: - Entry point

    /// Loads and plays `videoId`.
    @MainActor
    func fetchAndPlay(videoId: String, useAndroidFallback: Bool = false) async {
        Log.player.info("[AVPlayerView] fetchAndPlay: \(videoId) android=\(useAndroidFallback)")

        if let video = player.video, let mediaUrl = video.mediaUrl {
            await playDirectMedia(
                url: PodcastDownloadStore.playbackUrl(for: video) ?? mediaUrl,
                videoId: videoId
            )
            return
        }

        if !useAndroidFallback,
           let cached = WKHLSManager.shared.validEntry(for: videoId) {
            Log.player.info("[AVPlayerView] wkHLS: cache hit for \(videoId)")
            if await playWebViewHLS(url: cached.url, nSolver: cached.nSolver, poToken: cached.poToken, videoId: videoId) {
                return
            }
        }

        if !useAndroidFallback {
            if await primaryRace(videoId: videoId) { return }
            if Task.isCancelled { return }
        }

        await exhaustiveRetry(videoId: videoId)
    }

    // MARK: - Direct media (podcast episodes)

    /// Podcast episodes ship with a stream URL, so there's nothing to resolve and nothing to fall back to: the
    /// enclosure either plays or the episode is unavailable.
    @MainActor
    func playDirectMedia(url: URL, videoId: String) async {
        Log.player.info("[AVPlayerView] direct media: \(videoId)")
        if canTrimSilence(url: url),
           startTrimmedPlayback(url: url, videoId: videoId, startAt: pendingSeekToTime ?? player.getStartPosition()) {
            return
        }

        let item = AVPlayerItem(url: url)
        if await playPodcastItem(item, videoId: videoId) {
            return
        }

        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        player.isLoading = nil
        loadError = item.error ?? VideoError.noVideoUrl
        clearPendingReposition()
    }

    // MARK: - Primary race (iOS client HLS vs WKWebView extraction)

    /// Starts WKWebView HLS extraction in parallel with the iOS client fetch.
    @MainActor
    func primaryRace(videoId: String) async -> Bool {
        let webViewTask = Task { await YouTubeWebViewHLSExtractor.shared.extractHLSURL(videoId: videoId) }

        let info: PlayerInfo
        do {
            info = try await retryWithBackoff(label: "iOS-primary") {
                try await self.api.fetchPlayerInfo(videoId: videoId)
            }
        } catch {
            // IP-block / sign-in / transient: let exhaustiveRetry surface a precise error.
            YouTubeWebViewHLSExtractor.shared.cancel()
            webViewTask.cancel()
            Log.player.error("[AVPlayerView] primary iOS fetch failed: \(videoId) — \(error.localizedDescription)")
            return handleScheduledVideo(error, videoId: videoId)
        }

        if info.hlsURL != nil {
            YouTubeWebViewHLSExtractor.shared.cancel()
            webViewTask.cancel()
            return await tryHLS(videoId: videoId, info: info, client: "iOS")
        }

        // iOS has no HLS. The extraction is the only route above 360p for these videos, but it
        // takes seconds to tens of seconds — far longer than `exhaustiveRetry` needs to find a
        // playable stream (measured: 3.7 s of a 5.4 s cold load was spent waiting for it, and it
        // had not finished even then). So don't wait: fall through now and let the extraction
        // upgrade the stream in place if it lands while playback is still on the muxed fallback.
        Log.player.info("[AVPlayerView] iOS has no HLS — continuing with exhaustiveRetry,"
                    + " WKWebView extraction upgrades in place: \(videoId)")
        cacheWebViewExtractionWhenDone(webViewTask, videoId: videoId)
        return false
    }

    // MARK: - Late WKWebView extraction

    /// How long after the muxed fallback started a late extraction may still swap the stream.
    /// Past this the rebuffer costs more than the quality gain is worth; the URL is cached either
    /// way, so the next play of the same video starts on HLS via `fetchAndPlay`'s fast path.
    static let webViewLateSwapMaxAge: Double = 20

    /// Keeps the WKWebView extraction started by `primaryRace` alive after playback has moved on: its URL is cached
    /// for the next play, and — while playback is still on the 360p muxed fallback — swapped in live.
    @MainActor
    func cacheWebViewExtractionWhenDone(_ task: Task<URL?, Never>, videoId: String) {
        webViewCacheTask?.cancel()
        webViewCacheTask = Task { @MainActor in
            guard let url = await task.value, !Task.isCancelled else { return }
            let pot = YouTubeWebViewHLSExtractor.shared.extractedPoToken
            let nSolver = YouTubeWebViewHLSExtractor.shared.extractedNSolver
            if let pot { await self.api.storeExternalPoToken(pot, for: videoId) }
            WKHLSManager.shared.store(url: url, nSolver: nSolver, poToken: pot, for: videoId)
            Log.player.info("[AVPlayerView] late WKWebView extraction cached for \(videoId)")

            guard !Task.isCancelled, self.player.video?.youtubeId == videoId else { return }
            await self.swapInWebViewHLS(url: url, nSolver: nSolver, poToken: pot, videoId: videoId)
        }
    }

    /// Upgrades a playing 360p muxed fallback to a freshly extracted WKWebView HLS stream,
    /// resuming at the current position. Mirrors `backgroundQualityUpgrade`'s swap, down to
    /// restoring the fallback when the new item never becomes ready.
    @MainActor
    func swapInWebViewHLS(url: URL, nSolver: (unsolved: String, solved: String)?,
                          poToken: String?, videoId: String) async {
        // `backgroundQualityUpgrade` may still be deciding; both replace the current item, so
        // let it settle first rather than have the two swap over each other.
        if let upgrade = backgroundQualityUpgradeTask { _ = await upgrade.value }
        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        guard let startedAt = muxedFallbackStartedAt else {
            Log.player.info("[AVPlayerView] late wkHLS: not on the muxed fallback — cached only: \(videoId)")
            return
        }
        let age = startedAt.distance(to: Date())
        if age > Self.webViewLateSwapMaxAge {
            Log.player.info("[AVPlayerView] late wkHLS: fallback running for \(Int(age))s — cached only: \(videoId)")
            return
        }

        let pos = resumePosition
        let resume = (pos > 0.5 && !pos.isNaN && !pos.isInfinite) ? pos : nil

        let fallbackInfo = currentPlayerInfo
        pendingSeekToTime = resume
        Log.player.info("[AVPlayerView] late wkHLS: upgrading muxed → HLS: \(videoId)")
        if await playWebViewHLS(url: url, nSolver: nSolver, poToken: poToken, videoId: videoId) { return }

        guard !Task.isCancelled, player.video?.youtubeId == videoId, let fallbackInfo else { return }
        Log.player.info("[AVPlayerView] late wkHLS: upgrade failed — restoring muxed fallback: \(videoId)")
        pendingSeekToTime = resume
        _ = await tryMuxed(videoId: videoId, info: fallbackInfo, client: "Android")
    }

    // MARK: - Exhaustive parallel retry

    /// Priority is lower = preferred when several clients come back with adaptive-only streams.
    static let retryClients: [RetryClient] = [
        RetryClient(priority: 1, name: "MWEB", fetch: { try await $0.fetchPlayerInfoMWEB(videoId: $1) }),
        RetryClient(priority: 2, name: "TVEmbedded", fetch: { try await $0.fetchPlayerInfoTVEmbedded(videoId: $1) }),
        RetryClient(priority: 3, name: "WebSafari", fetch: { try await $0.fetchPlayerInfoWebSafari(videoId: $1) }),
        RetryClient(priority: 4, name: "iOS", fetch: { try await $0.fetchPlayerInfo(videoId: $1) }),
        RetryClient(priority: 5, name: "Android", fetch: { try await $0.fetchPlayerInfoAndroid(videoId: $1) }),
        RetryClient(priority: 6, name: "AndroidVR", fetch: { try await $0.fetchPlayerInfoAndroidVR(videoId: $1) }),
    ]

    /// The new spine, mirroring SmartTubeIOS `exhaustiveRetry`'s attempt loop (lines 241-454):
    /// repeat up to 3 times, each attempt firing all clients in parallel. HLS results are played
    /// immediately as they arrive (first success wins); adaptive-only results are queued and tried
    /// in priority order; muxed is the last resort. IP-block short-circuits the whole loop.
    @MainActor
    func exhaustiveRetry(videoId: String) async {
        struct FetchResult: @unchecked Sendable {
            let priority: Int
            let client: String
            let info: PlayerInfo
        }
        enum FetchOutcome: @unchecked Sendable {
            case result(FetchResult)
            case ipBlocked(Error)
            case botCheck(Error)
            case scheduled(Error)
            case ageRestricted(Error)
            case unavailable(priority: Int, error: Error)
            case removed(Error)
        }

        @Sendable func verdict(_ error: Error, priority: Int) -> FetchOutcome? {
            if case APIError.ageRestricted = error { return .ageRestricted(error) }
            if case APIError.ipBlocked = error { return .ipBlocked(error) }
            if case APIError.botCheck = error { return .botCheck(error) }
            if case APIError.scheduled = error { return .scheduled(error) }
            if case APIError.unavailable = error { return .unavailable(priority: priority, error: error) }
            if case APIError.removed = error { return .removed(error) }
            return nil
        }

        let api = self.api
        var unavailable: (priority: Int, error: Error)?
        var removed: Error?
        var botCheck: Error?

        for attempt in 1...3 {
            guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
            Log.player.info("[AVPlayerView] exhaustiveRetry \(attempt)/3: \(videoId)")

            var pendingNonHLS: [FetchResult] = []
            var androidInfoForMuxed: PlayerInfo?
            var ipBlockError: Error?
            var scheduledError: Error?
            var ageError: Error?
            var removedCount = 0
            var botCheckCount = 0
            var played = false

            // each fetch survives transient network blips via retryWithBackoff
            await withTaskGroup(of: Optional<FetchOutcome>.self) { group in
                for client in Self.retryClients {
                    group.addTask {
                        do {
                            let info = try await retryWithBackoff(label: "\(client.name)[\(attempt)]") {
                                try await client.fetch(api, videoId)
                            }
                            return .result(FetchResult(priority: client.priority, client: client.name, info: info))
                        } catch {
                            return verdict(error, priority: client.priority)
                        }
                    }
                }

                for await maybe in group {
                    guard let outcome = maybe else { continue }
                    switch outcome {
                    case .ipBlocked(let err):
                        ipBlockError = err
                        group.cancelAll()
                        return
                    case .scheduled(let err):
                        scheduledError = err
                        group.cancelAll()
                        return
                    case .ageRestricted(let err):
                        // TVEmbedded and AndroidVR can still serve an age gate: let them finish
                        ageError = err
                    case .unavailable(let priority, let err):
                        if priority < unavailable?.priority ?? .max {
                            unavailable = (priority, err)
                        }
                    case .removed(let err):
                        removed = err
                        removedCount += 1
                    case .botCheck(let err):
                        botCheck = err
                        botCheckCount += 1
                    case .result(let r):
                        if r.client == "Android" { androidInfoForMuxed = r.info }
                        if r.info.hlsURL != nil {
                            // HLS present → try immediately; first success wins.
                            if await tryAllStreams(videoId: videoId, info: r.info,
                                                   client: r.client, label: "\(r.client)[\(attempt)]",
                                                   skipMuxed: true) {
                                played = true
                                group.cancelAll()
                                return
                            }
                        } else {
                            pendingNonHLS.append(r)
                        }
                    }
                }
            }

            if played { return }

            if removedCount == Self.retryClients.count, let removed {
                if !failPlayback(removed) {
                    player.pause()
                }
                return
            }

            if let ageError, handleAgeRestrictedVideo(ageError, videoId: videoId) {
                return
            }
            if let scheduledError, handleScheduledVideo(scheduledError, videoId: videoId) {
                return
            }
            if let ipBlockError {
                Log.player.error("[AVPlayerView] IP blocked during parallel fetch: \(videoId)")
                Signal.error("youtubeIpBlocked")
                failPlayback(ipBlockError)
                return
            }
            if botCheckCount > 0, botCheckCount + removedCount == Self.retryClients.count, let botCheck {
                if removedCount > botCheckCount, let removed {
                    if !failPlayback(removed) {
                        player.pause()
                    }
                    return
                }
                Log.player.error("[AVPlayerView] every client got the bot check: \(videoId)")
                Signal.error("youtubeBotCheck")
                AVPlayerPrefetchManager.shared.pauseForBotCheck()
                failPlayback(botCheck)
                return
            }
            guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }

            // Adaptive-only results, in priority order. AndroidVR is deferred when a muxed
            // fallback exists — muxed plays instantly and backgroundQualityUpgrade retries VR.
            pendingNonHLS.sort { $0.priority < $1.priority }
            let hasMuxedFallback = androidInfoForMuxed?.bestMuxedDownloadURL != nil
            for candidate in pendingNonHLS {
                guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
                if hasMuxedFallback && candidate.client == "AndroidVR" { continue }
                if await tryAllStreams(videoId: videoId, info: candidate.info,
                                       client: candidate.client, label: "\(candidate.client)[\(attempt)]",
                                       skipMuxed: true) {
                    return
                }
            }

            guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }

            // Muxed direct MP4 (360p last resort). On success, upgrade quality in the background.
            if let androidInfo = androidInfoForMuxed, androidInfo.bestMuxedDownloadURL != nil {
                if await tryAllStreams(videoId: videoId, info: androidInfo,
                                       client: "Android", label: "Android[\(attempt)]/muxed",
                                       skipMuxed: false) {
                    let upgradeId = videoId
                    let fallback = androidInfo
                    backgroundQualityUpgradeTask?.cancel()
                    backgroundQualityUpgradeTask = Task { await self.backgroundQualityUpgrade(videoId: upgradeId, fallbackInfo: fallback) }
                    return
                }
            }
            if cutShortFallback?.videoId == videoId { break }
        }

        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        if await playCutShortFallback(videoId: videoId) { return }
        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        Log.player.error("[AVPlayerView] all retry attempts exhausted: \(videoId)")
        Signal.error("nativeStreamUnavailable")
        failPlayback(unavailable?.error ?? botCheck ?? APIError.unavailable("Unable to play this video"))
    }

    /// Tries HLS → adaptive composition → (optionally) muxed from one `PlayerInfo`.
    /// Returns `true` as soon as a stream reaches `.readyToPlay`.
    @MainActor
    func tryAllStreams(videoId: String, info: PlayerInfo, client: String,
                       label: String, skipMuxed: Bool) async -> Bool {
        Log.player.info("[AVPlayerView] \(label): HLS=\(info.hlsURL != nil) adaptiveV=\(info.bestAdaptiveVideoURL != nil) muxed=\(info.bestMuxedDownloadURL != nil) skipMuxed=\(skipMuxed)")

        // 1. HLS — native AVPlayer ABR, alternate audio renditions.
        if info.hlsURL != nil {
            if await tryHLS(videoId: videoId, info: info, client: client) { return true }
            if Task.isCancelled || player.video?.youtubeId != videoId { return false }
        }

        // 2. Adaptive composition (video-only + audio-only).
        if info.bestAdaptiveVideoURL != nil, info.bestAdaptiveAudioURL != nil {
            let isVR = client == "AndroidVR"
            if info.containsSabrFormats {
                Log.player.info("[AVPlayerView] \(label): adaptive URLs are SABR (c=TVHTML5) — skipping composition")
            } else if info.containsRqhAdaptiveFormats && !isVR {
                // rqh=1 stalls loadTracks unless the client is CDN-exempt (AndroidVR).
                Log.player.info("[AVPlayerView] \(label): adaptive URLs are rqh=1 and client not CDN-exempt — skipping composition")
            } else {
                if await playAdaptiveComposition(videoId: videoId, info: info, client: client) { return true }
                if Task.isCancelled || player.video?.youtubeId != videoId { return false }
            }
        }

        // 3. Muxed direct MP4 (last resort).
        if !skipMuxed {
            if await tryMuxed(videoId: videoId, info: info, client: client) { return true }
        }

        return false
    }

    // MARK: - Stream attempts

    /// Plays the HLS manifest from `info`. UA mirrors SmartTubeIOS's two playback paths:
    ///  • iOS client HLS → Chrome/Web UA unlocks higher-quality variants
    ///  • WebSafari HLS  → Safari macOS UA (CDN validates it)
    ///  • all other HLS  → iOS UA
    @MainActor
    func tryHLS(videoId: String, info: PlayerInfo, client: String, acceptCutShort: Bool = false) async -> Bool {
        guard let hlsURL = info.hlsURL else { return false }
        let headers = StreamHeaders.hls(forClient: client)
        let asset = AVURLAsset(url: hlsURL, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        let qualities = StreamQualityHelper.videoQualities(from: info, muxedOnly: false)

        originalAudioLanguage = info.originalAudioLanguage
        currentPlayerInfo = info
        currentHLSHeaders = headers
        isUsingComposition = false
        isUsingWebViewHLS = false
        muxedFallbackStartedAt = nil
        player.availableVideoQualities = qualities
        applyTranscriptUrl(from: info, client: client)
        applyAspectRatioFromFormats(info)

        if await attemptItem(item, videoId: videoId, acceptCutShort: acceptCutShort) { return true }
        if isCutShort(item) { cutShortFallback = (videoId, info, client) }
        return false
    }

    /// Composes a video-only + audio-only adaptive stream pair via `AVMutableComposition`.
    /// VP9 is excluded (decode failures on some Apple hardware) and H.264 preferred.
    @MainActor
    func playAdaptiveComposition(videoId: String, info: PlayerInfo, client: String) async -> Bool {
        let videoURL: URL? = {
            let candidates = info.formats.filter {
                $0.mimeType.hasPrefix("video/mp4") &&
                    !$0.mimeType.contains(", ") &&
                    !$0.mimeType.contains("vp09") &&
                    $0.url != nil
            }
            return candidates.sorted { lhs, rhs in
                let lH264 = lhs.mimeType.contains("avc1")
                let rH264 = rhs.mimeType.contains("avc1")
                if lH264 != rH264 { return lH264 }
                return (lhs.bitrate ?? 0) > (rhs.bitrate ?? 0)
            }.first?.url
        }()
        guard let videoURL, let audioURL = info.bestAdaptiveAudioURL else { return false }

        Log.player.info("[AVPlayerView] adaptive composition starting: \(videoId)")
        let ua = Self.userAgent(forStreamURL: videoURL)
        let videoAsset = AVURLAsset(url: videoURL, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua]])
        let audioAsset = AVURLAsset(url: audioURL, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua]])

        do {
            // 8-second timeout: rqh=1 CDN enforcement can stall loadTracks indefinitely.
            struct TrackPair: @unchecked Sendable {
                let video: [AVAssetTrack]
                let audio: [AVAssetTrack]
            }
            let (trackStream, trackCont) = AsyncStream<TrackPair?>.makeStream()
            let capturedVideo = videoAsset
            let capturedAudio = audioAsset
            Task.detached {
                if let v = try? await capturedVideo.loadTracks(withMediaType: .video),
                   let a = try? await capturedAudio.loadTracks(withMediaType: .audio) {
                    trackCont.yield(TrackPair(video: v, audio: a))
                } else {
                    trackCont.yield(nil)
                }
                trackCont.finish()
            }
            Task.detached {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                trackCont.yield(nil)
                trackCont.finish()
            }
            guard let pairOrNil = await trackStream.first(where: { _ in true }),
                  let pair = pairOrNil else {
                Log.player.error("[AVPlayerView] adaptive composition: loadTracks timed out or failed: \(videoId)")
                return false
            }

            guard let sourceVideo = pair.video.first, let sourceAudio = pair.audio.first else {
                Log.player.error("[AVPlayerView] adaptive composition: missing video or audio track: \(videoId)")
                return false
            }

            let duration = try await videoAsset.load(.duration)
            let timeRange = CMTimeRange(start: .zero, duration: duration)

            let composition = AVMutableComposition()
            guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
                  let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                Log.player.error("[AVPlayerView] adaptive composition: could not add tracks: \(videoId)")
                return false
            }

            try compVideo.insertTimeRange(timeRange, of: sourceVideo, at: .zero)
            try compAudio.insertTimeRange(timeRange, of: sourceAudio, at: .zero)

            if Task.isCancelled { return false }

            Log.player.info("[AVPlayerView] adaptive composition built: \(videoId)")
            let item = AVPlayerItem(asset: composition)
            let qualities = StreamQualityHelper.videoQualities(from: info)
            originalAudioLanguage = info.originalAudioLanguage
            currentPlayerInfo = info
            isUsingComposition = true
            isUsingWebViewHLS = false
            muxedFallbackStartedAt = nil
            player.availableVideoQualities = qualities
            applyTranscriptUrl(from: info, client: client)
            applyAspectRatioFromFormats(info)
            return await attemptItem(item, videoId: videoId)
        } catch {
            if Task.isCancelled { return false }
            Log.player.error("[AVPlayerView] adaptive composition failed: \(videoId) — \(error.localizedDescription)")
            return false
        }
    }

    /// Plays the muxed (combined video+audio) MP4 — 360p last resort.
    @MainActor
    func tryMuxed(videoId: String, info: PlayerInfo, client: String) async -> Bool {
        guard let muxedURL = info.bestMuxedDownloadURL else { return false }
        // TVHTML5 SABR-protocol URLs serve binary data, not a playable MP4 (AVPlayer -11828).
        if muxedURL.absoluteString.contains("c=TVHTML5") {
            Log.player.info("[AVPlayerView] skipping SABR muxed URL (c=TVHTML5): \(videoId)")
            return false
        }
        let ua = Self.userAgent(forStreamURL: muxedURL)
        let asset = AVURLAsset(url: muxedURL, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua]])
        let item = AVPlayerItem(asset: asset)
        let qualities = StreamQualityHelper.videoQualities(from: info, muxedOnly: true)

        originalAudioLanguage = info.originalAudioLanguage
        currentPlayerInfo = info
        currentHLSHeaders = [:]
        isUsingComposition = false
        isUsingWebViewHLS = false
        muxedFallbackStartedAt = Date()
        player.availableVideoQualities = qualities
        applyTranscriptUrl(from: info, client: client)
        applyAspectRatioFromFormats(info)

        return await attemptItem(item, videoId: videoId)
    }

    // MARK: - Background quality upgrade

    /// After a low-quality muxed (360p) stream starts playing, fetch an HLS manifest in the
    /// background (TVEmbedded → MWEB) and swap the item at the current position so the user sees
    /// no gap. If the upgrade fails to play, the muxed fallback is restored. Mirrors
    /// SmartTubeIOS `backgroundQualityUpgrade`.
    @MainActor
    func backgroundQualityUpgrade(videoId: String, fallbackInfo: PlayerInfo) async {
        try? await Task.sleep(nanoseconds: 700_000_000)   // let readyToPlay fire first
        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }

        var upgradeInfo: PlayerInfo?
        if let tv = try? await retryWithBackoff(label: "upgrade/TVEmbedded", {
            try await self.api.fetchPlayerInfoTVEmbedded(videoId: videoId)
        }), tv.hlsURL != nil {
            upgradeInfo = tv
        } else if let mw = try? await retryWithBackoff(label: "upgrade/MWEB", {
            try await self.api.fetchPlayerInfoMWEB(videoId: videoId)
        }), mw.hlsURL != nil {
            upgradeInfo = mw
        }

        guard !Task.isCancelled, player.video?.youtubeId == videoId else { return }
        guard let upgradeInfo else {
            Log.player.info("[AVPlayerView] no HLS quality upgrade available — staying on muxed: \(videoId)")
            return
        }

        let pos = resumePosition
        let resume = (pos > 0.5 && !pos.isNaN && !pos.isInfinite) ? pos : nil
        pendingSeekToTime = resume
        Log.player.info("[AVPlayerView] attempting background HLS quality upgrade: \(videoId)")
        if await tryHLS(videoId: videoId, info: upgradeInfo, client: "TVEmbedded") { return }

        // Upgrade failed — restore the muxed fallback at the saved position.
        Log.player.info("[AVPlayerView] HLS upgrade failed — restoring muxed fallback: \(videoId)")
        pendingSeekToTime = resume
        _ = await tryMuxed(videoId: videoId, info: fallbackInfo, client: "Android")
    }

    // MARK: - WKWebView HLS playback

    @MainActor
    func playWebViewHLS(url: URL, nSolver: (unsolved: String, solved: String)?, poToken: String?, videoId: String) async -> Bool {
        Log.player.info("[AVPlayerView] wkHLS: probing manifest: \(videoId)")
        let ua = WKHLSManager.desktopSafariUA
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.app.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let manifestText = String(data: data, encoding: .utf8),
              !manifestText.isEmpty else {
            Log.player.error("[AVPlayerView] wkHLS: manifest fetch failed: \(videoId)")
            return false
        }

        guard let proxyURL = url.proxyURL else { return false }
        let proxyLoader = YTHLSProxyLoader(ua: ua, nSolver: nSolver, poToken: poToken)
        let asset = AVURLAsset(url: proxyURL)
        asset.resourceLoader.setDelegate(proxyLoader, queue: .global(qos: .userInitiated))

        let item = AVPlayerItem(asset: asset)
        let qualities = StreamQualityHelper.qualitiesFromHLSManifest(manifestText)
        let audioTracks = parseHLSAudioLanguages(from: manifestText)

        currentPlayerInfo = nil
        currentHLSHeaders = [:]
        isUsingComposition = false
        isUsingWebViewHLS = true
        muxedFallbackStartedAt = nil
        webViewHLSMasterURL = url
        webViewHLSNSolver = nSolver
        webViewHLSPoToken = poToken
        webViewHLSProxyLoader = proxyLoader
        webViewHLSSelectedContentID = nil  // default = original audio
        webViewHLSAudioContentIDs = Dictionary(uniqueKeysWithValues: audioTracks.map { ($0.languageCode, $0.contentID) })
        player.availableVideoQualities = qualities
        if !audioTracks.isEmpty {
            player.availableAudioLanguages = audioTracks.map { (code: $0.languageCode, name: $0.name) }
            player.reportAudioLanguage(
                audioTracks.first(where: \.isOriginal)?.languageCode
                    ?? audioTracks.first?.languageCode
                    ?? ""
            )
        }
        return await attemptItem(item, videoId: videoId)
    }

    // MARK: - Item lifecycle

    static let minResumePosition: Double = 0.5

    /// How far ahead of the playhead a podcast enclosure keeps downloading.
    static let podcastForwardBuffer: Double = 600

    /// The pinned target while the playhead is still on its way there, the live clock otherwise.
    @MainActor
    var resumePosition: Double {
        if let pinned = seekAnchor.time ?? pendingSeekToTime { return pinned }
        return currentFileTime()
    }

    /// Swaps in a replacement item, pinning the position it has to resume at until
    /// `handleReadyToPlay` has seeked there. Pauses because `AVPlayer` keeps its rate across
    /// `replaceCurrentItem`: the new item would otherwise start at zero as soon as it turns ready.
    @MainActor
    func installItem(_ item: AVPlayerItem) {
        let target = pendingSeekToTime ?? player.getStartPosition()
        if target > Self.minResumePosition, !target.isNaN, !target.isInfinite {
            pendingSeekToTime = target
            seekAnchor.time = target
            avPlayer.pause()
        } else {
            pendingSeekToTime = nil
        }
        avPlayer.replaceCurrentItem(with: item)
    }

    /// Moves the playhead to `time` and waits for it to get there, pinning the position meanwhile.
    /// Sample accurate: an efficient seek landing a segment boundary away is the jump this avoids.
    /// Capped — a seek on an item replaced under it can go unanswered, and callers hold `isLoading`.
    @MainActor
    func seekAndWait(to time: Double, for item: AVPlayerItem, timeout: Double = 5) async {
        seekAnchor.time = time
        lastObservedTime = time
        if player.currentTime != time { player.currentTime = time }
        updateNowPlayingInfo(elapsed: time)
        let target = CMTime(seconds: time, preferredTimescale: 600)
        let landed: Bool = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let resumer = ResumeOnce(cont)
            Task { @MainActor in
                let finished = await avPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                resumer.resume(finished)
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if resumer.resume(false) {
                    Log.player.info("[AVPlayerView] resume seek to \(Int(time))s unanswered after \(Int(timeout))s")
                }
            }
        }
        Log.player.info("[AVPlayerView] resumed at \(Int(time))s (landed: \(landed))")
        guard avPlayer.currentItem === item else {
            Log.player.info("[AVPlayerView] resume seek outlived its item — the new one has its own pin")
            return
        }
        // a target past the seekable range is clamped: publish where it ended up, not where it went
        let actual = await Self.readCurrentTime(from: avPlayer)
        if landed, !actual.isNaN, !actual.isInfinite, abs(actual - time) > 1 {
            lastObservedTime = actual
            player.currentTime = actual
            updateNowPlayingInfo(elapsed: actual)
        }
        if pendingSeekToTime == time { pendingSeekToTime = nil }
        if seekAnchor.time == time { seekAnchor.time = nil }
    }

    /// Drops an outstanding resume reposition: a pin left behind freezes the reported position.
    @MainActor
    func clearPendingReposition() {
        pendingSeekToTime = nil
        seekAnchor.time = nil
    }

    /// Replaces the current item and awaits its first terminal status. Returns `true` on
    /// `.readyToPlay` (running success side-effects and installing the ongoing observers),
    /// `false` on `.failed`, timeout, or cancellation. This is the loop's per-stream primitive —
    /// the equivalent of SmartTubeIOS's `attemptURL` awaiting `readyToPlay` before reporting success.
    @MainActor
    func attemptItem(_ item: AVPlayerItem, videoId: String, timeout: Double = 18,
                     acceptCutShort: Bool = false) async -> Bool {
        guard player.video?.youtubeId == videoId, !Task.isCancelled else { return false }
        statusObserverTask?.cancel()
        setupSecondaryObservers(item: item, videoId: videoId)
        Log.player.info("[AVPlayerView] attemptItem replaceCurrentItem: \(videoId)")
        installItem(item)

        let played: Bool = await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let resumer = ResumeOnce(cont)
            let obsTask = Task { @MainActor in
                for await status in self.statusStream(for: item) {
                    if Task.isCancelled { resumer.resume(false); return }
                    switch status {
                    case .readyToPlay:
                        resumer.resume(true); return
                    case .failed:
                        Log.player.error("[AVPlayerView] attemptItem failed: \(videoId) — \(item.error?.localizedDescription ?? "unknown")")
                        resumer.resume(false); return
                    default:
                        continue
                    }
                }
                resumer.resume(false)
            }
            statusObserverTask = obsTask
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                if resumer.resume(false) {
                    Log.player.info("[AVPlayerView] attemptItem timed out (\(Int(timeout))s): \(videoId)")
                    obsTask.cancel()
                }
            }
        }

        guard played, player.video?.youtubeId == videoId, !Task.isCancelled else { return false }
        guard acceptCutShort || !isCutShort(item) else {
            Log.player.warning("[AVPlayerView] stream is cut short at \(Int(item.duration.seconds))s: \(videoId)")
            avPlayer.pause()
            return false
        }
        await handleReadyToPlay(item: item, videoId: videoId)
        startFailureObserver(item: item, videoId: videoId)
        return true
    }

    /// Long-lived observers that stay valid for the item's whole lifetime: presentation size
    /// (aspect ratio) and play-to-end.
    @MainActor
    func setupSecondaryObservers(item: AVPlayerItem, videoId: String) {
        presentationSizeObserver?.invalidate()
        presentationSizeObserver = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] _, change in
            guard let size = change.newValue, size.width > 0, size.height > 0 else { return }
            Task { @MainActor [weak self] in
                guard let self, player.video?.youtubeId == videoId else { return }
                player.handleAspectRatio(size.width / size.height)
            }
        }
        endObserverTask?.cancel()
        endObserverTask = Task {
            let notifications = NotificationCenter.default.notifications(
                named: AVPlayerItem.didPlayToEndTimeNotification,
                object: item
            )
            for await _ in notifications {
                guard !Task.isCancelled else { return }
                await MainActor.run { handlePlayedToEnd(item: item, videoId: videoId) }
            }
        }
    }

    /// Success side-effects, shared by `attemptItem` (loop) and `startObservingItem`
    /// (quality / language / prefetch paths).
    @MainActor
    func handleReadyToPlay(item: AVPlayerItem, videoId: String) async {
        Log.player.info("[AVPlayerView] AVPlayerItem readyToPlay: \(videoId)")
        await selectOriginalAudioTrack(for: item)
        // not ready until the playhead is back where the video was left off: everything below
        // hands the video over. Loops because a seek arriving meanwhile retargets the reposition.
        while let target = pendingSeekToTime {
            await seekAndWait(to: target, for: item)
            guard !Task.isCancelled, player.video?.youtubeId == videoId,
                  avPlayer.currentItem === item else { return }
        }
        Log.player.info("[AVPlayerView] clearing isLoading (readyToPlay): \(videoId)")
        handOverToPlayback(duration: isCutShort(item) ? nil : item.duration.seconds)
    }

    /// Post-success status observer: catches a mid-playback `.failed` (e.g. an expired/403
    /// segment) and routes it through the recovery policy.
    @MainActor
    func startFailureObserver(item: AVPlayerItem, videoId: String) {
        statusObserverTask?.cancel()
        statusObserverTask = Task { @MainActor in
            for await status in self.statusStream(for: item) {
                if Task.isCancelled { return }
                if status == .failed {
                    Log.player.error("[AVPlayerView] item failed during playback: \(videoId) — \(item.error?.localizedDescription ?? "unknown")")
                    handleItemFailure(item: item, videoId: videoId)
                    return
                }
            }
        }
    }

    /// Observer used by non-loop callers (quality switch, language switch, prefetch). Owns both
    /// the readyToPlay side-effects and failure recovery for items it didn't await inline.
    @MainActor
    func startObservingItem(_ item: AVPlayerItem, videoId: String) {
        Log.player.info("[AVPlayerView] startObservingItem: \(videoId)")
        setupSecondaryObservers(item: item, videoId: videoId)
        statusObserverTask?.cancel()
        statusObserverTask = Task { @MainActor in
            for await status in self.statusStream(for: item) {
                if Task.isCancelled { return }
                switch status {
                case .readyToPlay:
                    await handleReadyToPlay(item: item, videoId: videoId)
                case .failed:
                    Log.player.error("[AVPlayerView] AVPlayerItem failed: \(videoId) — \(item.error?.localizedDescription ?? "unknown")")
                    handleItemFailure(item: item, videoId: videoId)
                    return
                case .unknown:
                    continue
                @unknown default:
                    continue
                }
            }
        }
    }

    /// Classifies an item failure via `qualityRecoveryAction` and either re-fetches fresh
    /// streams (the exhaustive parallel retry) or surfaces the error. Mirrors SmartTubeIOS's
    /// `QualityRecoveryPolicy` wiring. Guarded by `hasRetriedPlayback` to avoid loops.
    @MainActor
    func handleItemFailure(item: AVPlayerItem, videoId: String) {
        // nothing to recover to: the enclosure URL is the only stream a podcast episode has
        guard player.video?.mediaUrl == nil else {
            player.isLoading = nil
            loadError = item.error
            clearPendingReposition()
            return
        }
        guard !hasRetriedPlayback else {
            Log.player.error("[AVPlayerView] retry already attempted, giving up: \(videoId)")
            failPlayback(item.error)
            return
        }
        let nsErr = (item.error as NSError?) ?? NSError(domain: "AVFoundationErrorDomain", code: 0)
        let action = qualityRecoveryAction(for: nsErr,
                                           quality: player.selectedVideoQuality,
                                           hasAppliedH264Cap: hasAppliedH264Cap)
        switch action {
        case .fail(let err):
            Log.player.error("[AVPlayerView] unrecoverable failure: \(videoId)")
            Signal.error("nativePlaybackFailed")
            failPlayback(err ?? item.error)
        case .revertToAuto:
            Log.player.info("[AVPlayerView] quality \(player.selectedVideoQuality)p failed — reverting to Auto and retrying: \(videoId)")
            player.reportVideoQuality(0)
            reExhaust(videoId: videoId)
        case .retry403Recovery:
            Log.player.info("[AVPlayerView] HTTP 403 — re-fetching fresh streams: \(videoId)")
            reExhaust(videoId: videoId)
        case .retryWithH264Cap:
            Log.player.info("[AVPlayerView] H.264 decode error — retrying (H.264/avc1 preferred): \(videoId)")
            hasAppliedH264Cap = true
            reExhaust(videoId: videoId)
        }
    }

    @MainActor
    private func reExhaust(videoId: String) {
        hasRetriedPlayback = true
        player.isLoading = Date()
        loadTask?.cancel()
        loadTask = Task { await self.exhaustiveRetry(videoId: videoId) }
    }

    // MARK: - Observation

    func statusStream(for item: AVPlayerItem) -> AsyncStream<AVPlayerItem.Status> {
        AsyncStream { continuation in
            let token = item.observe(\.status, options: [.initial, .new]) { _, _ in
                continuation.yield(item.status)
            }
            continuation.onTermination = { _ in token.invalidate() }
        }
    }

    // MARK: - Helpers

    /// Picks the UA matching the URL's signing client (the `c=` query param), so the CDN accepts adaptive/muxed
    /// segment requests.
    nonisolated static func userAgent(forStreamURL url: URL) -> String {
        let client = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "c" })?.value?.uppercased() ?? ""
        switch client {
        case "ANDROID_VR":          return InnerTubeClients.AndroidVR.userAgent
        case "ANDROID":             return InnerTubeClients.Android.userAgent
        case "MWEB":                return InnerTubeClients.MWEB.userAgent
        case "WEB", "WEB_CREATOR":  return InnerTubeClients.Web.userAgent
        case "TVHTML5":             return InnerTubeClients.TV.userAgent
        default:                    return InnerTubeClients.iOS.userAgent
        }
    }

    @MainActor
    func applyAspectRatioFromFormats(_ info: PlayerInfo) {
        guard let fmt = info.formats.first(where: { $0.mimeType.hasPrefix("video/") && $0.width > 0 && $0.height > 0 }) else { return }
        player.handleAspectRatio(Double(fmt.width) / Double(fmt.height))
    }

    // MARK: - Playback sync

    /// Assigning `rate` starts playback on whatever is buffered, overriding `automaticallyWaitsToMinimizeStalling`; a
    /// progressive podcast enclosure then plays for a few seconds, runs dry and goes quiet.
    @MainActor
    func startAtCurrentSpeed() {
        let speed = isNearLiveEdge ? min(player.playbackSpeed, 1) : player.playbackSpeed
        let rate = Float(speed)
        if avPlayer.automaticallyWaitsToMinimizeStalling {
            // `defaultRate` also changes the rate of playback already running
            avPlayer.defaultRate = rate
            avPlayer.play()
        } else {
            avPlayer.rate = rate
        }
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
        guard let video = player.video, let mediaUrl = video.mediaUrl,
              avPlayer.currentItem != nil || isUsingPodcastEngine else {
            return
        }
        let videoId = video.youtubeId
        let url = PodcastDownloadStore.playbackUrl(for: video) ?? mediaUrl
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

    /// Turns a loaded player into a playing one, whichever engine loaded it.
    @MainActor
    func handOverToPlayback(elapsed: Double? = nil, duration: Double?) {
        AVPlayerPrefetchManager.shared.resumeAfterBotCheck()
        player.isLoading = nil
        loadError = nil
        withAnimation { player.unstarted = false }
        player.handleAutoStart(nil)
        syncPlayPause(persistTime: false)
        updateNowPlayingInfo(elapsed: elapsed)
        if let duration, !duration.isNaN, !duration.isInfinite, duration > 0, let video = player.video {
            VideoService.updateDurationAndChapters(video, duration: duration)
        }
        player.handleChapterRefresh()
    }

    // MARK: - Time

    /// The playhead, in the episode's time.
    @MainActor
    func currentFileTime() -> Double {
        isUsingPodcastEngine ? podcastEngine.currentTime : avPlayer.currentTime().seconds
    }

    @MainActor
    var isRendering: Bool {
        isUsingPodcastEngine ? podcastEngine.isPlaying : avPlayer.timeControlStatus == .playing
    }

    @MainActor
    func syncPlayPause(persistTime: Bool = true) {
        if player.isPlaying {
            // `handleReadyToPlay` starts playback once the reposition has landed
            guard pendingSeekToTime == nil else { return }
            // until the new item is installed the player still holds the previous video, and
            // starting here would resume that behind the one being loaded
            guard player.isLoading == nil, isOnCurrentVideo else { return }
            PlayerAudioSession.activate()
            if isUsingPodcastEngine {
                podcastEngine.play(rate: player.playbackSpeed)
            } else {
                startAtCurrentSpeed()
            }
        } else {
            avPlayer.pause()
            podcastEngine.pause()
            if persistTime {
                persistPlaybackPosition()
            }
        }
    }

    /// Reads the player clock off the main thread: `AVPlayer.currentTime()` blocks for tens of
    /// milliseconds right after a rate change, which would stall the pause the user just asked for.
    @MainActor
    private func persistPlaybackPosition() {
        // a pause mid-reposition would write the position being left behind over `elapsedSeconds`
        let pinned = seekAnchor.time ?? pendingSeekToTime
        guard let videoId = loadedVideoId else { return }
        if let time = pinned ?? (isUsingPodcastEngine ? podcastEngine.currentTime : nil) {
            persist(position: time, videoId: videoId)
            return
        }
        let avp = avPlayer
        Task { @MainActor [weak self] in
            let raw = await Self.readCurrentTime(from: avp)
            self?.persist(position: raw, videoId: videoId)
        }
    }

    @MainActor
    private func persist(position time: Double, videoId: String) {
        guard !time.isNaN, !time.isInfinite, videoId == loadedVideoId else { return }
        lastObservedTime = time
        player.updateElapsedTime(time, videoId: videoId)
        StatsService.shared.handleVideoTimeUpdate(videoId: videoId, time: time, isPause: true)
        updateNowPlayingInfo(elapsed: time)
    }

    private nonisolated static func readCurrentTime(from avPlayer: AVPlayer) async -> Double {
        await Task.detached(priority: .utility) { avPlayer.currentTime().seconds }.value
    }
}

/// Guards a `CheckedContinuation` so the readyToPlay/failed observer and the timeout race to
/// resume it exactly once. Both resume on the main actor, so a plain flag suffices.
@MainActor
private final class ResumeOnce {
    private var cont: CheckedContinuation<Bool, Never>?
    init(_ cont: CheckedContinuation<Bool, Never>) { self.cont = cont }

    /// Resumes the continuation. Returns `true` if this call actually resumed it (i.e. it won
    /// the race), `false` if it had already been resumed.
    @discardableResult
    func resume(_ value: Bool) -> Bool {
        guard let cont else { return false }
        self.cont = nil
        cont.resume(returning: value)
        return true
    }
}
