//
//  RatingButtons.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct VideoLikeButton: View {
    let youtubeId: String
    let likeCount: Int?

    var body: some View {
        let likes = YoutubeLikeManager.shared
        let isLiked = likes.isLiked(youtubeId)
        RatingButton(kind: .like, isOn: isLiked, count: likeCount, isPending: likes.isPending(youtubeId)) {
            try await likes.setLiked(!isLiked, youtubeId: youtubeId)
            BrowserManager.shared.reloadIfShowing(youtubeId: youtubeId)
        }
    }
}

struct CommentRatingButtons: View {
    let comment: VideoComment
    let youtubeId: String

    var body: some View {
        button(.like, count: comment.likeCount)
        button(.dislike)
    }

    private func button(_ kind: LikeStatus, count: Int? = nil) -> some View {
        let likes = YoutubeLikeManager.shared
        let isOn = likes.rating(of: comment) == kind
        return RatingButton(kind: kind, isOn: isOn, count: count, isPending: likes.isPending(comment.id)) {
            try await likes.setRating(isOn ? .none : kind, of: comment, youtubeId: youtubeId)
        }
    }
}

private struct RatingButton: View {
    @Environment(NavigationManager.self) private var navManager
    @Environment(AppNotificationVM.self) private var appNotificationVM
    @State private var hapticToggle = false

    let kind: LikeStatus
    let isOn: Bool
    let count: Int?
    let isPending: Bool
    let action: () async throws -> Void

    var body: some View {
        let symbol = kind == .like ? "hand.thumbsup" : "hand.thumbsdown"
        // YouTube's own number doesn't have the new like yet
        let count = count.map { $0 + (isOn ? 1 : 0) } ?? (isOn && kind == .like ? 1 : nil)
        CommentIconButton(action: send) {
            CountLabel(count.map(VideoStatsFormat.compact), systemImage: isOn ? "\(symbol).fill" : symbol)
                .foregroundStyle(isOn ? .primary : .secondary)
        }
        .allowsHitTesting(!isPending)
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
        .accessibilityLabel(kind == .like ? (isOn ? "liked" : "like") : (isOn ? "disliked" : "dislike"))
        .accessibilityValue(Text(verbatim: count.map(VideoStatsFormat.likes) ?? ""))
    }

    private func send() {
        guard !isPending else { return }
        Task {
            guard await BrowserManager.shared.isLoggedIntoYoutube() else {
                navManager.openYoutubeLogin()
                return
            }
            hapticToggle.toggle()
            do {
                try await action()
            } catch HomeFeedService.HomeFeedError.signedOut {
                navManager.openYoutubeLogin()
            } catch {
                Log.error("youtube rating failed: \(error)")
                appNotificationVM.show("youtubeRatingFailed", isError: true)
            }
        }
    }
}
