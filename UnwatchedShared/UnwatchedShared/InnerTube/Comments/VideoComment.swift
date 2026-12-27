//
//  VideoComment.swift
//  UnwatchedShared
//

import Foundation

public struct VideoStats: Sendable, Equatable {
    public var viewCount: Int?
    /// Nil when the channel hides it
    public var likeCount: Int?
    public var commentCount: Int?
    /// Loads the first page; nil when comments are turned off
    public var commentsToken: String?

    public init(viewCount: Int? = nil, likeCount: Int? = nil, commentCount: Int? = nil, commentsToken: String? = nil) {
        self.viewCount = viewCount
        self.likeCount = likeCount
        self.commentCount = commentCount
        self.commentsToken = commentsToken
    }
}

public struct VideoComment: Identifiable, Sendable, Equatable {
    public let id: String
    public var text: String
    public var author: String
    public var avatarUrl: URL?
    public var publishedDate: Date?
    public var likeCount: Int?
    public var replyCount: Int?
    public var repliesToken: String?
    /// Loads the watch page with this comment first
    public var linkParams: String?
    public var isPinned = false
    public var isHearted = false
    public var isCreator = false

    /// "in 0s" otherwise
    static var justNow: Date { .now.addingTimeInterval(-1) }

    /// For a comment YouTube accepted without sending it back
    public static func local(text: String) -> VideoComment {
        VideoComment(id: "local-\(UUID().uuidString)", text: text, author: "", publishedDate: justNow)
    }
}

public struct VideoCommentPage: Sendable, Equatable {
    public var comments: [VideoComment]
    public var nextPageToken: String?
}
