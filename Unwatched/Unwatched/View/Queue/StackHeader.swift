//
//  StackHeader.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct StackHeader<Title: View, MenuItems: View>: View {
    let onCollapse: () -> Void
    @ViewBuilder let title: Title
    @ViewBuilder let menuItems: MenuItems

    var body: some View {
        HStack(spacing: 0) {
            StackCollapseButton(outerEdge: .top, onCollapse: onCollapse) {
                title
                    .font(.subheadline.weight(.semibold))
            }

            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 44, height: 32)
                    .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .accessibilityLabel("moreOptions")
        }
        .foregroundStyle(.secondary)
        .tint(Color.neutralAccentColor)
        .padding(.bottom, -StackEnd.overlap)
    }
}

struct StackFooter: View {
    let text: String
    let onCollapse: () -> Void

    var body: some View {
        StackCollapseButton(outerEdge: .bottom, onCollapse: onCollapse) {
            Text(text)
                .font(.footnote.weight(.medium))
        }
        .foregroundStyle(.secondary)
        .padding(.top, -StackEnd.overlap)
    }

    nonisolated static func count(_ count: Int, arePodcasts: Bool) -> String {
        arePodcasts
            ? String(localized: "yearReviewFinishedEpisodes \(count)")
            : String(localized: "yearReviewFinishedVideos \(count)")
    }

    nonisolated static func summary(count: String, durations: [Double]) -> String {
        let duration = durations.reduce(0, +)
        guard duration > 0 else { return count }
        let formatted = Duration.seconds(duration)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        return "\(count) · \(formatted)"
    }
}

private enum StackEnd {
    static let dotSize: CGFloat = 8
    static let tapPadding: CGFloat = 7
    static let overlap = VideoListItemLayout.rowPadding + tapPadding + 1
}

private struct StackCollapseButton<Label: View>: View {
    let outerEdge: Edge.Set
    let onCollapse: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: onCollapse) {
            HStack(spacing: 9) {
                Circle()
                    .frame(width: StackEnd.dotSize, height: StackEnd.dotSize)
                    .accessibilityHidden(true)
                label
                    .fontWidth(.condensed)
                    .lineLimit(1)
            }
            .padding(.vertical, StackEnd.tapPadding)
            .padding(outerEdge, VideoListItemLayout.rowPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("collapseStack")
        .padding(outerEdge, -VideoListItemLayout.rowPadding)
        .padding(.leading, QueueStackLine.centerX - StackEnd.dotSize / 2)
    }
}

extension ScrollViewProxy {
    /// Collapsed from its footer, a long stack's top is above what's on screen.
    func revealCollapsedStack(_ id: some Hashable & Sendable) {
        Task { @MainActor in
            withAnimation(.snappy) {
                scrollTo(id)
            }
        }
    }
}
