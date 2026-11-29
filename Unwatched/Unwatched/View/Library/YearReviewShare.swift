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
    @State private var rendered: (tintId: String, image: Image)?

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
                Group {
                    if let rendered, rendered.tintId == tint?.id {
                        ShareLink(
                            item: rendered.image,
                            preview: SharePreview(Text("yearReview"), image: rendered.image)
                        ) {
                            YearReviewShareLabel()
                        }
                        .simultaneousGesture(TapGesture().onEnded {
                            Signal.log("YearReview.Shared", throttle: .daily)
                        })
                    } else {
                        // not disabled: dimming reads as a pop-in
                        Button {
                            if let tint { render(tint) }
                        } label: {
                            YearReviewShareLabel()
                        }
                    }
                }
                .yearReviewShareButtonStyle()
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
            // The render is synchronous on main (~story size at 3x): the first one waits until
            // the sheet has settled so it can't drop frames of the slide-up; later ones debounce picks.
            try? await Task.sleep(for: .seconds(rendered == nil ? 0.6 : 0.25))
            guard !Task.isCancelled else { return }
            render(tint)
        }
        .preferredColorScheme(.dark)
    }

    private func card(_ color: Color) -> some View {
        YearReviewShareCard(review: review, images: images, color: color)
            .environment(imageCacheManager)
            .environment(\.displayScale, displayScale)
    }

    private func render(_ tint: YearReviewShareTint) {
        let renderer = ImageRenderer(content: card(tint.color))
        renderer.scale = 3
        rendered = renderer.cgImage.map { (tint.id, Image(decorative: $0, scale: 1)) }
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

/// Holds its own sheet state, so presenting the sheet doesn't re-render every slide.
struct YearReviewShareButton: View {
    let review: YearReview
    let images: [String: StatsChannelImage]
    let tints: [YearReviewShareTint]

    @State private var showShare = false

    var body: some View {
        Button {
            showShare = true
            Signal.log("YearReview.ShareSheet", throttle: .daily)
        } label: {
            YearReviewShareLabel()
        }
        .yearReviewShareButtonStyle()
        .padding(.bottom, 12)
        .sheet(isPresented: $showShare) {
            YearReviewShareSheet(review: review, images: images, tints: tints)
                .presentationDetents([.large])
                .presentationBackground(Color(white: 0.09))
                #if os(macOS)
                .frame(width: 420, height: 640)
            #endif
        }
    }
}

private struct YearReviewShareLabel: View {
    var body: some View {
        Text("yearReviewShare")
            .font(.headline)
            .padding(.horizontal, 8)
    }
}

private extension View {
    func yearReviewShareButtonStyle() -> some View {
        buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
    }
}
