import SwiftUI
import UnwatchedShared
#if canImport(UIKit)
import UIKit
#endif

// MARK: - ZoomPanModifier

/// Applies pinch-to-zoom and two-finger pan to any view. No-ops where there are no touches
/// to track (visionOS, macOS).
struct ZoomPanModifier: ViewModifier {
    @Binding var zoom: CGFloat
    @Binding var offset: CGSize
    @Binding var isGesturing: Bool
    var enabled: Bool = true
    var resetsOnEnd: Bool = false
    var canFillScreen: Bool = false

    @Environment(FullscreenVideoLayout.self) private var layout: FullscreenVideoLayout?

    // The video's un-transformed layout rect, in the global coordinate space.
    // The gesture math must reference *this* rect (the same one `scaleEffect` anchors
    // on), not `gesture.view.bounds` — in portrait the recognizer's host view is taller
    // than the letterboxed video, so its center sits below the video and the zoom anchor
    // is wrong. In landscape the video fills the host, which is why it only breaks in portrait.
    @State private var contentFrame: CGRect = .zero

    @ViewBuilder
    func body(content: Content) -> some View {
        #if !canImport(UIKit) || os(visionOS)
        content
        #else
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) }
                action: { contentFrame = $0 }
            // A single recognizer owns zoom, pan AND `isGesturing`. One recognizer (rather
            // than separate pinch + pan that fought over `offset`) means there's one consistent
            // baseline, and it stays active for the *whole* two-finger interaction — including
            // the tail after one finger lifts — so nothing jumps and the single-finger swipe /
            // long-press gestures stacked below never hijack it mid-zoom.
            .gesture(PinchPanRepresentable(
                        zoom: $zoom, offset: $offset, isGesturing: $isGesturing,
                        contentFrame: contentFrame, enabled: enabled,
                        resetsOnEnd: resetsOnEnd, fillLayout: fillLayout))
            .overlay(alignment: .top) {
                ZStack {
                    if let snapIndicator {
                        SnapIndicator(systemName: snapIndicator)
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    }
                }
                .animation(.snappy(duration: 0.2), value: snapIndicator)
                .offset(y: indicatorOffset)
            }
            .onChange(of: FillPin(zoom: zoom, offset: offset, frame: contentFrame,
                                  screen: fillLayout?.screen, canFill: fillLayout != nil,
                                  isFilled: layout?.isFilled == true, isGesturing: isGesturing),
                      initial: true) { _, pin in
                pinToFill(pin)
            }
            .onChange(of: isGesturing) {
                if isGesturing && canFillScreen && fillLayout == nil {
                    layout?.isFilled = false
                }
            }
        #endif
    }

    private var fillLayout: FullscreenVideoLayout? {
        guard canFillScreen, let layout, layout.canFill, !layout.screen.isEmpty else { return nil }
        return layout
    }

    private var snapIndicator: String? {
        guard isGesturing, let fillLayout else { return nil }
        if fillLayout.isFilled {
            return fillLayout.widePortrait
                ? "arrow.up.and.line.horizontal.and.arrow.down"
                : "arrow.left.and.line.vertical.and.arrow.right"
        }
        if fillLayout.isAtFit {
            return fillLayout.widePortrait
                ? "arrow.down.and.line.horizontal.and.arrow.up"
                : "arrow.right.and.line.vertical.and.arrow.left"
        }
        return nil
    }

    private var indicatorOffset: CGFloat {
        guard let fillLayout, fillLayout.widePortrait else { return 0 }
        return fillLayout.screen.minY + fillLayout.topInset - contentFrame.minY
    }

    private func pinToFill(_ pin: FillPin) {
        if let layout {
            let visibleZoom = pin.canFill ? zoom : 1
            let visibleOffset = pin.canFill ? offset : .zero
            if layout.zoom != visibleZoom { layout.zoom = visibleZoom }
            if layout.offset != visibleOffset { layout.offset = visibleOffset }
        }
        guard pin.isFilled, !pin.isGesturing, !pin.frame.isEmpty else { return }
        let target = pin.canFill
            ? layout?.fill(from: FillTransform(zoom: zoom, offset: offset), frame: pin.frame) ?? .fit
            : .fit
        if zoom != target.zoom { zoom = target.zoom }
        if offset != target.offset { offset = target.offset }
    }
}

private struct FillPin: Equatable {
    var zoom: CGFloat
    var offset: CGSize
    var frame: CGRect
    var screen: CGRect?
    var canFill: Bool
    var isFilled: Bool
    var isGesturing: Bool
}

struct FillTransform: Equatable {
    static let fit = FillTransform(zoom: 1, offset: .zero)

    var zoom: CGFloat
    var offset: CGSize

    init(zoom: CGFloat, offset: CGSize) {
        self.zoom = zoom
        self.offset = offset
    }

    static func maxZoom(frame: CGRect, screen: CGRect) -> CGFloat {
        max(5, screen.height / frame.height)
    }

    /// Fills the height and keeps the chosen horizontal crop.
    static func portraitFill(from current: FillTransform, anchorX: CGFloat, frame: CGRect, screen: CGRect) -> Self {
        let zoom = max(1, screen.height / frame.height)
        let anchor = anchorX - frame.midX
        let width = anchor - (anchor - current.offset.width) * zoom / current.zoom
        let center = screen.midX - frame.midX
        let slack = max(0, frame.width * zoom - screen.width) / 2
        return Self(zoom: zoom, offset: CGSize(width: max(center - slack, min(center + slack, width)),
                                               height: screen.midY - frame.midY))
    }

    init(frame: CGRect, screen: CGRect) {
        zoom = max(1, screen.width / frame.width)
        offset = CGSize(width: screen.midX - frame.midX, height: screen.midY - frame.midY)
    }
}

struct ZoomedVideoClip: Shape {
    var unbounded: Bool

    func path(in rect: CGRect) -> Path {
        unbounded
            ? Path(rect.insetBy(dx: -rect.width * 5, dy: -rect.height * 5))
            : RoundedRectangle(cornerRadius: Const.videoPlayerCornerRadius, style: .continuous).path(in: rect)
    }
}

private struct SnapIndicator: View {
    var systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            #if os(visionOS)
            .background(.regularMaterial, in: Capsule())
            #else
            .glassEffect(.regular, in: Capsule())
            #endif
            .padding(.top, 12)
            .accessibilityHidden(true)
    }
}

// MARK: - Combined pinch + two-finger pan

#if canImport(UIKit) && !os(visionOS)

private struct PinchPanRepresentable: UIGestureRecognizerRepresentable {
    @Binding var zoom: CGFloat
    @Binding var offset: CGSize
    @Binding var isGesturing: Bool
    var contentFrame: CGRect
    var enabled: Bool
    var resetsOnEnd: Bool
    var fillLayout: FullscreenVideoLayout?

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> PinchPanGestureRecognizer {
        let gr = PinchPanGestureRecognizer()
        gr.cancelsTouchesInView = false
        gr.delaysTouchesBegan   = false
        gr.delegate             = context.coordinator
        return gr
    }

    func updateUIGestureRecognizer(_ recognizer: PinchPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = enabled
        let c = context.coordinator
        c.getZoom         = { zoom }
        c.setZoom         = { zoom = $0 }
        c.getOffset       = { offset }
        c.setOffset       = { offset = $0 }
        c.setGesturing    = { isGesturing = $0 }
        c.getContentFrame = { contentFrame }
        c.resetsOnEnd     = resetsOnEnd
        c.fillLayout      = fillLayout
    }

    func handleUIGestureRecognizerAction(_ recognizer: PinchPanGestureRecognizer, context: Context) {
        context.coordinator.handle(recognizer)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var getZoom: () -> CGFloat     = { 1 }
        var setZoom: (CGFloat) -> Void = { _ in }
        var getOffset: () -> CGSize      = { .zero }
        var setOffset: (CGSize) -> Void  = { _ in }
        var setGesturing: (Bool) -> Void    = { _ in }
        var getContentFrame: () -> CGRect      = { .zero }
        var resetsOnEnd = false
        var fillLayout: FullscreenVideoLayout?
        private enum Snap { case fit, fill }
        private let snapFeedback = UIImpactFeedbackGenerator(style: .rigid)

        // Baseline captured at `.began` and re-captured whenever the finger count changes.
        private var startZoom: CGFloat = 1
        private var startOffset: CGSize  = .zero
        private var startCentroid: CGPoint = .zero
        private var startSpread: CGFloat = 0
        private var lastTouchCount: Int     = 0
        private var disarmedSnap: Snap?
        private let pagerLock = PagerPanLock()

        func gestureRecognizer(_ gr: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            pagerLock.register(other)
            return true
        }

        func handle(_ gesture: PinchPanGestureRecognizer) {
            // Centre/size come from the video's global layout rect (what `scaleEffect` anchors
            // on), not `view.bounds`. Touch locations are read in window coords, which share
            // SwiftUI's `.global` origin, so both sides agree in every orientation.
            let frame = getContentFrame()
            let size = frame.size
            guard size.width > 0, size.height > 0 else { return }
            let cx = frame.midX, cy = frame.midY

            switch gesture.state {
            case .began:
                setGesturing(true)
                pagerLock.lock()
                rebaseline(gesture)
                disarmedSnap = Self.isNear(.fit, zoom: getZoom(), offset: getOffset(), release: false) ? .fit : nil
                snapFeedback.prepare()
                fillLayout?.topInset = gesture.view?.window?.safeAreaInsets.top ?? 0

            case .changed:
                // A finger was added or lifted → reset the baseline to the new touch set so the
                // remaining/new fingers don't snap the content to a new position.
                if gesture.activeCount != lastTouchCount {
                    rebaseline(gesture)
                }
                guard let point = gesture.centroidPoint else { return }

                if gesture.activeCount >= 2, startSpread > 0 {
                    // Two fingers: pinch (+ pan, which falls out of the centroid math).
                    let scale   = (gesture.twoFingerSpread ?? startSpread) / startSpread
                    let rawZoom = startZoom * scale
                    let maxZoom = fillLayout.flatMap { layout in
                        layout.widePortrait ? FillTransform.maxZoom(frame: frame, screen: layout.screen) : nil
                    } ?? 5
                    let newZoom = max(1, min(maxZoom, rawZoom))
                    // Screen-space vectors: view center → start/current centroid.
                    let scX = startCentroid.x - cx;  let scY = startCentroid.y - cy
                    let ccX = point.x - cx;          let ccY = point.y - cy
                    // Content point (zoom=1 space) under the start centroid.
                    let px  = (scX - startOffset.width)  / startZoom
                    let py  = (scY - startOffset.height) / startZoom
                    // New offset keeps that content point under the current centroid.
                    let newOff = CGSize(width: ccX - px * newZoom, height: ccY - py * newZoom)
                    apply(zoom: newZoom, offset: newOff, frame: frame, gesture: gesture)
                    if rawZoom < 1 && fillLayout != nil {
                        rebaseline(gesture)
                    }
                } else if getZoom() > 1 {
                    // One finger left from a pinch: keep panning the zoomed video with it
                    // (matches Photos) instead of freezing.
                    let newOff = CGSize(width: startOffset.width  + point.x - startCentroid.x,
                                        height: startOffset.height + point.y - startCentroid.y)
                    apply(zoom: getZoom(), offset: newOff, frame: frame, gesture: gesture)
                }

            case .ended, .cancelled, .failed:
                lastTouchCount = 0
                fillLayout?.isAtFit = false
                if fillLayout?.isFilled != true && (resetsOnEnd || getZoom() < 1.05) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        setZoom(1.0); setOffset(.zero)
                    }
                }
                setGesturing(false)
                pagerLock.unlock()

            default: break
            }
        }

        private func rebaseline(_ gesture: PinchPanGestureRecognizer) {
            startZoom      = getZoom()
            startOffset    = getOffset()
            startCentroid  = gesture.centroidPoint ?? .zero
            startSpread    = gesture.twoFingerSpread ?? 0
            lastTouchCount = gesture.activeCount
        }

        private func apply(zoom: CGFloat, offset: CGSize, frame: CGRect, gesture: PinchPanGestureRecognizer) {
            guard let fillLayout else {
                setZoom(zoom)
                setOffset(clamped(offset, zoom: zoom, size: frame.size))
                return
            }
            let current = FillTransform(zoom: zoom, offset: offset)
            let fill = fillLayout.fill(from: current, anchorX: gesture.centroidPoint?.x, frame: frame)
            func target(_ snap: Snap) -> FillTransform { snap == .fill ? fill : .fit }
            func isNear(_ snap: Snap, release: Bool) -> Bool {
                Self.isNear(target(snap), zoom: zoom, offset: offset, release: release,
                            anyWidth: snap == .fill && fillLayout.widePortrait)
            }
            let snaps: [Snap] = fill.zoom > 1.05 ? [.fit, .fill] : [.fit]
            let snapped: Snap? = fillLayout.isFilled ? .fill : fillLayout.isAtFit ? .fit : nil
            if let snapped {
                if isNear(snapped, release: true) {
                    setZoom(target(snapped).zoom)
                    setOffset(target(snapped).offset)
                } else {
                    fillLayout.isFilled = false
                    fillLayout.isAtFit = false
                    disarmedSnap = snapped
                    rebaseline(gesture)
                }
                return
            }
            let near = snaps.first { isNear($0, release: false) }
            if near != disarmedSnap {
                disarmedSnap = nil
            }
            if let near, near != disarmedSnap {
                fillLayout.isFilled = near == .fill
                fillLayout.isAtFit = near == .fit
                snapFeedback.impactOccurred()
                withAnimation(.snappy(duration: 0.2)) {
                    setZoom(target(near).zoom)
                    setOffset(target(near).offset)
                }
                rebaseline(gesture)
                return
            }
            setZoom(zoom)
            setOffset(clamped(offset, zoom: zoom, frame: frame, screen: fillLayout.screen))
        }

        private static func isNear(_ fill: FillTransform, zoom: CGFloat, offset: CGSize, release: Bool,
                                   anyWidth: Bool = false) -> Bool {
            let zoomTolerance: CGFloat = release ? 0.1 : 0.06
            let offsetTolerance: CGFloat = release ? 60 : 30
            return abs(zoom / fill.zoom - 1) < zoomTolerance
                && (anyWidth || abs(offset.width - fill.offset.width) < offsetTolerance)
                && abs(offset.height - fill.offset.height) < offsetTolerance
        }

        private func clamped(_ off: CGSize, zoom: CGFloat, frame: CGRect, screen: CGRect) -> CGSize {
            guard zoom > 1 else { return .zero }
            func axis(_ value: CGFloat, center: CGFloat, length: CGFloat,
                      screenCenter: CGFloat, screenLength: CGFloat) -> CGFloat {
                let slack = abs(length * zoom - screenLength) / 2
                let shift = screenCenter - center
                return max(shift - slack, min(shift + slack, value))
            }
            return CGSize(
                width: axis(off.width, center: frame.midX, length: frame.width,
                            screenCenter: screen.midX, screenLength: screen.width),
                height: axis(off.height, center: frame.midY, length: frame.height,
                             screenCenter: screen.midY, screenLength: screen.height))
        }

        private func clamped(_ off: CGSize, zoom: CGFloat, size: CGSize) -> CGSize {
            guard zoom > 1 else { return .zero }
            let mx = size.width  * (zoom - 1) / 2
            let my = size.height * (zoom - 1) / 2
            return CGSize(width: max(-mx, min(mx, off.width)),
                          height: max(-my, min(my, off.height)))
        }
    }
}
#endif
