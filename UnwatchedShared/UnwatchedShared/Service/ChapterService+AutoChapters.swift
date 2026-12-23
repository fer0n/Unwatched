//
//  ChapterService+AutoChapters.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

extension ChapterService {
    private static let autoChaptersApi = InnerTubeAPI()

    @MainActor
    private static var runningAutoChapterFetches = [String: Task<Bool, Never>]()

    @MainActor
    private static var idsWithoutAutoChapters = Set<String>()

    /// Caches the chapters YouTube generated for a video that has none of its own; `true` if any were found.
    @MainActor
    public static func fetchAutoChapters(for video: Video) async -> Bool {
        let youtubeId = video.youtubeId
        guard !video.isPodcast,
              video.isYtShort != true,
              video.ownChapterData.isEmpty,
              !idsWithoutAutoChapters.contains(youtubeId) else {
            return false
        }
        if let running = runningAutoChapterFetches[youtubeId] {
            return await running.value
        }
        let task = Task { @MainActor in
            defer { runningAutoChapterFetches[youtubeId] = nil }
            do {
                let chapters = try await autoChaptersApi.fetchAutoChapters(videoId: youtubeId)
                guard chapters.count > 1 else {
                    idsWithoutAutoChapters.insert(youtubeId)
                    return false
                }
                cacheAutoChapters(chapters, youtubeId: youtubeId)
                return true
            } catch {
                Log.chapters.warning("fetchAutoChapters: \(youtubeId) failed: \(error)")
                return false
            }
        }
        runningAutoChapterFetches[youtubeId] = task
        return await task.value
    }

    // MARK: - cache

    static func autoChapters(youtubeId: String, duration: Double?) -> [SendableChapter] {
        let key = autoChaptersKey(youtubeId)
        let chapters: [SendableChapter]
        if let cached = derivedChapterCache[key] {
            chapters = cached.chapters
        } else {
            chapters = loadCached(key: key, videoId: youtubeId, hash: autoSourceHash) ?? []
            // memoized when empty too
            derivedChapterCache[key] = DerivedChapters(
                source: nil, duration: nil, chapters: chapters, isFetched: true
            )
        }
        return chapters.isEmpty ? [] : completingTimeline(chapters, videoDuration: duration)
    }

    public static func cacheAutoChapters(_ chapters: [SendableChapter], youtubeId: String) {
        cacheFetched(chapters, key: autoChaptersKey(youtubeId), videoId: youtubeId, hash: autoSourceHash)
    }

    /// Apart from the video's own entry, which holds what its description was parsed into.
    public static func autoChaptersKey(_ youtubeId: String) -> String { "auto-\(youtubeId)" }

    private static var autoSourceHash: String { "auto1" }
}
