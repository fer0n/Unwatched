//
//  StackHeader.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct StackHeader<Title: View, MenuItems: View>: View {
    @AppStorage(Const.videoListFormat) private var videoListFormat: VideoListFormat = .compact
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let onCollapse: () -> Void
    @ViewBuilder let title: Title
    @ViewBuilder let menuItems: MenuItems

    /// Row padding from `videoListItemEntry()` (5) less the header's -2 bottom padding.
    private static var railBridge: CGFloat { 3 }
    private static var sideWidth: CGFloat { 84 }

    var body: some View {
        ZStack {
            Button(action: onCollapse) {
                title
                    .modifier(QueueStackCapsule())
            }
            .accessibilityHint("collapseStack")
            .alignedWithThumbnail(isExtending: true)
            // centered when the thumbnail spans the whole row
            .padding(isCompact ? .trailing : .horizontal, Self.sideWidth)

            buttons
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .background(alignment: .bottom) {
            Rectangle()
                .fill(Color.neutralAccentColor.opacity(0.3))
                .frame(width: 3, height: Self.railBridge)
                .alignedWithThumbnail()
                .offset(y: Self.railBridge)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .font(.footnote.weight(.semibold))
        .buttonStyle(.plain)
        .foregroundStyle(Color.neutralAccentColor)
        .tint(Color.neutralAccentColor)
        .padding(.top, 4)
        .padding(.bottom, -2)
    }

    private var isCompact: Bool {
        VideoListItemLayout.isCompact(videoListFormat, dynamicTypeSize)
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Menu {
                menuItems
            } label: {
                icon("ellipsis")
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("moreOptions")

            Button(action: onCollapse) {
                icon("chevron.up")
            }
            .accessibilityLabel("collapseStack")
        }
    }

    private func icon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .fontWeight(.listRow)
            .frame(width: QueueStackCapsule.height, height: QueueStackCapsule.height)
            .background(QueueStackCapsule.background, in: Circle())
            .contentShape(Circle())
    }
}

struct StackFooter: View {
    let text: String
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

    nonisolated static func duration(of durations: [Double]) -> String {
        let duration = durations.reduce(0, +)
        guard duration > 0 else { return "" }
        return Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
