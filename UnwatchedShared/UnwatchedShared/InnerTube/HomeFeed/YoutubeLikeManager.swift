//
//  YoutubeLikeManager.swift
//  UnwatchedShared
//

#if canImport(WebKit)
import Foundation

@MainActor @Observable
public final class YoutubeLikeManager {
    public static let shared = YoutubeLikeManager()

    private var statusesById = [String: LikeStatus]()
    private var statusesAccount = 0
    private var pending = Set<String>()

    private var account: Int { HomeFeedService.shared.accountVersion }

    public func isLiked(_ youtubeId: String) -> Bool {
        status(of: youtubeId) == .like
    }

    public func isPending(_ id: String) -> Bool {
        pending.contains(id)
    }

    public func rating(of comment: VideoComment) -> LikeStatus {
        status(of: comment.id) ?? .none
    }

    public func setLiked(_ liked: Bool, youtubeId: String) async throws {
        try await update(youtubeId, to: liked ? .like : .none) {
            try await HomeFeedService.shared.setLiked(liked, youtubeId: youtubeId)
        }
    }

    public func setRating(_ rating: LikeStatus, of comment: VideoComment, youtubeId: String) async throws {
        try await update(comment.id, to: rating) {
            try await HomeFeedService.shared.setRating(rating, of: comment, youtubeId: youtubeId)
        }
    }

    /// Shows the new status right away, and goes back to the old one if the request fails
    private func update(_ id: String, to target: LikeStatus, request: () async throws -> LikeStatus) async throws {
        guard pending.insert(id).inserted else { return }
        defer { pending.remove(id) }

        let requestAccount = account
        let previous = status(of: id)
        store(target, for: id, account: requestAccount)
        do {
            store(try await request(), for: id, account: requestAccount)
        } catch {
            store(previous, for: id, account: requestAccount)
            throw error
        }
    }

    private func status(of id: String) -> LikeStatus? {
        statusesAccount == account ? statusesById[id] : nil
    }

    private func store(_ status: LikeStatus?, for id: String, account requestAccount: Int) {
        guard requestAccount == account else { return }
        if statusesAccount != requestAccount {
            statusesById.removeAll()
            statusesAccount = requestAccount
        }
        statusesById[id] = status
    }
}
#endif
