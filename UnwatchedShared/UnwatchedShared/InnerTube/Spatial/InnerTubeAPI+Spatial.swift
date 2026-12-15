//
//  InnerTubeAPI+Spatial.swift
//  UnwatchedShared
//

import Foundation

extension InnerTubeAPI {
    /// The VISIONOS player response as YouTube sent it, for the visionOS 3D player
    /// (`UnwatchedStereoCore`). `PlayerInfo` drops what 3D needs: `stereoLayout`, `projectionType`
    /// and the formats' init and index ranges.
    ///
    /// The same request as `fetchPlayerInfoVisionOS`, kept out of `Core/` so that file stays as
    /// upstream has it. The data holds stream URLs that expire after hours: never log it.
    ///
    /// The visitor ID from the watch page holds for other videos too: the page (about 2 MB) is
    /// loaded once, and again when YouTube turns the request down and `mayRenewSession` allows it.
    public func fetchRawPlayerResponseVisionOS(
        videoId: String, mayRenewSession: Bool
    ) async throws -> (data: Data, renewedSession: Bool) {
        let hadSession = visitorData != nil
        if !hadSession {
            await seedVisionOSSession(videoId: videoId)
        }
        var response = try await requestVisionOSPlayer(videoId: videoId)
        let renews = hadSession && mayRenewSession && Self.playabilityStatus(of: response) != "OK"
        if renews {
            await seedVisionOSSession(videoId: videoId)
            response = try await requestVisionOSPlayer(videoId: videoId)
        }
        return (try JSONSerialization.data(withJSONObject: response), renews)
    }

    /// Forgets the visitor ID: the next request loads the watch page for a new one. For when the
    /// streams of a response are refused (403), which a visitor ID can bring with it.
    public func resetVisionOSSession() {
        visitorData = nil
    }

    private func requestVisionOSPlayer(videoId: String) async throws -> [String: Any] {
        try Task.checkCancellation()
        var clientFields = (visionOSClientContext["client"] as? [String: Any]) ?? [:]
        if let visitorData { clientFields["visitorData"] = visitorData }
        var body = makeBody(client: ["client": clientFields])
        body["videoId"] = videoId
        body["racyCheckOk"] = true
        body["contentCheckOk"] = true
        body["playbackContext"] = [
            "contentPlaybackContext": ["html5Preference": "HTML5_PREF_WANTS"]
        ]
        let response = try await postVisionOS(body: body)
        try Task.checkCancellation()
        return response
    }

    private static func playabilityStatus(of response: [String: Any]) -> String? {
        (response["playabilityStatus"] as? [String: Any])?["status"] as? String
    }
}
