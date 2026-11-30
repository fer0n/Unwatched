//
//  VideoDetailThumbnail.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct VideoDetailThumbnail<Overlay: View>: View {
    let video: Video
    let onTap: () -> Void
    @ViewBuilder var overlay: Overlay

    @State private var frameSize: CGSize = .zero
    @State private var artworkWidth: CGFloat = 0
    @State private var isAboveContent = false

    private var isAudioOnly: Bool { video.isAudioOnly == true }

    private var clipShape: some Shape {
        .rect(corners: .concentric(minimum: 25), isUniform: true)
    }

    var body: some View {
        Color.clear
            .aspectRatio(Const.defaultVideoAspectRatio, contentMode: .fit)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { frameSize = $0 }
            .overlay(alignment: .bottomTrailing) {
                if isAudioOnly {
                    playButton
                }
            }
            .overlay {
                if isAudioOnly {
                    artwork
                } else {
                    thumbnail
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !isAudioOnly {
                    playButton
                }
            }
            .frame(maxWidth: 600)
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .zIndex(isAboveContent ? 1 : 0)
    }

    private var playButton: some View {
        overlay.padding(10)
    }

    private var thumbnail: some View {
        CachedImageView(urls: imageUrls) { image in
            // keeps 16:9 so the clip crops letterbox bars
            Color.clear.overlay {
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            }
        } placeholder: {
            Color.insetBackgroundColor
        }
        .clipShape(clipShape)
    }

    private var artwork: some View {
        CachedImageView(urls: imageUrls) { image in
            image
                .resizable()
                .aspectRatio(contentMode: .fit)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { artworkWidth = $0 }
                .clipShape(clipShape)
        } placeholder: {
            Color.insetBackgroundColor
                .aspectRatio(1, contentMode: .fit)
                .clipShape(clipShape)
        }
        .modifier(ArtworkZoom(
            frameHeight: frameSize.height,
            fullWidthZoom: fullWidthZoom,
            isAboveContent: $isAboveContent
        ))
    }

    private var imageUrls: [URL?] {
        [
            UrlService.getImageUrl(video.displayThumbnailUrl, .large),
            UrlService.getImageUrl(video.displayThumbnailUrl, .medium)
        ]
    }

    private var fullWidthZoom: CGFloat {
        guard artworkWidth > 0 else { return 1 }
        return max(1, frameSize.width / artworkWidth)
    }
}

/// Pinch or swipe down to scale the artwork up to the full width, springing back on release.
/// Separate from the thumbnail so a zoom frame doesn't rebuild the image view.
private struct ArtworkZoom: ViewModifier {
    let frameHeight: CGFloat
    let fullWidthZoom: CGFloat
    @Binding var isAboveContent: Bool

    @State private var zoom: CGFloat = 1
    @State private var source: Source?
    /// Guards endZoom's completion
    @State private var generation = 0
    @GestureState private var isPinching = false

    private enum Source { case pinch, swipe }

    func body(content: Content) -> some View {
        content
            .scaleEffect(zoom, anchor: .top)
            .gesture(
                MagnifyGesture()
                    .updating($isPinching) { _, state, _ in state = true }
                    .onChanged { value in
                        setZoom(value.magnification, from: .pinch)
                    }
            )
            .onChange(of: isPinching) { _, pinching in
                if !pinching {
                    endZoom(from: .pinch)
                }
            }
            #if os(iOS)
            .gesture(
                SwipeDownDrag { distance in
                    guard frameHeight > 0 else { return }
                    setZoom(1 + distance / frameHeight, from: .swipe)
                } onEnd: {
                    endZoom(from: .swipe)
                }
            )
        #endif
    }

    private func setZoom(_ magnification: CGFloat, from newSource: Source) {
        guard source == nil || source == newSource else { return }
        source = newSource
        if !isAboveContent {
            isAboveContent = true
        }
        generation += 1
        zoom = Self.rubberBandedZoom(magnification, fullWidth: fullWidthZoom)
    }

    private func endZoom(from endingSource: Source) {
        guard source == endingSource else { return }
        source = nil
        let ending = generation
        withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
            zoom = 1
        } completion: {
            if ending == generation {
                isAboveContent = false
            }
        }
    }

    /// Follows the fingers up to `fullWidth`, then resists.
    private static func rubberBandedZoom(_ magnification: CGFloat, fullWidth: CGFloat) -> CGFloat {
        if magnification < 1 {
            return 1 - (1 - magnification) * 0.15
        }
        if magnification <= fullWidth {
            return magnification
        }
        let overshoot = magnification - fullWidth
        return fullWidth + overshoot / (1 + overshoot * 5)
    }
}

#if os(iOS)
/// Downward-only pan at the top of the page; ancestor pans wait for it to fail.
private struct SwipeDownDrag: UIGestureRecognizerRepresentable {
    let onChange: (_ distance: CGFloat) -> Void
    let onEnd: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began:
            // drop the recognition slop
            recognizer.setTranslation(.zero, in: nil)
            onChange(0)
        case .changed:
            onChange(recognizer.translation(in: nil).y)
        case .ended, .cancelled:
            onEnd()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let translation = pan.translation(in: nil)
            guard translation.y > 0, translation.y > abs(translation.x) else { return false }
            let scrollView = Self.enclosingScrollView(of: Self.touchedView(of: pan))
            return scrollView.map(Self.isAtTop) ?? true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            guard other is UIPanGestureRecognizer,
                  !(other is UIScreenEdgePanGestureRecognizer),
                  let touched = Self.touchedView(of: gestureRecognizer),
                  let otherView = other.view else { return false }
            return touched.isDescendant(of: otherView)
        }

        /// The recognizer sits on the hosting view, so find the page's views from the touch
        private static func touchedView(of recognizer: UIGestureRecognizer) -> UIView? {
            guard let view = recognizer.view else { return nil }
            return view.hitTest(recognizer.location(in: view), with: nil)
        }

        private static func enclosingScrollView(of view: UIView?) -> UIScrollView? {
            var current = view
            while let candidate = current {
                if let scrollView = candidate as? UIScrollView {
                    return scrollView
                }
                current = candidate.superview
            }
            return nil
        }

        private static func isAtTop(_ scrollView: UIScrollView) -> Bool {
            scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top + 1
        }
    }
}
#endif
