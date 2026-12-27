//
//  CommentsVM.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// A list that loads page by page: the comments of a video, or the replies to one
@MainActor @Observable
final class CommentListVM {
    private(set) var comments = [VideoComment]()
    private(set) var nextToken: String?
    private(set) var hasFailed = false
    @ObservationIgnored private var isLoading = false

    init(token: String?) {
        nextToken = token
    }

    func loadMore() async {
        guard let token = nextToken, !isLoading else { return }
        isLoading = true
        hasFailed = false
        defer { isLoading = false }
        do {
            let page = try await VideoStatsService.comments(token: token)
            let known = Set(comments.map(\.id))
            comments += page.comments.filter { !known.contains($0.id) }
            // the same token again would load forever
            nextToken = page.nextPageToken == token ? nil : page.nextPageToken
        } catch {
            guard !error.isCancellationError else { return }
            Log.error("loading comments failed: \(error)")
            hasFailed = true
        }
    }

    func remove(_ id: String) {
        comments.removeAll { $0.id == id }
    }
}

@MainActor @Observable
final class CommentsVM {
    private(set) var stats: VideoStats?
    private(set) var hasFailed = false
    private(set) var list: CommentListVM?
    private var replies = [String: CommentListVM]()
    /// Written here, newest first; replies by the id of their thread's comment
    private(set) var postedComments = [VideoComment]()
    private var postedReplies = [String: [VideoComment]]()
    private var drafts = [String: CommentDraft]()
    @ObservationIgnored private var youtubeId: String?

    func load(_ youtubeId: String) async {
        if self.youtubeId != youtubeId {
            self.youtubeId = youtubeId
            stats = VideoStatsService.cachedStats(for: youtubeId)
            list = nil
            replies = [:]
            postedComments = []
            postedReplies = [:]
            drafts = [:]
        }
        hasFailed = false
        do {
            let stats = try await VideoStatsService.stats(for: youtubeId)
            guard self.youtubeId == youtubeId else { return }
            self.stats = stats
            if list == nil, let token = stats.commentsToken {
                list = CommentListVM(token: token)
            }
        } catch {
            guard !error.isCancellationError, self.youtubeId == youtubeId else { return }
            Log.error("loading video stats failed: \(error)")
            hasFailed = true
        }
    }

    func replies(to comment: VideoComment) -> CommentListVM? {
        replies[comment.id]
    }

    func postedReplies(to comment: VideoComment) -> [VideoComment] {
        postedReplies[comment.id] ?? []
    }

    /// The open field for a new comment, or for a reply to `target`
    func openDraft(for target: VideoComment? = nil) -> CommentDraft? {
        drafts[CommentDraft.id(for: target)].flatMap { $0.isOpen ? $0 : nil }
    }

    var hasOpenDraft: Bool {
        drafts.values.contains { $0.isOpen }
    }

    /// One field at a time; the text of the others is kept
    func write(to target: VideoComment? = nil, in thread: VideoComment? = nil) {
        let draft = drafts[CommentDraft.id(for: target)] ?? CommentDraft(thread: thread, target: target)
        withAnimation {
            for other in drafts.values where !other.isSending {
                other.isOpen = false
            }
            draft.error = nil
            draft.isOpen = true
            draft.needsFocus = true
            drafts[draft.id] = draft
        }
    }

    /// Throws only `signedOut`
    func send(_ draft: CommentDraft, youtubeId: String) async throws {
        guard draft.canSend else { return }
        let text = draft.trimmedText
        draft.isSending = true
        draft.error = nil
        defer { draft.isSending = false }
        do {
            let posted = try await HomeFeedService.shared.postComment(
                text, replyingTo: draft.target, youtubeId: youtubeId
            ) ?? .local(text: text)
            guard self.youtubeId == youtubeId else { return }
            withAnimation {
                drafts[draft.id] = nil
                if let thread = draft.thread {
                    postedReplies[thread.id, default: []].append(posted)
                } else {
                    postedComments.insert(posted, at: 0)
                }
            }
        } catch HomeFeedService.HomeFeedError.signedOut {
            throw HomeFeedService.HomeFeedError.signedOut
        } catch {
            Log.error("posting a comment failed: \(error)")
            if case HomeFeedService.CommentError.unconfirmed = error {
                draft.error = "commentUnconfirmed"
            } else {
                draft.error = "commentSendFailed"
            }
        }
    }

    func delete(_ comment: VideoComment, youtubeId: String) async throws {
        try await HomeFeedService.shared.deleteComment(comment, youtubeId: youtubeId)
        withAnimation {
            postedComments.removeAll { $0.id == comment.id }
            postedReplies = postedReplies.mapValues { $0.filter { $0.id != comment.id } }
            list?.remove(comment.id)
            replies.values.forEach { $0.remove(comment.id) }
            drafts = drafts.filter { $0.value.target?.id != comment.id && $0.value.thread?.id != comment.id }
        }
    }

    func isOwn(_ comment: VideoComment) -> Bool {
        let handle = HomeFeedService.shared.ownHandle
        return handle.map { $0.caseInsensitiveCompare(comment.author) == .orderedSame } == true
            || (postedComments + postedReplies.values.joined()).contains { $0.id == comment.id }
    }

    func toggleReplies(to comment: VideoComment) {
        guard let hidden = replies.removeValue(forKey: comment.id) else {
            replies[comment.id] = CommentListVM(token: comment.repliesToken)
            return
        }
        for reply in hidden.comments {
            drafts[CommentDraft.id(for: reply)]?.isOpen = false
        }
    }
}

private extension Error {
    var isCancellationError: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}
