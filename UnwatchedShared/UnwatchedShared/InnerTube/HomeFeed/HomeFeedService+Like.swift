//
//  HomeFeedService+Like.swift
//  UnwatchedShared
//

#if canImport(WebKit)
import Foundation

extension HomeFeedService {
    public func setLiked(_ liked: Bool, youtubeId: String) async throws -> LikeStatus {
        defer { scheduleRelease() }
        let button = try await likeButton(of: youtubeId)
        let endpoint = liked ? "like/like" : "like/removelike"
        Log.innerTube.info("like \(youtubeId): status \(button.map { "\($0.status)" } ?? "unknown"), \(endpoint)")
        if let button, (button.status == .like) == liked { return button.status }

        var payload: [String: Any] = ["target": ["videoId": youtubeId]]
        if let params = liked ? button?.likeParams : button?.removeLikeParams {
            payload["params"] = params
        }
        _ = try await rawRequest(endpoint, payload, pruneLockups: false)
        return liked ? .like : .none
    }

    /// Nil for the account's own videos, whose response doesn't have it in the usual place. Liking works without it.
    private func likeButton(of youtubeId: String) async throws -> LikeButtonParser.Button? {
        try await ensurePage()
        guard try await isLoggedIn() else { throw HomeFeedError.signedOut }
        let body = try await rawRequest("next", ["videoId": youtubeId], pruneLockups: false)
        return try await Task.detached(priority: .userInitiated) {
            do {
                return try LikeButtonParser.parse(body)
            } catch LikeButtonParser.ParseError.noLikeButton {
                return nil
            }
        }.value
    }
}
#endif
