//
//  CommentRow.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CommentRow: View {
    static let avatarSize: CGFloat = 32
    static let spacing: CGFloat = 10
    private static let collapsedLines = 6

    let comment: VideoComment
    let youtubeId: String
    var avatarSize = Self.avatarSize
    let onReply: () -> Void
    let onDelete: (() async throws -> Void)?

    @State private var isExpanded = false
    @State private var isConfirmingDelete = false

    var body: some View {
        HStack(alignment: .top, spacing: Self.spacing) {
            avatar

            VStack(alignment: .leading, spacing: 4) {
                if comment.isPinned {
                    Label("pinnedComment", systemImage: "pin.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 5) {
                    Text(verbatim: comment.author)
                        .fontWeight(.semibold)
                        .padding(.horizontal, comment.isCreator ? 7 : 0)
                        .padding(.vertical, comment.isCreator ? 1 : 0)
                        .background {
                            if comment.isCreator {
                                Capsule().fill(.quaternary)
                            }
                        }
                    if let date = comment.publishedDate {
                        Text(verbatim: date.formattedRelative)
                            .foregroundStyle(.secondary)
                            .layoutPriority(1)
                    }
                }
                .font(.footnote)
                .lineLimit(1)

                Text(verbatim: comment.text)
                    .lineLimit(isExpanded ? nil : Self.collapsedLines)
                    .multilineTextAlignment(.leading)
                    .contentShape(.rect)
                    .onTapGesture {
                        withAnimation {
                            isExpanded.toggle()
                        }
                    }
                    .contextMenu {
                        Button("copyComment", systemImage: Const.copySF) {
                            ClipboardService.set(comment.text)
                        }
                    }

                HStack(spacing: 28) {
                    if let onDelete, isConfirmingDelete {
                        DeleteCommentConfirmation(isPresented: $isConfirmingDelete, action: onDelete)
                    } else {
                        buttons
                    }
                }
                // everything here loads the comment again by its link
                .disabled(comment.linkParams == nil)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var buttons: some View {
        CommentRatingButtons(comment: comment, youtubeId: youtubeId)
        if comment.isHearted {
            Image(systemName: "heart.fill")
                .foregroundStyle(.red)
                .accessibilityLabel("likedByCreator")
        }
        CommentIconButton(action: onReply) {
            Image(systemName: "arrowshape.turn.up.left")
                .imageScale(.small)
        }
        .accessibilityLabel("reply")
        if onDelete != nil {
            CommentIconButton {
                withAnimation { isConfirmingDelete = true }
            } label: {
                Image(systemName: "trash")
                    .imageScale(.small)
            }
            .accessibilityLabel("deleteComment")
        }
    }

    // not cached like the other images: these would only fill the image store
    private var avatar: some View {
        AsyncImage(url: comment.avatarUrl) { image in
            image.resizable()
        } placeholder: {
            Circle().fill(.quaternary)
        }
        .frame(width: avatarSize, height: avatarSize)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }
}

/// Laid out like `CommentRow`, so little moves once the comments are there
struct CommentsSkeleton: View {
    static let pageCount = 6
    private static let texts = [
        "A comment that is long enough to fill one line and then a good part of the next",
        "A short comment",
        "Something a bit longer than that"
    ]

    var count = Self.pageCount
    var avatarSize = CommentRow.avatarSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(0..<count, id: \.self) { index in
                HStack(alignment: .top, spacing: CommentRow.spacing) {
                    Circle()
                        .fill(.quaternary)
                        .frame(width: avatarSize, height: avatarSize)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "Name of the author")
                            .font(.footnote)
                        Text(verbatim: Self.texts[index % Self.texts.count])
                        Text(verbatim: "1234")
                            .font(.footnote)
                            .padding(.top, 6)
                    }
                    .foregroundStyle(.secondary)
                    .redacted(reason: .placeholder)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("loading")
    }
}
