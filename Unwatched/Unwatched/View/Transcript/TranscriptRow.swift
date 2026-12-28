//
//  TranscriptRow.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct TranscriptRow: View {
    let entry: TranscriptEntry
    let viewModel: TranscriptView.ViewModel
    let isCurrentVideo: Bool
    let isMatch: Bool
    let isSearching: Bool
    let onTap: () -> Void

    var body: some View {
        Text(entry.text)
            .textSelection(.enabled)
            .modifier(TranscriptRowOpacity(
                entryId: entry.id,
                viewModel: viewModel,
                isCurrentVideo: isCurrentVideo,
                isMatch: isMatch,
                isSearching: isSearching
            ))
            .padding(.vertical, 4)
            .onTapGesture(perform: onTap)
            .padding(.bottom, entry.isParagraphEnd ? 20 : 0)
    }
}

private struct TranscriptRowOpacity: ViewModifier {
    let entryId: UUID
    let viewModel: TranscriptView.ViewModel
    let isCurrentVideo: Bool
    let isMatch: Bool
    let isSearching: Bool

    func body(content: Content) -> some View {
        content.opacity(isHighlighted ? 1 : 0.5)
    }

    private var isHighlighted: Bool {
        if isSearching {
            return isMatch
        }
        return !isCurrentVideo || viewModel.activeEntryId == entryId
    }
}
