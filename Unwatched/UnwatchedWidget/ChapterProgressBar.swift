//
//  ChapterProgressBar.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI
import UnwatchedShared
import WidgetKit

struct ChapterProgressBar: View {
    let state: NowPlayingWidgetState
    let position: Double
    let accent: Color?
    let isOnColor: Bool

    private var fill: Color {
        accent ?? (isOnColor ? .primary.opacity(0.9) : .foregroundGray.opacity(0.6))
    }

    var body: some View {
        GeometryReader { geometry in
            let duration = state.duration ?? 0
            let progress = duration > 0 ? min(1, max(0, position / duration)) : 0

            Color.primary.opacity(isOnColor ? 0.25 : 0.1)
                .overlay(alignment: .leading) {
                    fill
                        .frame(width: geometry.size.width * progress)
                        .widgetAccentable()
                        .animation(.smooth, value: position)
                }
                // a mask, so the cutouts don't depend on how the widget is tinted
                .mask {
                    Color.black
                        .overlay {
                            ChapterMarks(sortedChapters: state.chapters, size: geometry.size, duration: duration)
                        }
                        .compositingGroup()
                }
        }
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}
#endif
