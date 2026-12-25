//
//  WatchStreamResolver.swift
//  UnwatchedWatch
//

import Foundation
import UnwatchedShared

/// Turns a queued video into a URL the watch can stream audio from.
///
/// Podcast episodes carry their own media URL and need no lookup at all — or, with downloads
/// switched on, the file on disk. YouTube videos go through
/// the shared InnerTube client, exactly as tvOS does and for the same reason: the web clients want a
/// browser session (visitor data, a signature timestamp, a proof-of-origin token minted by YouTube's
/// own JavaScript) that a device with no WKWebView cannot produce.
///
/// Adaptive audio-only URLs go last: they refuse requests without a closed byte range, which
/// AVFoundation doesn't send.
enum WatchStreamResolver {
    /// One instance for the app: it holds the session, the visitor data and a network-path monitor
    /// that resets it, all of which are worth keeping across videos.
    private static let api = InnerTubeAPI()

    /// Playable URLs for a video, best first. A downloaded episode leads, with its enclosure behind it,
    /// so a truncated file falls back to the stream.
    static func streamCandidates(for video: Video) async throws -> [URL] {
        if let mediaUrl = video.mediaUrl {
            if let downloaded = PodcastDownloadStore.playbackUrl(for: video) {
                return [downloaded, mediaUrl]
            }
            return [mediaUrl]
        }
        return try await youtubeCandidates(for: video.youtubeId)
    }

    static func youtubeCandidates(for youtubeId: String) async throws -> [URL] {
        let attempts: [(client: String, fetch: () async throws -> PlayerInfo)] = [
            ("VisionOS", { try await api.fetchPlayerInfoVisionOS(videoId: youtubeId) }),
            ("iOS", { try await api.fetchPlayerInfo(videoId: youtubeId) }),
            ("Android", { try await api.fetchPlayerInfoAndroid(videoId: youtubeId) }),
            ("Android VR", { try await api.fetchPlayerInfoAndroidVR(videoId: youtubeId) })
        ]

        var errors: [WatchPlaybackError] = []
        var muxed: [URL] = []
        var audioOnly: [URL] = []

        for attempt in attempts {
            do {
                let info = try await attempt.fetch()
                if let master = info.hlsURL, let audio = try await audioPlaylist(of: master) {
                    Log.player.info("\(attempt.client) client: HLS audio for \(youtubeId)")
                    return [audio, master]
                }
                if let url = info.preferredStreamURL { muxed.append(url) }
                if let url = info.bestAdaptiveAudioURL { audioOnly.append(url) }
                Log.player.info(
                    "\(attempt.client) client: \(info.preferredStreamURL == nil ? 0 : 1) muxed, "
                        + "\(info.bestAdaptiveAudioURL == nil ? 0 : 1) audio-only for \(youtubeId)"
                )
                // The muxed file is the one that actually plays, so stop as soon as one turns up
                // rather than paying for the remaining clients' round trips.
                if !muxed.isEmpty { break }
            } catch {
                Log.player.info("\(attempt.client) client failed for \(youtubeId): \(error.localizedDescription)")
                errors.append(WatchPlaybackError(error))
            }
        }

        let candidates = muxed + audioOnly
        if !candidates.isEmpty {
            return candidates
        }
        throw errors.first { !$0.isGeneric } ?? .noStream
    }

    private static func audioPlaylist(of master: URL) async throws -> URL? {
        let probe = NetworkCostProbe()
        let (data, response) = try await URLSession.app.data(from: master, delegate: probe)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let quality = WatchAudioQuality.preferred(isMetered: probe.isMetered)
        Log.player.info("audio quality: \(quality.rawValue), metered: \(probe.isMetered)")
        return hlsAudioPlaylistURL(in: String(decoding: data, as: UTF8.self), lowBitrate: quality == .low)
    }
}

/// The failures worth telling a listener about. `APIError`'s own messages are English-only, and on a
/// watch most of its cases come to the same thing: this won't play here.
enum WatchPlaybackError: LocalizedError {
    case signInRequired
    case unavailable(String)
    case noStream

    init(_ error: Error) {
        switch error as? APIError {
        case .signInRequired, .ageRestricted:
            self = .signInRequired
        case .unavailable(let reason), .removed(let reason), .ipBlocked(let reason),
             .botCheck(let reason):
            self = .unavailable(reason)
        default:
            self = .noStream
        }
    }

    var isGeneric: Bool {
        if case .noStream = self { return true }
        return false
    }

    var errorDescription: String? {
        switch self {
        case .signInRequired: String(localized: "watchVideoRequiresSignIn")
        case .unavailable(let reason): reason
        case .noStream: String(localized: "watchVideoNoStream")
        }
    }
}
