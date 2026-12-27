//
//  CommentComposer.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CommentComposer: View {
    @Bindable var draft: CommentDraft
    let onOpen: (CommentDraft) -> Void
    let onSend: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(draft.target == nil ? "addComment" : "reply", text: $draft.text, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...8)
                .focused($isFocused)
                .disabled(draft.isSending)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 22))

            HStack(alignment: .center, spacing: 28) {
                Text(draft.error ?? "commentPublicFooter")
                    .font(.footnote)
                    .foregroundStyle(draft.error == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                    .frame(maxWidth: .infinity, alignment: .leading)
                CommentIconButton {
                    withAnimation { draft.isOpen = false }
                } label: {
                    Image(systemName: "xmark")
                }
                .accessibilityLabel("cancel")
                .disabled(draft.isSending)
                CommentIconButton(action: onSend) {
                    if draft.isSending {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "paperplane.fill")
                    }
                }
                .accessibilityLabel("send")
                .disabled(!draft.canSend)
            }
            .padding(.horizontal, 16)
        }
        .task(id: draft.needsFocus) {
            guard draft.needsFocus else { return }
            draft.needsFocus = false
            isFocused = true
            onOpen(draft)
        }
    }
}

struct AddCommentButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("addComment")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(.quaternary.opacity(0.5), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Takes the place of the comment's other buttons: a dialog would dismiss the menu sheet
struct DeleteCommentConfirmation: View {
    @Environment(NavigationManager.self) private var navManager
    @Environment(AppNotificationVM.self) private var appNotificationVM
    @State private var isDeleting = false

    @Binding var isPresented: Bool
    let action: () async throws -> Void

    var body: some View {
        CommentIconButton(action: delete) {
            Text("deleteComment")
                .foregroundStyle(.red)
        }
        CommentIconButton {
            withAnimation { isPresented = false }
        } label: {
            Text("cancel")
        }
        .disabled(isDeleting)
        if isDeleting {
            ProgressView()
                .controlSize(.mini)
        }
    }

    private func delete() {
        guard !isDeleting else { return }
        isDeleting = true
        Task {
            do {
                try await action()
                return
            } catch HomeFeedService.HomeFeedError.signedOut {
                navManager.openYoutubeLogin()
            } catch {
                Log.error("deleting a comment failed: \(error)")
                appNotificationVM.show("commentDeleteFailed", isError: true)
            }
            isDeleting = false
            withAnimation { isPresented = false }
        }
    }
}
