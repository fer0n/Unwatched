//
//  ChapterTimeLabel.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct ChapterTimeLabel: View {
    var chapter: SendableChapter
    @Environment(PlayerManager.self) var player
    /// The time shown while scrolled away: following every tick renders the whole page again
    @State private var offScreenTime: Double?

    var body: some View {
        let isCurrent = chapter.chapterId == player.currentChapter?.chapterId
        let currentTime = isCurrent ? offScreenTime ?? player.currentTime : nil
        let timeInfo = ChapterListItem.ChapterTimeInfo(chapter: chapter, currentTime: currentTime)

        if let short = timeInfo.short, let verbose = timeInfo.verbose {
            Text(short)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityElement()
                .accessibilityLabel(verbose)
                // `onScrollVisibilityChange` isn't called for a row its lazy stack has dropped
                .onAppear { offScreenTime = nil }
                .onDisappear { offScreenTime = player.currentTime }
        }
    }
}
