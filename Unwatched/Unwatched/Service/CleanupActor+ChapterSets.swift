//
//  CleanupActor+ChapterSets.swift
//  Unwatched
//

import Foundation
import SwiftData
import UnwatchedShared

extension CleanupActor {
    private static let unownedSetGracePeriod: TimeInterval = 30 * 24 * 60 * 60

    /// Two devices can each store a video's chapters before they hear of each other.
    func removeDuplicateChapterSets() {
        guard let sets = try? modelContext.fetch(FetchDescriptor<ChapterSet>()) else { return }
        let cutoff = Date.now.addingTimeInterval(-Self.unownedSetGracePeriod)
        for (youtubeId, group) in Dictionary(grouping: sets, by: \.youtubeId)
        where group.count > 1 || group.contains(where: { $0.video == nil }) {
            var fetch = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == youtubeId })
            fetch.fetchLimit = 2
            // two videos are merged first
            guard let videos = try? modelContext.fetch(fetch), videos.count < 2 else { continue }
            let preferred = ChapterSet.preferred(of: group)
            // without a video, it may not have been imported yet
            let kept = videos.isEmpty && preferred?.updatedDate ?? .distantPast < cutoff ? nil : preferred
            if let kept, let video = videos.first, kept.video == nil {
                kept.video = video
            }
            for set in group where set !== kept {
                // each was packed from what had synced to its device by then
                if let kept, kept.isConverted {
                    kept.addMissing(own: set.own, merged: set.merged)
                }
                if set.video == nil {
                    modelContext.delete(set)
                    duplicateInfo.countChapters += 1
                } else {
                    // views may still show it, it goes next time
                    set.video = nil
                }
            }
        }
    }
}
