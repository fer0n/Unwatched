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
    public func fetchRawPlayerResponseVisionOS(videoId: String) async throws -> Data {
        await seedVisionOSSession(videoId: videoId)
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
        return try JSONSerialization.data(withJSONObject: response)
    }
}
