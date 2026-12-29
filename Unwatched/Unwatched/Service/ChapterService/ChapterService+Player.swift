//
//  ChapterService+Player.swift
//  Unwatched
//
//  Chapter-service methods that touch the player/UI layer, kept in the main app target.
//  The rest of ChapterService lives in UnwatchedShared so the Share Extension can use it too.
//

import Foundation
import SwiftData
import SwiftUI
import UnwatchedShared

extension ChapterService {
    static func updateDuration(
        _ video: Video,
        duration: Double
    ) {
        guard let context = video.modelContext else {
            Log.chapters.warning("updateDuration: video has no context")
            return
        }

        video.connectedChapterSet()
        var own = video.storedChapters
        if let last = own.indices.max(by: { own[$0].startTime < own[$1].startTime }),
           own[last].endTime == nil, duration > own[last].startTime {
            own[last].endTime = duration
            own[last].duration = duration - own[last].startTime
            video.storeChapters(own: own)
        }

        var merged = video.storedMergedChapters
        if fillOutEmptyEndTimes(chapters: &merged, duration: duration) {
            video.storeChapters(merged: merged)
        }

        try? context.save()
    }

    /// Merges segments that didn't come from SponsorBlock — what the `mergeChapters` shortcut hands over, and
    /// the only way a podcast episode gets sponsor segments at all — the same way SponsorBlock's own are merged.
    ///
    /// The video's own chapters are left as they are; the result is stored as its merged chapters, so running this
    /// again replaces the previous segments instead of splitting the chapters a second time.
    @MainActor
    @discardableResult
    static func mergeSegments(_ segments: [SendableChapter], into video: Video) -> Bool {
        guard let context = video.modelContext else {
            Log.chapters.warning("mergeSegments: video has no context")
            return false
        }

        let cleanedSegments = cleanExternalChapters(segments)
        guard !cleanedSegments.isEmpty else {
            return false
        }

        let videoChapters = video.ownChapterData
        Log.chapters.info("mergeSegments, old: \(videoChapters)")

        var newChapters = videoChapters.isEmpty
            ? generateChapters(from: cleanedSegments, videoDuration: video.duration)
            : mergeSponsorSegments(videoChapters, sponsorSegments: cleanedSegments, duration: video.duration)
        skipSponsorBlockSegments(in: &newChapters, settings: video.sponsorBlockSettings)
        Log.chapters.info("mergeSegments, new: \(newChapters)")

        updateIfNeeded(newChapters, video, isEdit: true)
        try? context.save()
        notifyPlayer(of: video)
        return true
    }

    @MainActor
    static func insertChapters(_ chapters: [SendableChapter], for video: Video) {
        guard let context = video.modelContext else {
            Log.chapters.warning("insertChapters: video has no context")
            return
        }
        var chapters = chapters
        skipSponsorBlockSegments(in: &chapters, settings: video.sponsorBlockSettings)
        if reconcileChapters(chapters, for: video, isEdit: true).hasChanges {
            CleanupService.deleteMergedChapters(from: video)
            // stored ones now describe this video; a derived copy alongside them would only drift
            invalidateDerivedChapters(youtubeId: video.youtubeId)
        }
        // these are different chapters, so whatever slots the old ones were dragged into mean nothing
        clearChapterOrder(of: video)
        try? context.save()

        notifyPlayer(of: video, refresh: true)
    }

    /// Hands the player a video it is already showing, so an edit to its chapters reaches playback.
    @MainActor
    private static func notifyPlayer(of video: Video, refresh: Bool = false) {
        guard isInPlayer(video) else {
            return
        }
        if refresh {
            PlayerManager.shared.video = video
            PlayerManager.shared.handleChapterRefresh(forceRefresh: true)
        } else {
            PlayerManager.shared.handleChapterChange()
        }
        // the page seeks by the chapters it was handed, so an edit has to reach it too
        PlayerManager.shared.backend.setChapterMarkers(force: false)
    }

    @MainActor
    private static func isInPlayer(_ video: Video) -> Bool {
        video.youtubeId == PlayerManager.shared.video?.youtubeId
    }

    private static func clearChapterOrder(of video: Video) {
        func withoutOrder(_ chapters: [SendableChapter]) -> [SendableChapter]? {
            guard chapters.contains(where: { $0.order != nil }) else { return nil }
            return chapters.map {
                var chapter = $0
                chapter.order = nil
                return chapter
            }
        }
        video.connectedChapterSet()
        let own = withoutOrder(video.storedChapters)
        let merged = withoutOrder(video.storedMergedChapters)
        if own != nil || merged != nil {
            video.storeChapters(own: own, merged: merged, isEdit: true)
        }
    }

    @MainActor
    static func loadPodcastChapters(for video: Video) {
        let videoId = video.persistentModelID
        Task {
            guard await fetchPodcastChapters(for: video),
                  let video: Video = DataProvider.mainContext.existingModel(for: videoId) else {
                return
            }
            // the cache publishes nothing of its own, and neither does the player
            withAnimation { video.chaptersDidChange() }
            notifyPlayer(of: video, refresh: true)
        }
    }

    @MainActor
    static func loadAutoChapters(for video: Video) async {
        let context = video.modelContext
        let videoId = video.persistentModelID
        guard await fetchAutoChapters(for: video),
              let video: Video = context?.existingModel(for: videoId) else {
            return
        }
        withAnimation {
            let merged = video.storedMergedChapters
            if let chapters = mergeIntoAutoChapters(merged, of: video) {
                updateIfNeeded(chapters, video)
                try? context?.save()
            }
            video.chaptersDidChange()
        }
        notifyPlayer(of: video)
    }

    /// `nil` when there are no segments to merge, or `merged` has chapters that win over the generated ones.
    static func mergeIntoAutoChapters(_ merged: [SendableChapter], of video: Video) -> [SendableChapter]? {
        let segments = merged.filter { $0.category != .generated }
        guard video.hasOnlyAutoChapters,
              !segments.isEmpty,
              segments.allSatisfy({ $0.category != nil && $0.category != .chapter }) else {
            return nil
        }
        return mergeSponsorSegments(video.ownChapterData, sponsorSegments: segments, duration: video.duration)
    }

    /// Same as `loadPodcastChapters(for:)`, for an episode that isn't loaded — the download manager knows only the id.
    @MainActor
    static func loadPodcastChapters(youtubeId: String) {
        var fetch = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == youtubeId })
        fetch.fetchLimit = 1
        guard let video = try? DataProvider.mainContext.fetch(fetch).first else {
            return
        }
        loadPodcastChapters(for: video)
    }

    /// Puts a video's chapters into the order the user dragged them into. Ordering is an edit like
    /// toggling one off, so it stores the video's chapters the same way — see `editShownChapters`.
    ///
    /// - Parameter chapters: every chapter of the video, in the new order.
    @MainActor
    static func setChapterOrder(_ chapters: [SendableChapter], of video: Video) {
        guard let context = video.modelContext else {
            Log.chapters.warning("setChapterOrder: video has no context")
            return
        }

        editShownChapters(of: video, isEdit: true) { stored in
            var taken = Set<Int>()
            var hasChanges = false
            // the generated intro/outro aren't stored and don't move, see `inPlaybackOrder`
            for chapter in chapters where !chapter.isIntro && !chapter.isOutro {
                guard let index = unclaimedIndex(for: chapter, in: stored, taken: taken) else {
                    Log.chapters.warning("setChapterOrder: \(chapter) isn't stored")
                    continue
                }
                if stored[index].order != taken.count {
                    stored[index].order = taken.count
                    hasChanges = true
                }
                taken.insert(index)
            }
            return hasChanges
        }
        video.chaptersDidChange()
        try? context.save()

        notifyPlayer(of: video)
    }

    /// `taken` keeps two chapters that look alike from claiming the same one.
    private static func unclaimedIndex(
        for chapter: SendableChapter,
        in stored: [SendableChapter],
        taken: Set<Int>
    ) -> Int? {
        let candidates = stored.indices.filter { !taken.contains($0) }
        // a skipped intro shifts the start of the chapter it cuts into, so that one matches by title or by time
        return candidates.first { stored[$0].startTime == chapter.startTime }
            ?? candidates.first { stored[$0].title != nil && stored[$0].title == chapter.title }
            ?? candidates.first {
                stored[$0].startTime < chapter.startTime && chapter.startTime < (stored[$0].endTime ?? .infinity)
            }
    }

    /// Drops a custom chapter order, leaving everything else about the chapters alone.
    @MainActor
    static func resetChapterOrder(for video: Video) {
        guard let context = video.modelContext else {
            Log.chapters.warning("resetChapterOrder: video has no context")
            return
        }
        clearChapterOrder(of: video)
        video.chaptersDidChange()
        try? context.save()

        notifyPlayer(of: video)
    }

    /// Puts a video's chapters back to what its description says, dropping whatever was edited into them.
    @MainActor
    static func restoreChapters(for video: Video) {
        guard let context = video.modelContext else {
            Log.chapters.warning("restoreChapters: video has no context")
            return
        }

        video.storeChapters(own: [], isEdit: true)
        CleanupService.deleteMergedChapters(from: video)
        video.keepIntro = nil
        video.keepOutro = nil
        invalidateDerivedChapters(youtubeId: video.youtubeId)
        // the cached copy went with it, so an episode is free to fetch its chapters again
        allowPodcastChapterRefetch(youtubeId: video.youtubeId)
        video.chaptersDidChange()
        try? context.save()

        if isInPlayer(video) {
            notifyPlayer(of: video, refresh: true)
        } else if video.isPodcast {
            loadPodcastChapters(for: video)
        }
    }
}
