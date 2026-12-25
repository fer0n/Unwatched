//
//  PreviousChapterButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct NextChapterButton<Content>: View where Content: View {
    @Environment(PlayerManager.self) var player
    @State var actionToggle: Bool = false

    let isCircleVariant: Bool
    private let contentImage: ((Image) -> Content)

    init(
        isCircleVariant: Bool = false,
        @ViewBuilder content: @escaping (Image) -> Content = { $0 }
    ) {
        self.isCircleVariant = isCircleVariant
        self.contentImage = content
    }

    var body: some View {
        let label = String(localized: "nextChapter")

        Button {
            guard player.nextChapter != nil else { return }
            TapHaptic.play()
            _ = player.goToNextChapter()
            actionToggle.toggle()
        } label: {
            contentImage(
                innerImage
            )
            .symbolEffect(.bounce.down, value: actionToggle)
        }
        .help(label, shortcut: .nextChapter)
        .accessibilityLabel(label)
    }

    var innerImage: Image {
        if isCircleVariant {
            Image("custom.chevron.right.2.circle.fill")
        } else {
            Image(systemName: Const.nextChapterSF)
        }
    }
}
