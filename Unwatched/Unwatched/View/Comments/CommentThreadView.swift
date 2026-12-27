//
//  CommentThreadView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CommentThreadView<Composer: View>: View {
    let comment: VideoComment
    let youtubeId: String
    let viewModel: CommentsVM
    let onReply: (VideoComment) -> Void
    let composer: (CommentDraft) -> Composer

    var body: some View {
        let posted = viewModel.postedReplies(to: comment)
        VStack(alignment: .leading, spacing: 12) {
            row(comment)

            if let replyCount = comment.replyCount, replyCount > 0, comment.repliesToken != nil {
                let replies = viewModel.replies(to: comment)
                VStack(alignment: .leading, spacing: 16) {
                    Button {
                        withAnimation {
                            viewModel.toggleReplies(to: comment)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(verbatim: VideoStatsFormat.replies(replyCount))
                            Image(systemName: "chevron.down")
                                .imageScale(.small)
                                .rotationEffect(.degrees(replies == nil ? 0 : 180))
                        }
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    if let replies {
                        ForEach(replies.comments.without(posted)) { reply in
                            row(reply, avatarSize: 24)
                        }
                        if replies.nextToken != nil {
                            if replies.comments.isEmpty || replies.hasFailed {
                                CommentLoadingRow(list: replies, count: min(replyCount, 3), avatarSize: 24)
                            } else {
                                // on request, as a thread can have hundreds
                                MoreRepliesButton(list: replies)
                            }
                        }
                    }
                }
                .padding(.leading, CommentRow.avatarSize + CommentRow.spacing)
            }

            ForEach(posted) { reply in
                row(reply, avatarSize: 24)
            }
            .padding(.leading, CommentRow.avatarSize + CommentRow.spacing)
        }
    }

    @ViewBuilder
    private func row(
        _ target: VideoComment,
        avatarSize: CGFloat = CommentRow.avatarSize
    ) -> some View {
        CommentRow(
            comment: target,
            youtubeId: youtubeId,
            avatarSize: avatarSize,
            onReply: { onReply(target) },
            onDelete: viewModel.isOwn(target) ? { try await viewModel.delete(target, youtubeId: youtubeId) } : nil
        )
        if let draft = viewModel.openDraft(for: target) {
            composer(draft)
                .padding(.leading, avatarSize + CommentRow.spacing)
        }
    }
}

extension [VideoComment] {
    /// The ones written here can turn up in the loaded pages too
    func without(_ posted: [VideoComment]) -> [VideoComment] {
        posted.isEmpty ? self : filter { comment in !posted.contains { $0.id == comment.id } }
    }
}
