//
//  HomeFeedService+Comments.swift
//  UnwatchedShared
//

#if canImport(WebKit)
import Foundation

/// The comments are read signed out, which leaves out everything that needs an account. So they're loaded once
/// more here, only when there's something to send.
extension HomeFeedService {
    public enum CommentError: Error {
        case unavailable
        case rejected
        /// Sent, but without an answer: it may have arrived
        case unconfirmed
    }

    public func setRating(
        _ target: LikeStatus,
        of comment: VideoComment,
        youtubeId: String
    ) async throws -> LikeStatus {
        defer { scheduleRelease() }
        let actions = try await actions(for: comment, youtubeId: youtubeId)
        Log.innerTube.info("comment \(comment.id): status \(actions.status), target \(target)")
        guard actions.status != target else { return target }
        try await perform(actions.action(for: target))
        return target
    }

    /// Returns the comment as YouTube shows it, or nil if it was accepted but the response doesn't have it
    public func postComment(
        _ text: String,
        replyingTo comment: VideoComment? = nil,
        youtubeId: String
    ) async throws -> VideoComment? {
        defer { scheduleRelease() }
        let requestAccount = accountVersion
        let endpoint: String
        var payload = ["commentText": text]
        if let comment {
            endpoint = "comment/create_comment_reply"
            payload["createReplyParams"] = try await actions(for: comment, youtubeId: youtubeId).replyParams
        } else {
            endpoint = "comment/create_comment"
            let body = try await signedInComments(of: youtubeId)
            payload["createCommentParams"] = await Task.detached(priority: .userInitiated) {
                CommentActionsParser.createParams(in: body)
            }.value
        }
        guard payload.count == 2 else { throw CommentError.unavailable }

        let result: String
        do {
            result = try await rawRequest(endpoint, payload, pruneLockups: false)
        } catch HomeFeedError.requestFailed(0) {
            throw CommentError.unconfirmed
        }
        guard !CommentActionsParser.isRejected(result) else { throw CommentError.rejected }
        let posted = CommentActionsParser.postedComment(in: result)
        Log.innerTube.info("comment posted, in response: \(posted != nil)")
        guard posted != nil || CommentActionsParser.hasStatus(result) else { throw CommentError.unconfirmed }
        if let author = posted?.author, author.hasPrefix("@"), requestAccount == accountVersion {
            setOwnHandle(author)
        }
        return posted
    }

    public func deleteComment(_ comment: VideoComment, youtubeId: String) async throws {
        defer { scheduleRelease() }
        try await perform(try await actions(for: comment, youtubeId: youtubeId).deleteAction)
    }

    // MARK: - Own comments

    static let ownHandleKey = "ownYoutubeHandle"

    /// "@name" of the signed-in channel, as comments show it. Kept until the account changes.
    public func loadOwnHandle() async {
        guard ownHandle == nil else { return }
        defer { scheduleRelease() }
        let requestAccount = accountVersion
        do {
            try await ensurePage()
            guard try await isLoggedIn() else { return }
            let body = try await rawRequest("account/account_menu", [:], pruneLockups: false)
            let handle = await Task.detached(priority: .userInitiated) {
                CommentActionsParser.ownHandle(in: body)
            }.value
            Log.innerTube.info("own handle found: \(handle != nil)")
            guard let handle, requestAccount == accountVersion else { return }
            setOwnHandle(handle)
        } catch {
            Log.innerTube.error("own handle failed: \(error)")
        }
    }

    func setOwnHandle(_ handle: String?) {
        ownHandle = handle
        UserDefaults.standard.set(handle, forKey: Self.ownHandleKey)
    }

    private func perform(_ action: String?) async throws {
        guard let action else { throw CommentError.unavailable }
        let result = try await rawRequest("comment/perform_comment_action", ["actions": [action]], pruneLockups: false)
        guard !CommentActionsParser.isRejected(result) else { throw CommentError.rejected }
    }

    private func actions(for comment: VideoComment, youtubeId: String) async throws -> CommentActions {
        guard let linkParams = comment.linkParams else { throw CommentError.unavailable }
        let body = try await signedInComments(of: youtubeId, linkParams: linkParams)
        return try await Task.detached(priority: .userInitiated) {
            try CommentActionsParser.parse(body, commentId: comment.id)
        }.value
    }

    /// The first page, starting with the linked comment if there is one
    private func signedInComments(of youtubeId: String, linkParams: String? = nil) async throws -> String {
        try await ensurePage()
        guard try await isLoggedIn() else { throw HomeFeedError.signedOut }
        var payload = ["videoId": youtubeId]
        payload["params"] = linkParams
        let page = try await rawRequest("next", payload, pruneLockups: false)
        guard let token = await Task.detached(priority: .userInitiated, operation: {
            Self.commentsToken(in: page)
        }).value else { throw CommentError.unavailable }
        return try await rawRequest("next", ["continuation": token], pruneLockups: false)
    }

    private nonisolated static func commentsToken(in body: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else { return nil }
        return InnerTubeAPI.commentsToken(in: json)
    }
}
#endif
