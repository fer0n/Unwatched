//
//  CommentDraft.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

@MainActor @Observable
final class CommentDraft: Identifiable {
    let id: String
    /// The top-level comment the reply goes below; nil for a new comment
    let thread: VideoComment?
    /// The comment that's replied to: the thread's, or another reply in it
    let target: VideoComment?
    let initialText: String

    var text: String
    var isOpen = false
    var isSending = false
    var error: LocalizedStringKey?
    /// Set when it's opened, so that scrolling back to it doesn't bring up the keyboard
    var needsFocus = false

    init(thread: VideoComment? = nil, target: VideoComment? = nil) {
        id = Self.id(for: target)
        self.thread = thread
        self.target = target
        // like on YouTube, as all replies are on one level
        if let target, target.id != thread?.id, !target.author.isEmpty {
            initialText = "\(target.author) "
        } else {
            initialText = ""
        }
        text = initialText
    }

    static func id(for target: VideoComment?) -> String {
        "draft-\(target?.id ?? "new")"
    }

    var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var canSend: Bool {
        !isSending && !trimmedText.isEmpty && text != initialText
    }
}
