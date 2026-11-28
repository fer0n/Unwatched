//
//  YearReviewShare.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

enum YearReviewBackground {
    static func gradient(_ base: Color, position: Double) -> LinearGradient {
        let darkness = 0.35 + 0.08 * position.truncatingRemainder(dividingBy: 4)
        return LinearGradient(
            colors: [
                base.mix(with: .black, by: darkness - 0.25),
                base.mix(with: .black, by: darkness + 0.3)
            ],
            startPoint: position.truncatingRemainder(dividingBy: 2) == 0 ? .topLeading : .topTrailing,
            endPoint: .bottom
        )
    }
}

struct YearReviewShareTint: Identifiable {
    let id: String
    let color: Color
    /// nil for the app's theme color
    let channelId: String?
}

/// The summary as a story-sized image.
private struct YearReviewShareCard: View {
    let review: YearReview
    let images: [String: StatsChannelImage]
    let color: Color

    static let size = CGSize(width: 390, height: 693)

    var body: some View {
        VStack(spacing: 0) {
            YearReviewOutro(review: review, images: images)
            Text(verbatim: "Unwatched")
                .font(.footnote.weight(.semibold))
                .opacity(0.6)
                .padding(.top, 20)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 32)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(YearReviewBackground.gradient(color, position: 0))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

struct YearReviewShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ImageCacheManager.self) private var imageCacheManager
    @Environment(\.displayScale) private var displayScale

    let review: YearReview
    let images: [String: StatsChannelImage]
    let tints: [YearReviewShareTint]

    @State private var selection: String?
    @State private var rendered: Image?

    private static let previewScale = 0.6

    var body: some View {
        let tint = tints.first { $0.id == selection } ?? tints.first
        NavigationStack {
            VStack(spacing: 24) {
                if let tint {
                    card(tint.color)
                        .scaleEffect(Self.previewScale)
                        .frame(
                            width: YearReviewShareCard.size.width * Self.previewScale,
                            height: YearReviewShareCard.size.height * Self.previewScale
                        )
                        .clipShape(.rect(cornerRadius: 16))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                if tints.count > 1 {
                    swatches(selected: tint?.id)
                }
                if let rendered {
                    ShareLink(
                        item: rendered,
                        preview: SharePreview(Text("yearReview"), image: rendered)
                    )
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                } else {
                    ProgressView()
                        .controlSize(.large)
                }
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .task(id: tint?.id) {
            guard let tint else { return }
            // waits out the presentation, debounces quick picks
            try? await Task.sleep(for: .seconds(0.35))
            guard !Task.isCancelled else { return }
            render(tint.color)
        }
        .preferredColorScheme(.dark)
    }

    private func card(_ color: Color) -> some View {
        YearReviewShareCard(review: review, images: images, color: color)
            .environment(imageCacheManager)
            .environment(\.displayScale, displayScale)
    }

    private func render(_ color: Color) {
        let renderer = ImageRenderer(content: card(color))
        renderer.scale = 3
        rendered = renderer.cgImage.map { Image(decorative: $0, scale: 1) }
    }

    private func swatches(selected: String?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(tints) { tint in
                    Button {
                        selection = tint.id
                    } label: {
                        swatch(tint, isSelected: tint.id == selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("channelTint"))
                    .accessibilityAddTraits(tint.id == selected ? .isSelected : [])
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 4)
        }
        // centered while they fit, scrollable once they don't
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func swatch(_ tint: YearReviewShareTint, isSelected: Bool) -> some View {
        Circle()
            .fill(tint.color)
            .frame(width: 40, height: 40)
            .overlay {
                if let channelId = tint.channelId {
                    YearReviewChannelImage(channelId: channelId, images: images, size: 26)
                }
            }
            .padding(4)
            .overlay {
                Circle()
                    .strokeBorder(.white, lineWidth: isSelected ? 2 : 0)
            }
    }
}
