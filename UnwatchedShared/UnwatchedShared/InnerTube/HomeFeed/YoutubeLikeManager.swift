//
//  YoutubeLikeManager.swift
//  UnwatchedShared
//

#if canImport(WebKit)
import Foundation

@MainActor @Observable
public final class YoutubeLikeManager {
    public static let shared = YoutubeLikeManager()

    private var statuses = [String: LikeStatus]()
    private var statusesAccount = 0
    private var pending = Set<String>()

    private var account: Int { HomeFeedService.shared.accountVersion }

    public func isLiked(_ youtubeId: String) -> Bool {
        status(of: youtubeId) == .like
    }

    public func isPending(_ youtubeId: String) -> Bool {
        pending.contains(youtubeId)
    }

    public func setLiked(_ liked: Bool, youtubeId: String) async throws {
        guard pending.insert(youtubeId).inserted else { return }
        defer { pending.remove(youtubeId) }

        let requestAccount = account
        let previous = status(of: youtubeId)
        store(liked ? .like : LikeStatus.none, for: youtubeId, account: requestAccount)
        do {
            let status = try await HomeFeedService.shared.setLiked(liked, youtubeId: youtubeId)
            store(status, for: youtubeId, account: requestAccount)
        } catch {
            store(previous, for: youtubeId, account: requestAccount)
            throw error
        }
    }

    private func status(of youtubeId: String) -> LikeStatus? {
        statusesAccount == account ? statuses[youtubeId] : nil
    }

    private func store(_ status: LikeStatus?, for youtubeId: String, account requestAccount: Int) {
        guard requestAccount == account else { return }
        if statusesAccount != requestAccount {
            statuses.removeAll()
            statusesAccount = requestAccount
        }
        statuses[youtubeId] = status
    }
}
#endif
