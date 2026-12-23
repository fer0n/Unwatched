//
//  QueueStackRows.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Goes behind an expanded stack's video, only showing above and below its thumbnail and text.
struct QueueStackLine: View {
    @AppStorage(Const.videoListFormat) private var videoListFormat: VideoListFormat = .compact
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let centerX = VideoListItemLayout.thumbnailInset + 18

    var body: some View {
        Dashes(isCompact: VideoListItemLayout.isCompact(videoListFormat, dynamicTypeSize))
            .stroke(.secondary, style: StrokeStyle(lineWidth: 2, dash: [6, 3], dashPhase: 7.5))
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    /// Both parts start at the row's edge, so the dashes are even where two rows meet.
    private struct Dashes: Shape {
        let isCompact: Bool

        func path(in rect: CGRect) -> Path {
            let rowPadding = VideoListItemLayout.rowPadding
            let lineX = rowPadding + QueueStackLine.centerX
            let topEnd = isCompact ? rect.midY : rect.minY + rowPadding + VideoListItemLayout.thumbnailInset
            let bottomEnd = isCompact ? rect.midY : rect.maxY - rowPadding
            return Path { path in
                path.move(to: CGPoint(x: lineX, y: rect.minY))
                path.addLine(to: CGPoint(x: lineX, y: topEnd))
                path.move(to: CGPoint(x: lineX, y: rect.maxY))
                path.addLine(to: CGPoint(x: lineX, y: bottomEnd))
            }
        }
    }
}

struct QueueStackFooter: View {
    let stack: QueueStack
    let members: [QueueEntry]
    let onCollapse: () -> Void

    var body: some View {
        StackFooter(text: text, onCollapse: onCollapse)
    }

    private var text: String {
        let videos = members.compactMap(\.video)
        let count = StackFooter.count(videos.count, arePodcasts: videos.allSatisfy(\.isPodcast))
        if stack.pendingCount > 0 {
            return "\(count) · \(String(localized: "stackMore \(stack.pendingCount)"))"
        }
        return StackFooter.summary(count: count, durations: videos.compactMap(\.duration))
    }
}
