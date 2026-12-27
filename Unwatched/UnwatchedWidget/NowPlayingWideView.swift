//
//  NowPlayingWideView.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI
import UnwatchedShared
import WidgetKit

/// The medium widget and the top of the large one.
struct NowPlayingWideView: View {
    static let spacing: CGFloat = 13
    static let cornerRadius: CGFloat = 12

    /// Of the width, for a video. Leaves room for five buttons on the smallest iPhone.
    private static let thumbnailShare = 0.45

    let entry: NowPlayingEntry
    let state: NowPlayingWidgetState
    let accent: Color?
    let isOnColor: Bool
    var bottomTapPadding = NowPlayingWidgetView.padding

    private var secondaryStyle: AnyShapeStyle {
        NowPlayingWidgetView.secondaryStyle(isOnColor: isOnColor)
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: Self.spacing) {
                artwork(in: geometry.size)
                details
            }
        }
    }

    private func artwork(in size: CGSize) -> some View {
        let isSquare = state.hasSquareArtwork
        let width = isSquare ? size.height : size.width * Self.thumbnailShare

        return NowPlayingArtworkImage(image: entry.artwork)
            .frame(width: width, height: isSquare ? width : width / Const.defaultVideoAspectRatio)
            .clipShape(.rect(cornerRadius: Self.cornerRadius))
    }

    private var details: some View {
        let position = state.position(at: entry.date)
        let chapter = state.chapterIndex(at: position).flatMap { state.chapters[$0].title }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(verbatim: state.channelTitle ?? "")
                    .foregroundStyle(accent.map(AnyShapeStyle.init) ?? secondaryStyle)
                Spacer(minLength: 0)
                if let remaining = state.remaining(at: position) {
                    Text("timeLeft \(NowPlayingWidgetView.format(remaining))")
                        .monospacedDigit()
                        .foregroundStyle(secondaryStyle)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.smooth, value: remaining)
                        .layoutPriority(1)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)

            Spacer(minLength: 2)

            Text(verbatim: state.title)
                .font(.system(size: 16, weight: .semibold))
                .lineLimit(chapter == nil ? 2 : 1)
            if let chapter {
                Text(verbatim: chapter)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(secondaryStyle)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            ChapterProgressBar(state: state, position: position, accent: accent, isOnColor: isOnColor)
                .frame(height: 8)

            Spacer(minLength: 0)

            NowPlayingControls(
                state: state,
                isPlaying: state.isPlaying(at: entry.date),
                sideButtons: entry.sideButtons,
                color: accent ?? .primary,
                showsAllButtons: true,
                tapPadding: EdgeInsets(
                    top: 0,
                    leading: Self.spacing / 2,
                    bottom: bottomTapPadding,
                    trailing: NowPlayingWidgetView.padding
                )
            )
        }
    }
}
#endif
