//
//  NowPlayingWidgetView.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI
import UIKit
import UnwatchedShared
import WidgetKit

private extension Color {
    func resolved(in environment: EnvironmentValues) -> Color {
        Color(resolve(in: environment))
    }

    /// Stricter than `prefersWhiteText`: small text.
    var needsDarkContent: Bool {
        luminance > 0.5
    }
}

struct NowPlayingWidgetBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: NowPlayingEntry

    var body: some View {
        if entry.colorStyle == .background, let color = entry.color(in: colorScheme) {
            // `color.gradient` lightens the top, behind the smallest text
            LinearGradient(
                colors: [color, color.mix(with: .black, by: 0.15)],
                startPoint: .top,
                endPoint: .bottom
            )
        } else if entry.color != .neutral, colorScheme == .dark {
            // matches dark app icons
            Color.black
        } else {
            Color(.systemBackground)
        }
    }
}

struct NowPlayingWidgetView: View {
    static let padding: CGFloat = 13

    @Environment(\.self) private var environment
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    let entry: NowPlayingEntry

    private var color: Color? {
        renderingMode == .fullColor ? entry.color(in: environment.colorScheme) : nil
    }

    var body: some View {
        if entry.colorStyle == .background, showsBackground, let color {
            layout(accent: nil, isOnColor: true)
                .environment(\.colorScheme, color.resolved(in: environment).needsDarkContent ? .light : .dark)
        } else {
            let accent = color?.resolved(in: environment).readable(in: environment.colorScheme, as: .accent)
            layout(accent: accent, isOnColor: false)
        }
    }

    @ViewBuilder
    private func layout(accent: Color?, isOnColor: Bool) -> some View {
        if entry.content == .skeleton {
            NowPlayingSkeleton(family: family)
                .padding(Self.padding)
        } else if entry.content == .locked {
            message("requiresUnwatchedPremium") {
                Image(systemName: Const.premiumIndicatorSF)
                    .resizable()
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(ThemeColor.defaultTheme.color, ThemeColor.defaultTheme.color.opacity(0.2))
            }
        } else if let state = entry.state {
            Group {
                switch family {
                case .systemMedium:
                    NowPlayingWideView(entry: entry, state: state, accent: accent, isOnColor: isOnColor)
                case .systemLarge:
                    NowPlayingQueueView(entry: entry, state: state, accent: accent, isOnColor: isOnColor)
                default:
                    content(state, accent: accent, isOnColor: isOnColor)
                }
            }
            .fontWidth(.condensed)
            .padding(Self.padding)
        } else {
            message("nothingPlaying") {
                Image(systemName: "checkmark.rectangle.stack.fill")
                    .resizable()
                    .fontWeight(.black)
                    .foregroundStyle(isOnColor ? .primary : accent ?? ThemeColor.defaultTheme.color)
            }
        }
    }

    private func message(_ text: LocalizedStringKey, @ViewBuilder image: () -> some View) -> some View {
        VStack(spacing: 8) {
            image()
                .scaledToFit()
                .frame(height: 36)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(14)
    }

    private func content(_ state: NowPlayingWidgetState, accent: Color?, isOnColor: Bool) -> some View {
        let position = state.position(at: entry.date)
        let chapter = state.chapterIndex(at: position).map { state.chapters[$0] }
        let secondaryStyle = Self.secondaryStyle(isOnColor: isOnColor)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                NowPlayingArtwork(image: entry.artwork, isSquare: state.hasSquareArtwork)
                VStack(alignment: .leading, spacing: 1) {
                    if let channelTitle = state.channelTitle {
                        Text(verbatim: channelTitle)
                            .lineLimit(1)
                            .foregroundStyle(accent.map(AnyShapeStyle.init) ?? secondaryStyle)
                    }
                    if let remaining = state.remaining(at: position) {
                        Text("timeLeft \(Self.format(remaining))")
                            .lineLimit(1)
                            .monospacedDigit()
                            .foregroundStyle(secondaryStyle)
                            .contentTransition(.numericText(countsDown: true))
                            .animation(.smooth, value: remaining)
                    }
                }
                .font(.system(size: 12, weight: .medium))
            }

            Spacer(minLength: 4)

            Text(verbatim: chapter?.title ?? state.title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1)

            Spacer(minLength: 4)

            ChapterProgressBar(state: state, position: position, accent: accent, isOnColor: isOnColor)
                .frame(height: 8)

            Spacer(minLength: 4)

            NowPlayingControls(
                state: state,
                isPlaying: state.isPlaying(at: entry.date),
                sideButtons: entry.sideButtons,
                color: accent ?? .primary
            )
        }
    }

    static func secondaryStyle(isOnColor: Bool) -> AnyShapeStyle {
        isOnColor ? AnyShapeStyle(.primary.opacity(0.8)) : AnyShapeStyle(.secondary)
    }

    nonisolated static func format(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

struct NowPlayingArtwork: View {
    static let height: CGFloat = 38
    static let width = height * Const.defaultVideoAspectRatio
    static let cornerRadius: CGFloat = 7

    let image: UIImage?
    let isSquare: Bool

    var body: some View {
        NowPlayingArtworkImage(image: image)
            .frame(width: isSquare ? Self.height : Self.width, height: Self.height)
            .clipShape(.rect(cornerRadius: Self.cornerRadius))
    }
}

/// Fills its frame, clip it to crop.
struct NowPlayingArtworkImage: View {
    let image: UIImage?

    var body: some View {
        // overlay: crops instead of widening the row
        Color.primary.opacity(0.1)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .widgetAccentedRenderingMode(.fullColor)
                        .scaledToFill()
                }
            }
            .accessibilityHidden(true)
    }
}

#Preview("Medium", as: .systemMedium, widget: {
    NowPlayingWidget()
}, timeline: {
    NowPlayingEntry.sample
    NowPlayingEntry.skeleton
})

#Preview("Large", as: .systemLarge, widget: {
    NowPlayingWidget()
}, timeline: {
    NowPlayingEntry.sample
    NowPlayingEntry.skeleton
})

#Preview("Small", as: .systemSmall, widget: {
    NowPlayingWidget()
}, timeline: {
    NowPlayingEntry.sample
    NowPlayingEntry(
        date: .now,
        state: NowPlayingWidgetState(
            title: "Why We Forget Names",
            channelTitle: "Open Minds",
            position: 900,
            duration: 4200,
            hasSquareArtwork: true
        )
    )
    NowPlayingEntry(date: .now, state: nil)
    NowPlayingEntry.locked
    NowPlayingEntry.skeleton
})
#endif
