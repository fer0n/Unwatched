//
//  ChapterService+Toggle.swift
//  UnwatchedShared
//
//  Turning a chapter on or off, for the app and the watch alike.
//

import Foundation
import SwiftData

extension ChapterService {
    /// Turns a chapter on or off, the way the chapter list does.
    ///
    /// A chapter can be off for two reasons at once: the stored one says so, and the channel's
    /// auto-skip list covers its title. Turning it back on has to clear both — clearing only the
    /// list leaves the stored one inactive, and the tap looks like it did nothing.
    @MainActor
    public static func setChapterActive(_ isActive: Bool, _ chapter: SendableChapter, of video: Video) {
        // these aren't among the video's own, see `Video.keepIntro`
        guard !chapter.isIntro, !chapter.isOutro else {
            Log.chapters.warning("setChapterActive: intro/outro chapters aren't stored")
            return
        }
        if isActive || autoSkipsRecurringChapters {
            video.settingsSubscription?.setAutoSkip(chapter.title, !isActive)
        }

        // one that only the auto-skip list turned off is already back on, and has nothing to store
        guard !isActive || stillInactive(chapter, of: video) else {
            return
        }
        editShownChapters(of: video, isEdit: true) { chapters in
            guard let index = storedIndex(of: chapter, in: chapters) else {
                Log.chapters.warning("setChapterActive: \(chapter) isn't stored")
                return false
            }
            guard chapters[index].isActive != isActive else { return false }
            chapters[index].isActive = isActive
            return true
        }
    }

    private static func storedIndex(of chapter: SendableChapter, in chapters: [SendableChapter]) -> Int? {
        // a skipped intro moves the start of the chapter it cuts into
        chapters.firstIndex { $0.startTime == chapter.startTime }
            ?? chapters.firstIndex {
                $0.startTime < chapter.startTime && chapter.startTime < ($0.endTime ?? .infinity)
            }
    }

    @MainActor
    private static func stillInactive(_ chapter: SendableChapter, of video: Video) -> Bool {
        video.sortedChapterData
            .first { $0.startTime == chapter.startTime }
            .map { !$0.isActive } ?? true
    }
}
