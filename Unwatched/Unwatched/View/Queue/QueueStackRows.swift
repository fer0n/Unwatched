//
//  QueueStackRows.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct QueueStackRail: View {
    var body: some View {
        Rectangle()
            .fill(Color.neutralAccentColor.opacity(0.3))
            .frame(width: 3)
            .alignedWithThumbnail(outsideRowPadding: true)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

struct QueueStackCapsule: ViewModifier {
    static let height: CGFloat = 34
    static let background = Color.neutralAccentColor.opacity(0.15)

    func body(content: Content) -> some View {
        content
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: Self.height)
            .background(Self.background, in: Capsule())
            .contentShape(Capsule())
    }
}

struct QueueStackFooter: View {
    let stack: QueueStack
    let members: [QueueEntry]
    let onCollapse: () -> Void

    var body: some View {
        Button(action: onCollapse) {
            Text(text)
                .modifier(QueueStackCapsule())
        }
        .accessibilityHint("collapseStack")
        .opacity(text.isEmpty ? 0 : 1)
        .allowsHitTesting(!text.isEmpty)
        .buttonStyle(.plain)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Color.neutralAccentColor)
        .alignedWithThumbnail()
        // meets the rail above
        .padding(.top, -5)
        .padding(.bottom, -2)
    }

    private var text: String {
        if stack.pendingCount > 0 {
            return String(localized: "stackMore \(stack.pendingCount)")
        }
        let duration = members.compactMap(\.video?.duration).reduce(0, +)
        guard duration > 0 else { return "" }
        return Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
