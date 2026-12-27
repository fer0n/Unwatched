//
//  CommentLoadingViews.swift
//  Unwatched
//

import SwiftUI

/// Loads the next page once it scrolls into view
struct CommentLoadingRow: View {
    let list: CommentListVM
    let count: Int
    var avatarSize = CommentRow.avatarSize

    var body: some View {
        if list.hasFailed {
            CommentRetryButton {
                await list.loadMore()
            }
        } else {
            CommentsSkeleton(count: count, avatarSize: avatarSize)
                // the next page can leave this row on screen
                .task(id: list.nextToken) {
                    await list.loadMore()
                }
        }
    }
}

struct MoreRepliesButton: View {
    let list: CommentListVM
    @State private var isLoading = false

    var body: some View {
        Button("moreReplies") {
            Task {
                isLoading = true
                await list.loadMore()
                isLoading = false
            }
        }
        .buttonStyle(.plain)
        .font(.subheadline)
        .fontWeight(.medium)
        .disabled(isLoading)
        .opacity(isLoading ? 0.5 : 1)
    }
}

struct CommentRetryButton: View {
    let action: () async -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("commentsLoadFailed")
                .foregroundStyle(.secondary)
            Button("retry") {
                Task { await action() }
            }
            .buttonBorderShape(.capsule)
            .foregroundStyle(Color.automaticBlack)
            #if !os(visionOS)
            .tint(Color.insetBackgroundColor)
            #endif
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
