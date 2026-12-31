//
//  YoutubeBlockView.swift
//  Unwatched
//

import SwiftUI

struct YoutubeBlockView: View {
    private let store = YoutubeBlockStore.shared

    var body: some View {
        if let block = store.blockOnCurrentNetwork {
            HStack {
                Text("youtubeBlockActive")
                Spacer()
                Text(block.expiresAt, style: .relative)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Button(role: .destructive) {
                store.clear()
            } label: {
                Text("clearYoutubeBlock")
            }
        } else {
            Text("noYoutubeBlock")
                .foregroundStyle(.secondary)
        }
    }
}
