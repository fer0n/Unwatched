//
//  SponsorBlockAPI.swift
//  Unwatched
//

import Foundation
import OSLog
import UnwatchedShared

struct SponsorBlockAPI {
    static let baseUrl = "https://sponsor.ajay.app/api/"

    static func skipSegments(
        for videoID: String,
        categories: [ChapterCategory]
    ) async throws -> [SponsorBlockSegmentModel] {
        let names = categories.compactMap(\.apiName)
        guard !names.isEmpty else {
            throw SponsorBlockError.noCategories
        }
        let segmentsQuery = "&categories=[" + names.map { "\"\($0)\"" }.joined(separator: ",") + "]"

        // chapter segments are only returned when the chapter action type is requested explicitly
        let actionTypeQuery = categories.contains(.chapter) ? #"&actionTypes=["chapter","skip"]"# : ""
        let urlString = baseUrl + "skipSegments?videoID=\(videoID)" + segmentsQuery + actionTypeQuery
        guard let url = URL(string: urlString) else {
            throw SponsorBlockError.noValidUrl
        }

        let (data, response) = try await URLSession.app.data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, status == 429 || status >= 500 {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        Log.chapters.info("skipSegments url: \(urlString)")
        if let result = try? decoder.decode([SponsorBlockSegmentModel].self, from: data) {
            return result
        } else {
            let jsonString = String(decoding: data, as: UTF8.self)
            throw SponsorBlockError.httpRequestFailed(jsonString)
        }
    }

    static func getChapters(from segments: [SponsorBlockSegmentModel]) -> [SendableChapter] {
        var result = [SendableChapter]()
        for segment in segments {
            guard let startTime = segment.segment.first else {
                Log.chapters.warning("Start time for sponsored segment could not be found")
                continue
            }
            let endTime = segment.segment.last

            let category = ChapterCategory.parse(segment.category)

            let chapter = SendableChapter(
                title: category == .chapter ? segment.description : nil,
                startTime: startTime,
                endTime: endTime,
                category: category
            )
            result.append(chapter)
        }
        return result
    }
}

struct SponsorBlockSegmentModel: Codable {
    var category: String
    var actionType: String
    var segment: [Double]
    var UUID: String
    var videoDuration: Double
    var locked: Int
    var votes: Int
    var description: String
}

enum SponsorBlockError: Error {
    case httpRequestFailed(String)
    case noValidUrl
    case noCategories
}
