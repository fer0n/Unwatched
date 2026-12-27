//
//  VideoStatsService.swift
//  UnwatchedShared
//

import Foundation

@MainActor
public enum VideoStatsService {
    typealias WatchPage = (chapters: [SendableChapter], stats: VideoStats)

    private static let api = InnerTubeAPI()
    private static let lifetime: TimeInterval = 10 * 60
    private static var pageLoads = [String: Task<WatchPage, Error>]()
    private static var cache = [String: (stats: VideoStats, date: Date)]()

    public static func stats(for youtubeId: String) async throws -> VideoStats {
        if let cached = cachedStats(for: youtubeId) { return cached }
        return try await watchPage(for: youtubeId).stats
    }

    /// Chapters and stats are often asked for at the same time.
    static func watchPage(for youtubeId: String) async throws -> WatchPage {
        if let running = pageLoads[youtubeId] { return try await running.value }
        let task = Task {
            defer { pageLoads[youtubeId] = nil }
            let page = try await api.fetchWatchPage(videoId: youtubeId)
            store(page.stats, for: youtubeId)
            return page
        }
        pageLoads[youtubeId] = task
        return try await task.value
    }

    public static func cachedStats(for youtubeId: String) -> VideoStats? {
        guard let cached = cache[youtubeId], Date.now.timeIntervalSince(cached.date) < lifetime else { return nil }
        return cached.stats
    }

    private static func store(_ stats: VideoStats, for youtubeId: String) {
        cache = cache.filter { Date.now.timeIntervalSince($0.value.date) < lifetime }
        cache[youtubeId] = (stats, .now)
    }

    public static func comments(token: String) async throws -> VideoCommentPage {
        try await api.fetchComments(token: token)
    }
}
