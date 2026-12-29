//
//  ChapterService+Reconcile.swift
//  UnwatchedShared
//

import Foundation
import OSLog
import SwiftData

extension ChapterService {

    /// Brings a video's stored chapters in line with `desired`. Ones that still match keep a hand-toggled
    /// `isActive`, and every one keeps its place in a custom order.
    @discardableResult
    public static func reconcileChapters(
        _ desired: [SendableChapter],
        for video: Video,
        merged: Bool = false,
        isEdit: Bool = false
    ) -> (chapters: [SendableChapter], hasChanges: Bool) {
        guard video.modelContext != nil else {
            Log.chapters.warning("reconcileChapters: video has no context")
            return ([], false)
        }
        let desired = desired.sorted { $0.startTime < $1.startTime }
        video.connectedChapterSet()
        let existing = merged ? video.storedMergedChapters : video.storedChapters
        var hasChanges = existing.count != desired.count

        let result = zip(desired, pair(existing, with: desired)).map { chapter, stored in
            guard let stored else {
                hasChanges = true
                return chapter
            }
            if chapterEqual(chapter, stored) {
                return stored
            }
            Log.chapters.info("Update needed: \(stored.description) vs \(chapter)")
            hasChanges = true
            var updated = chapter
            updated.order = stored.order
            updated.imageUrl = chapter.imageUrl ?? stored.imageUrl
            return updated
        }

        if hasChanges {
            if merged {
                video.storeChapters(merged: result, isEdit: isEdit)
            } else {
                video.storeChapters(own: result, isEdit: isEdit)
            }
            video.chaptersDidChange()
        }
        return (result, hasChanges)
    }

    private static func pair(_ stored: [SendableChapter], with desired: [SendableChapter]) -> [SendableChapter?] {
        var unclaimed = stored
        var paired = desired.map { chapter -> SendableChapter? in
            guard let index = unclaimed.firstIndex(where: { $0.startTime == chapter.startTime }) else {
                return nil
            }
            return unclaimed.remove(at: index)
        }
        for index in paired.indices where paired[index] == nil && !unclaimed.isEmpty {
            paired[index] = unclaimed.removeFirst()
        }
        return paired
    }

    /// Edits the chapters the video currently shows, storing them first if they only exist in its description.
    ///
    /// - Parameter edit: returns whether it changed anything.
    @discardableResult
    public static func editShownChapters(
        of video: Video,
        isEdit: Bool = false,
        _ edit: (inout [SendableChapter]) -> Bool
    ) -> Bool {
        video.connectedChapterSet()
        var (own, merged) = video.storedChapterLists
        if !Video.getSortedChapters(merged, nil).isEmpty {
            guard edit(&merged) else { return false }
            return video.storeChapters(merged: merged, isEdit: isEdit)
        }
        let isFirstEdit = Video.getSortedChapters(nil, own).isEmpty
        own = video.ownChapterData
        guard edit(&own) else { return false }
        if isFirstEdit {
            invalidateDerivedChapters(youtubeId: video.youtubeId)
        }
        return video.storeChapters(own: own, isEdit: isEdit)
    }
}
