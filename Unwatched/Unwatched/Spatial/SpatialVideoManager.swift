//
//  SpatialVideoManager.swift
//  Unwatched
//

#if os(visionOS)
import Foundation
import OSLog
import UnwatchedShared
import UnwatchedSpatial

/// Decides whether a video plays in 3D: it has to be 3D (frame-packed, VR180 or 360°), 3D has to
/// be on in the settings, and it must not have been switched to 2D (by hand, or because 3D failed).
///
/// Whether a video is 3D is only known from its raw VISIONOS player response, which this fetches
/// when the video comes up. Until it's back the regular player loads; if the video is 3D, the 3D
/// player takes over at the same position.
@MainActor
@Observable
final class SpatialVideoManager {
    static let shared = SpatialVideoManager()

    /// Off: 3D videos play flat, like every other video.
    var prefers3D: Bool {
        get { storedPrefers3D }
        set {
            guard newValue != storedPrefers3D else { return }
            let current = PlayerManager.shared.video?.youtubeId
            handOver(current, playing3D: newValue && offers3D(current) && !isFlat(current)) {
                storedPrefers3D = newValue
            }
            UserDefaults.standard.set(newValue, forKey: Const.spatialVideo3D)
        }
    }
    private var storedPrefers3D: Bool

    private var availabilities: [String: SpatialAvailability] = [:]
    /// Switched to 2D by hand or after a failure, until the app quits.
    private var flatVideos: Set<String> = []

    /// Responses are kept for the 3D player, which would otherwise fetch the same one again. Their
    /// stream URLs expire after hours.
    @ObservationIgnored private var responses: [String: (data: Data, fetchedAt: Date)] = [:]
    @ObservationIgnored private var probes: [String: Task<Data?, Never>] = [:]
    @ObservationIgnored private let api = InnerTubeAPI()

    @ObservationIgnored private var lastSessionRenewal: Date?

    private static let responseLifetime: TimeInterval = 60 * 60
    private static let sessionRenewalInterval: TimeInterval = 5 * 60
    private static let keptResponses = 4

    private init() {
        storedPrefers3D = UserDefaults.standard.object(forKey: Const.spatialVideo3D) as? Bool ?? true
    }

    /// The video offers 3D, whether or not it plays in 3D right now.
    func offers3D(_ videoId: String?) -> Bool {
        availability(videoId).map { $0 != .none } ?? false
    }

    /// Flat 3D or a projection (VR180, 360°); nil while not known.
    func availability(_ videoId: String?) -> SpatialAvailability? {
        videoId.flatMap { availabilities[$0] }
    }

    func plays3D(_ videoId: String?) -> Bool {
        wants3D(videoId) && !PlayerManager.shared.audioMode
    }

    /// Whether it plays in 3D unless the player type is Audio.
    func wants3D(_ videoId: String?) -> Bool {
        prefers3D && offers3D(videoId) && !isFlat(videoId)
    }

    func show2D(_ videoId: String) {
        handOver(videoId, playing3D: false) { flatVideos.insert(videoId) }
    }

    func show3D(_ videoId: String) {
        handOver(videoId, playing3D: prefers3D && offers3D(videoId)) { flatVideos.remove(videoId) }
    }

    /// 3D playback didn't work out; the regular player takes the video back.
    func playbackFailed(_ videoId: String, reason: String) {
        Log.player.warning("spatial: \(videoId) falls back to 2D: \(reason)")
        handOver(videoId, playing3D: false) { flatVideos.insert(videoId) }
    }

    private func isFlat(_ videoId: String?) -> Bool {
        videoId.map { flatVideos.contains($0) } ?? false
    }

    /// Changes which player plays the current video, so that the incoming one picks up where the
    /// outgoing one was and plays on if it was playing: it loads the video afresh and starts only
    /// when told to (`PlayerManager.handleHotSwap`).
    /// - Parameter playing3D: whether the video wants 3D after `change`; `audioMode` still rules it out.
    func handOver(_ videoId: String?, playing3D: Bool, audioMode: Bool = PlayerManager.shared.audioMode,
                  _ change: () -> Void) {
        let player = PlayerManager.shared
        // another video, or the same player either way
        guard let videoId, player.video?.youtubeId == videoId, plays3D(videoId) != (playing3D && !audioMode) else {
            change()
            return
        }
        // still loading: the incoming player inherits the start as it stands
        guard player.isLoading == nil else {
            change()
            return
        }
        // the engine's own clock, before it goes; `currentTime` lags while playing
        let position = player.precisePosition?()
        player.handleHotSwap()
        if let position {
            player.updateElapsedTime(position, videoId: videoId)
        }
        // the incoming player's view loads it once it's up
        change()
    }

    /// Finds out whether a video is 3D, once per video.
    func probe(_ videoId: String) {
        guard prefers3D, availabilities[videoId] == nil, probes[videoId] == nil else { return }
        probes[videoId] = Task { await fetch(videoId) }
    }

    /// The response the 3D player plays from: the probe's while it's fresh, otherwise a new one.
    func response(for videoId: String) async throws -> Data {
        if let cached = responses[videoId], -cached.fetchedAt.timeIntervalSinceNow < Self.responseLifetime {
            return cached.data
        }
        if let probe = probes[videoId], let data = await probe.value {
            return data
        }
        let data = try await fetchResponse(videoId)
        keep(data, for: videoId)
        return data
    }

    /// googlevideo.com refused the streams: the next response comes with a new visitor ID.
    func renewStreams(_ videoId: String) async {
        responses[videoId] = nil
        await api.resetVisionOSSession()
    }

    private func fetch(_ videoId: String) async -> Data? {
        defer { probes[videoId] = nil }
        do {
            let data = try await fetchResponse(videoId)
            let found = try await Task.detached { try SpatialAvailability(response: data, videoID: videoId) }.value
            if found != .none {
                Log.player.info("spatial: \(videoId) is 3D (\(String(describing: found)))")
                keep(data, for: videoId)
                // the regular player may already be playing it
                handOver(videoId, playing3D: prefers3D && !isFlat(videoId)) { availabilities[videoId] = found }
            } else {
                availabilities[videoId] = found
            }
            return data
        } catch {
            // not knowing means flat; the next time the video comes up asks again
            Log.player.info("spatial: probe for \(videoId) failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// Unplayable videos (age-gated, members-only, upcoming) are refused for good reasons too, so a
    /// refusal renews the session at most every few minutes.
    private func fetchResponse(_ videoId: String) async throws -> Data {
        let mayRenew = lastSessionRenewal.map { -$0.timeIntervalSinceNow > Self.sessionRenewalInterval } ?? true
        let result = try await api.fetchRawPlayerResponseVisionOS(videoId: videoId, mayRenewSession: mayRenew)
        if result.renewedSession { lastSessionRenewal = Date() }
        return result.data
    }

    private func keep(_ data: Data, for videoId: String) {
        responses[videoId] = (data, Date())
        guard responses.count > Self.keptResponses,
              let oldest = responses.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key else { return }
        responses[oldest] = nil
    }
}
#endif
