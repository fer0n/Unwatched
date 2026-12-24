//
//  ChapterProgressBar.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI
import UnwatchedShared
import WidgetKit

struct ChapterProgressBar: View {
    private static let maxSegments = 24

    let state: NowPlayingWidgetState
    let position: Double
    let accent: Color?
    let isOnColor: Bool

    private var fill: Color {
        accent ?? (isOnColor ? .primary.opacity(0.9) : .foregroundGray.opacity(0.6))
    }

    private struct Segment {
        let start: Double
        let end: Double
        let isActive: Bool
    }

    private var segments: [Segment] {
        guard let duration = state.duration, duration > 0 else { return [] }
        let chapters = state.chapters.filter { $0.startTime < duration }
        guard chapters.count > 1, chapters.count <= Self.maxSegments else {
            return [Segment(start: 0, end: duration, isActive: true)]
        }
        return chapters.indices.map { index in
            Segment(
                start: index == 0 ? 0 : chapters[index].startTime,
                end: index + 1 < chapters.count ? chapters[index + 1].startTime : duration,
                isActive: chapters[index].isActive
            )
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let segments = segments
            let total = segments.reduce(0) { $0 + $1.end - $1.start }
            let spacing: CGFloat = geometry.size.width < CGFloat(segments.count) * 10 ? 1 : 2
            let available = geometry.size.width - spacing * CGFloat(max(0, segments.count - 1))

            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(segments.indices, id: \.self) { index in
                    let segment = segments[index]
                    let length = segment.end - segment.start
                    let width = max(0, available * length / total)
                    let progress = length > 0 ? min(1, max(0, (position - segment.start) / length)) : 0

                    Color.primary.opacity(isOnColor ? 0.25 : 0.1)
                        .overlay(alignment: .leading) {
                            fill
                                .frame(width: width * progress)
                                .widgetAccentable()
                                .animation(.smooth, value: position)
                        }
                        .frame(width: width, height: geometry.size.height / (segment.isActive ? 1 : 2))
                        .clipped()
                }
            }
            .frame(height: geometry.size.height, alignment: .bottom)
        }
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}
#endif
