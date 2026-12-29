//
//  ChapterSet.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

/// All stored chapters of a video in one iCloud record.
@Model
public final class ChapterSet {
    public var youtubeId: String = ""

    /// `nil` when there are none.
    public var ownData: Data?
    public var mergedData: Data?

    public var updatedDate: Date?

    /// The user changed something, as opposed to an automatic refresh.
    public var isEdited: Bool = false

    /// Packed from `Chapter` rows and not changed since.
    public var isConverted: Bool = false

    public var tieBreaker: String = ""

    public var video: Video?

    public init(youtubeId: String) {
        self.youtubeId = youtubeId
        self.tieBreaker = UUID().uuidString
        self.updatedDate = .now
    }

    /// The one every device picks if two of them each made one.
    public static func preferred(of sets: [ChapterSet]) -> ChapterSet? {
        guard sets.count > 1 else { return sets.first }
        return sets.max { other, set in
            if other.isEdited != set.isEdited {
                return set.isEdited
            }
            if other.isConverted != set.isConverted {
                return other.isConverted
            }
            let (otherDate, date) = (other.updatedDate ?? .distantPast, set.updatedDate ?? .distantPast)
            return otherDate == date ? other.tieBreaker < set.tieBreaker : otherDate < date
        }
    }

    public var own: [SendableChapter] { Self.chapters(ownData, youtubeId: youtubeId) ?? [] }
    public var merged: [SendableChapter] { Self.chapters(mergedData, youtubeId: youtubeId) ?? [] }

    /// Data from a newer version must not be overwritten.
    private var isReadable: Bool {
        Self.chapters(ownData, youtubeId: youtubeId) != nil && Self.chapters(mergedData, youtubeId: youtubeId) != nil
    }

    /// Writes only what differs: any write exports the whole record again.
    @discardableResult
    public func update(own: [SendableChapter]?, merged: [SendableChapter]?, isEdit: Bool = false) -> Bool {
        guard isReadable else { return false }
        let newOwn = own.map(Self.data) ?? ownData
        let newMerged = merged.map(Self.data) ?? mergedData
        guard newOwn != ownData || newMerged != mergedData else { return false }
        if newOwn != ownData { ownData = newOwn }
        if newMerged != mergedData { mergedData = newMerged }
        updatedDate = .now
        if isConverted { isConverted = false }
        if isEdit, !isEdited { isEdited = true }
        return true
    }

    /// Adds chapters that start where there is none yet, such as the ones that synced late.
    @discardableResult
    public func addMissing(own: [SendableChapter], merged: [SendableChapter]) -> Bool {
        func adding(_ new: [SendableChapter], to chapters: [SendableChapter]) -> [SendableChapter] {
            let known = Set(chapters.map(\.startTime))
            return chapters + Video.sortedByUniqueStart(new.filter { !known.contains($0.startTime) })
        }
        let wasConverted = isConverted
        guard update(own: adding(own, to: self.own), merged: adding(merged, to: self.merged)) else { return false }
        isConverted = wasConverted
        return true
    }
}
