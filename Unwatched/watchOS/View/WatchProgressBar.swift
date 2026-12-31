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
                ChapterMarks(
                    sortedChapters: chapters,
                    size: CGSize(width: width, height: Self.height),
                    duration: duration
                )
            }
        }
        .compositingGroup()
    }

    private var times: some View {
        CarriedTime(timeline: timeline, step: { _ in 1 }, content: { date in
            let elapsed = timeline.elapsed(at: date)
            HStack {
                Text(elapsed.formattedSecondsColon)
                Spacer()
                if let duration = timeline.duration, duration > 0 {
                    Text(verbatim: "-\(duration.remaining(after: elapsed).formattedSecondsColon)")
                }
            }
        })
        .font(.system(size: 11).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private static let height: CGFloat = 9
}
