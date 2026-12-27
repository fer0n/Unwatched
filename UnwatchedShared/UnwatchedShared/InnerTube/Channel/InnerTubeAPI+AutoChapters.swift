//
//  InnerTubeAPI+AutoChapters.swift
//  UnwatchedShared
//

import Foundation

extension InnerTubeAPI {
    /// The generated chapters and the stats come in the same response.
    public func fetchWatchPage(videoId: String) async throws -> (chapters: [SendableChapter], stats: VideoStats) {
        var body = makeBody(client: webClientContext)
        body["videoId"] = videoId
        let data = try await post(endpoint: "next", body: body)
        let chapters = Self.parseAutoChapters(from: data)
        Log.innerTube.notice("auto chapters \(videoId) → \(chapters.count)")
        return (chapters, Self.parseVideoStats(from: data))
    }

    /// `DESCRIPTION_CHAPTERS` are left to the description parser.
    public static func parseAutoChapters(from json: [String: Any]) -> [SendableChapter] {
        let path = [
            "playerOverlays", "playerOverlayRenderer", "decoratedPlayerBarRenderer",
            "decoratedPlayerBarRenderer", "playerBar", "multiMarkersPlayerBarRenderer"
        ]
        var node: [String: Any]? = json
        for key in path {
            node = node?[key] as? [String: Any]
        }
        let markers = node?["markersMap"] as? [[String: Any]] ?? []
        let value = markers.first { $0["key"] as? String == "AUTO_CHAPTERS" }?["value"] as? [String: Any]

        return (value?["chapters"] as? [[String: Any]] ?? []).compactMap { item in
            guard let renderer = item["chapterRenderer"] as? [String: Any],
                  let millis = renderer["timeRangeStartMillis"] as? Double,
                  let title = (renderer["title"] as? [String: Any])?["simpleText"] as? String else {
                return nil
            }
            return SendableChapter(title: title, startTime: millis / 1000)
        }
    }
}
