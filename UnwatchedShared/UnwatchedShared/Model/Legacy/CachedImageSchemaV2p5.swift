//
//  CachedImageSchemaV2p5.swift
//  UnwatchedShared
//

import SwiftData

public enum CachedImageSchemaV2p5: VersionedSchema {
    public static let versionIdentifier = Schema.Version(2, 5, 0)

    public static var models: [any PersistentModel.Type] {
        [CachedImage.self, Transcript.self, CachedChapters.self, CachedEpisode.self, CachedVideoFeed.self]
    }

    /// `CachedEpisode` before `hlsUrl`.
    @Model public final class CachedEpisode {
        @Attribute(.unique) public var episodeId: String
        public var feedUrl: URL
        public var title: String
        public var publishedDate: Date?
        public var duration: Double?
        public var thumbnailUrl: URL?
        public var mediaUrl: URL?
        public var episodeUrl: URL?
        public var episodeDescription: String?
        public var chaptersUrl: URL?
        public var episodeNumber: Int?
        public var isAudioOnly: Bool?
        public var updatedDate: Date

        public init(episodeId: String, feedUrl: URL, title: String, updatedDate: Date = .now) {
            self.episodeId = episodeId
            self.feedUrl = feedUrl
            self.title = title
            self.updatedDate = updatedDate
        }
    }
}
