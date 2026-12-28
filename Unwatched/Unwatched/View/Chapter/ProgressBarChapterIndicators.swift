//
//  ProgressBarChapterIndicators.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Separate, so playback ticks don't re-read the chapters.
struct ProgressBarChapterIndicators: View {
    let video: Video?
    let height: CGFloat
    let width: CGFloat
    let duration: Double

    var body: some View {
        ChapterMarks(
            sortedChapters: video?.sortedChapterData ?? [],
            size: CGSize(width: width, height: height),
            duration: duration
        )
    }
}
