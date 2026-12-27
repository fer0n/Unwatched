//
//  CommentIconButton.swift
//  Unwatched
//

import SwiftUI

struct CommentIconButton<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label
                .frame(minWidth: 18, minHeight: 16, alignment: .leading)
                .padding(tapInsets)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(tapInsets.negated)
    }

    /// Grows the tap area to 44 pt without moving anything; more below, as the comment's text is above
    private var tapInsets: EdgeInsets {
        EdgeInsets(top: 11, leading: 14, bottom: 17, trailing: 14)
    }
}

private extension EdgeInsets {
    var negated: EdgeInsets {
        EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing)
    }
}
