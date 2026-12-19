//
//  WatchProgressBar.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared
import WatchKit

struct WatchProgressBar: View {
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    let timeline: WatchTimeline
    let chapters: [WatchRemoteChapter]

    var body: some View {
        VStack(spacing: 2) {
            GeometryReader { proxy in
                bar(width: proxy.size.width)
            }
            .frame(height: Self.height)
            .clipShape(.capsule)

            times
                .opacity(isLuminanceReduced ? 0 : 1)
        }
        .padding(.horizontal, 4)
    }

    private func bar(width: CGFloat) -> some View {
        let pixels = width * WKInterfaceDevice.current().screenScale
        return ZStack(alignment: .topLeading) {
            Color.white.opacity(0.3)
            CarriedTime(
                timeline: timeline,
                step: { _ in timeline.secondsPerPixel(ofLength: pixels) },
                content: { date in
                    Color.white
                        .frame(width: width * timeline.fraction(at: date))
                }
            )
            if let duration = timeline.duration, duration > 0 {
                ChapterMarks(chapters: chapters, width: width, height: Self.height, duration: duration)
            }
        }
        .compositingGroup()
    }

    private var times: some View {
        HStack {
            CarriedTime(timeline: timeline, step: { _ in 1 }, content: { date in
                Text(timeline.elapsed(at: date).formattedSecondsColon)
            })
            Spacer()
            if let duration = timeline.duration {
                Text(duration.formattedSecondsColon)
            }
        }
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private static let height: CGFloat = 9
}

private struct ChapterMarks: View {
    let chapters: [WatchRemoteChapter]
    let width: CGFloat
    let height: CGFloat
    let duration: Double

    var body: some View {
        let breakWidth: CGFloat = width < CGFloat(chapters.count) * 10 ? 1 : 2
        return ForEach(Array(chapters.enumerated()), id: \.offset) { index, chapter in
            let start = width * chapter.startTime / duration
            let end = index + 1 < chapters.count ? width * chapters[index + 1].startTime / duration : width
            if !chapter.isActive {
                Color.white
                    .frame(width: max(0, end - start), height: height / 2)
                    .offset(x: start)
                    .blendMode(.destinationOut)
            }
            if chapter.startTime > 0 {
                Color.white
                    .frame(width: breakWidth)
                    .offset(x: start - breakWidth / 2)
                    .blendMode(.destinationOut)
            }
        }
    }
}
