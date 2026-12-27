//
//  CommentsView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CommentsView: View {
    let youtubeId: String
    let viewModel: CommentsVM
    let scrollProxy: ScrollViewProxy

    @Environment(NavigationManager.self) private var navManager

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let stats = viewModel.stats {
                VideoStatsRow(stats: stats, youtubeId: youtubeId)
            } else if !viewModel.hasFailed {
                VideoStatsRow(stats: .placeholder, youtubeId: youtubeId)
                    .allowsHitTesting(false)
                    .redacted(reason: .placeholder)
                    .accessibilityHidden(true)
            }
            if viewModel.stats.map({ $0.commentsToken != nil }) ?? !viewModel.hasFailed {
                if let draft = viewModel.openDraft() {
                    composer(draft)
                } else {
                    AddCommentButton { write() }
                }
            }
            content

            #if os(iOS)
            if viewModel.hasOpenDraft {
                // room to scroll the last comments' field above the keyboard
                Spacer()
                    .frame(height: 300)
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: youtubeId) {
            await viewModel.load(youtubeId)
        }
        .task(id: HomeFeedService.shared.accountVersion) {
            guard await BrowserManager.shared.isLoggedIntoYoutube() else { return }
            await HomeFeedService.shared.loadOwnHandle()
        }
    }

    private func write(to target: VideoComment? = nil, in thread: VideoComment? = nil) {
        Task {
            if await BrowserManager.shared.isLoggedIntoYoutube() {
                viewModel.write(to: target, in: thread)
            } else {
                navManager.openYoutubeLogin()
            }
        }
    }

    private func composer(_ draft: CommentDraft) -> some View {
        CommentComposer(draft: draft, onOpen: scrollAboveKeyboard) {
            Task {
                do {
                    try await viewModel.send(draft, youtubeId: youtubeId)
                } catch {
                    navManager.openYoutubeLogin()
                }
            }
        }
        .id(draft.id)
    }

    /// The player's screen ignores the keyboard, so the field has to get out of its way here
    private func scrollAboveKeyboard(_ draft: CommentDraft) {
        #if os(iOS)
        Task {
            // once the keyboard is up
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation {
                scrollProxy.scrollTo(draft.id, anchor: UnitPoint(x: 0.5, y: 0.2))
            }
        }
        #endif
    }

    @ViewBuilder
    private var content: some View {
        if let list = viewModel.list {
            LazyVStack(alignment: .leading, spacing: 20) {
                let posted = viewModel.postedComments
                ForEach(posted + list.comments.without(posted)) { comment in
                    CommentThreadView(
                        comment: comment,
                        youtubeId: youtubeId,
                        viewModel: viewModel,
                        onReply: { write(to: $0, in: comment) },
                        composer: composer
                    )
                }
                if list.nextToken != nil {
                    CommentLoadingRow(list: list, count: list.comments.isEmpty ? CommentsSkeleton.pageCount : 2)
                } else if list.comments.isEmpty, posted.isEmpty {
                    message("noComments")
                }
            }
            .padding(.bottom, 30)
        } else if let stats = viewModel.stats, stats.commentsToken == nil {
            message("commentsTurnedOff")
        } else if viewModel.hasFailed {
            CommentRetryButton {
                await viewModel.load(youtubeId)
            }
        } else {
            CommentsSkeleton()
        }
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .italic()
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }
}

private extension VideoStats {
    static let placeholder = VideoStats(viewCount: 100_000, likeCount: 10_000, commentCount: 1_000)
}

private struct VideoStatsRow: View {
    let stats: VideoStats
    let youtubeId: String

    var body: some View {
        HStack(spacing: 14) {
            if let comments = stats.commentCount, comments > 0 {
                Text(verbatim: VideoStatsFormat.comments(comments))
            }
            if let views = stats.viewCount {
                CountLabel(VideoStatsFormat.compact(views), systemImage: "eye")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: VideoStatsFormat.views(views)))
            }
            VideoLikeButton(youtubeId: youtubeId, likeCount: stats.likeCount)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
