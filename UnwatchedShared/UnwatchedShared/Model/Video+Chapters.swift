//
//  Video+Chapters.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

public typealias ChapterLists = (own: [SendableChapter], merged: [SendableChapter])

public extension Video {
    var chapterSet: ChapterSet? {
        ChapterSet.preferred(of: chapterSets ?? [])
    }

    /// The video's own chapters and those with sponsor segments merged in, as far as they are stored.
    var storedChapterLists: ChapterLists {
        if let chapterSet {
            return (chapterSet.own, chapterSet.merged)
        }
        guard hasChapterRows else { return ([], []) }
        // another context may have replaced the rows with a set, and reading a row that is gone traps
        if let chapterSet = fetchOwnedChapterSet() {
            return (chapterSet.own, chapterSet.merged)
        }
        return (Self.unpacked(chapters ?? []), Self.unpacked(mergedChapters ?? []))
    }

    var storedChapters: [SendableChapter] { storedChapterLists.own }
    var storedMergedChapters: [SendableChapter] { storedChapterLists.merged }

    var hasStoredChapters: Bool {
        let (own, merged) = storedChapterLists
        return !own.isEmpty || !merged.isEmpty
    }

    /// Rows from a version that stored every chapter on its own.
    var hasChapterRows: Bool {
        !(chapters?.isEmpty ?? true) || !(mergedChapters?.isEmpty ?? true)
    }

    private static func unpacked(_ rows: [Chapter]) -> [SendableChapter] {
        // two devices can each have synced a full set of rows
        sortedByUniqueStart(rows.map(\.toExport))
    }

    /// Replaces the stored chapters of either kind; `nil` leaves that kind as it is.
    ///
    /// - Parameter isEdit: the user asked for this, so it wins over what another device stored by itself.
    /// - Returns: whether anything changed.
    @discardableResult
    func storeChapters(
        own: [SendableChapter]? = nil,
        merged: [SendableChapter]? = nil,
        isEdit: Bool = false
    ) -> Bool {
        if let set = connectedChapterSet() {
            return set.update(own: own, merged: merged, isEdit: isEdit)
        }
        guard let rows = try? existingChapterRows() else { return false }
        let own = own ?? Self.unpacked(rows.own)
        let merged = merged ?? Self.unpacked(rows.merged)
        // an empty set still hides the rows
        guard !rows.own.isEmpty || !rows.merged.isEmpty || !own.isEmpty || !merged.isEmpty else { return false }
        let set = ChapterSet(youtubeId: youtubeId)
        set.update(own: own, merged: merged, isEdit: isEdit)
        connect(set)
        return true
    }

    /// The rows the store has, which the relationships can be out of date about.
    func existingChapterRows() throws -> (own: [Chapter], merged: [Chapter]) {
        guard let modelContext else {
            return (chapters ?? [], mergedChapters ?? [])
        }
        let id = persistentModelID
        let own = FetchDescriptor<Chapter>(predicate: #Predicate { $0.video?.persistentModelID == id })
        let merged = FetchDescriptor<Chapter>(predicate: #Predicate { $0.mergedChapterVideo?.persistentModelID == id })
        return (
            try modelContext.fetch(own).filter { $0.video === self },
            try modelContext.fetch(merged).filter { $0.mergedChapterVideo === self }
        )
    }

    /// Finds a set another context attached. Call it before an edit reads what is stored.
    @discardableResult
    func connectedChapterSet() -> ChapterSet? {
        if let chapterSet {
            return chapterSet
        }
        guard let set = fetchOwnedChapterSet() ?? fetchUnownedChapterSet() else { return nil }
        connect(set)
        return set
    }

    private func connect(_ set: ChapterSet) {
        if let modelContext {
            if set.modelContext == nil {
                modelContext.insert(set)
            }
            if set.video !== self {
                set.video = self
            }
        }
        if chapterSets?.contains(where: { $0 === set }) != true {
            chapterSets = (chapterSets ?? []) + [set]
        }
    }

    private func fetchOwnedChapterSet() -> ChapterSet? {
        let id = persistentModelID
        return fetchChapterSet(#Predicate { $0.video?.persistentModelID == id })
    }

    private func fetchUnownedChapterSet() -> ChapterSet? {
        let youtubeId = youtubeId
        return fetchChapterSet(#Predicate { $0.youtubeId == youtubeId && $0.video == nil })
    }

    private func fetchChapterSet(_ predicate: Predicate<ChapterSet>) -> ChapterSet? {
        ChapterSet.preferred(of: (try? modelContext?.fetch(FetchDescriptor(predicate: predicate))) ?? [])
    }
}
