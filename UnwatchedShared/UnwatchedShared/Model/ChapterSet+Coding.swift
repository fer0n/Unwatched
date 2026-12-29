//
//  ChapterSet+Coding.swift
//  UnwatchedShared
//

import Foundation
import OSLog

extension ChapterSet {
    private struct Item: Codable {
        let title: String?
        let start: Double
        let end: Double?
        let duration: Double?
        let isOff: Bool?
        let category: Int?
        let link: URL?
        let image: URL?
        let order: Int?

        enum CodingKeys: String, CodingKey {
            case title = "t", start = "s", end = "e", duration = "d", isOff = "x"
            case category = "c", link = "l", image = "i", order = "o"
        }

        init(_ chapter: SendableChapter) {
            title = chapter.title
            start = chapter.startTime
            end = chapter.endTime
            duration = chapter.duration
            isOff = chapter.isActive ? nil : true
            category = chapter.category?.rawValue
            link = chapter.link
            image = chapter.imageUrl
            order = chapter.order
        }

        func chapter(youtubeId: String) -> SendableChapter {
            SendableChapter(
                title: title,
                startTime: start,
                endTime: end,
                duration: duration,
                isActive: isOff != true,
                category: category.flatMap { ChapterCategory(rawValue: $0) },
                link: link,
                imageUrl: image,
                videoId: youtubeId,
                order: order
            )
        }
    }

    static func data(_ chapters: [SendableChapter]) -> Data? {
        guard !chapters.isEmpty else { return nil }
        return PackedCoding.encode(chapters.sorted { $0.startTime < $1.startTime }.map(Item.init))
    }

    /// Read inside view bodies, several times per scrub tick.
    private static let decoded: NSCache<NSString, CachedList> = {
        let cache = NSCache<NSString, CachedList>()
        cache.countLimit = 200
        return cache
    }()

    private final class CachedList: Sendable {
        let data: Data
        let chapters: [SendableChapter]?

        init(data: Data, chapters: [SendableChapter]?) {
            self.data = data
            self.chapters = chapters
        }
    }

    /// `nil` if it can't be read.
    static func chapters(_ data: Data?, youtubeId: String) -> [SendableChapter]? {
        guard let data else { return [] }
        let key = "\(youtubeId)-\(data.count)-\(data.hashValue)" as NSString
        if let cached = decoded.object(forKey: key), cached.data == data {
            return cached.chapters
        }
        let chapters = PackedCoding.decode([Item].self, from: data)?.map { $0.chapter(youtubeId: youtubeId) }
        if chapters == nil {
            Log.chapters.error("ChapterSet: couldn't decode the chapters of \(youtubeId)")
        }
        decoded.setObject(CachedList(data: data, chapters: chapters), forKey: key)
        return chapters
    }
}
