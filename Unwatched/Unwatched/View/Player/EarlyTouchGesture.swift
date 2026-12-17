//
//  EarlyTouchGesture.swift
//  Unwatched
//

import SwiftUI

#if canImport(UIKit) && !os(visionOS)

/// Starts touches before `_UISystemGestureGateGR` releases them to `DragGesture` (~0.75s in landscape).
struct EarlyTouchGesture: UIGestureRecognizerRepresentable {
    let overlayFrame: CGRect
    let edgeOverhang: EdgeInsets
    let gestureState: GestureTrackingState
    let isExternallyPinching: Bool
    let handleGesture: @MainActor (PlayerGestureOverlay.GestureType) -> Void

    func makeUIGestureRecognizer(context: Context) -> EarlyTouchRecognizer {
        let recognizer = EarlyTouchRecognizer()
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: EarlyTouchRecognizer, context: Context) {
        let frame = overlayFrame
        // window coordinates share SwiftUI's `.global` origin; the host view may not be that rect
        func local(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x - frame.minX, y: point.y - frame.minY)
        }
        recognizer.onBegan = { point in
            gestureState.cancelTouch(gestureHandler: handleGesture)
            guard frame.width > 0, frame.height > 0, frame.contains(point) else { return }
            guard !gestureState.isPinching, !isExternallyPinching else { return }
            gestureState.handleTouchStart(
                startLocation: local(point),
                in: frame.size,
                edgeOverhang: edgeOverhang,
                gestureHandler: handleGesture
            )
        }
        recognizer.onMoved = { point in
            guard frame.width > 0, frame.height > 0 else { return }
            gestureState.handleTouchMove(location: local(point), in: frame.size)
        }
        recognizer.onEnded = {
            gestureState.handleTouchRelease(gestureHandler: handleGesture)
        }
        recognizer.onCancelled = {
            gestureState.cancelTouch(gestureHandler: handleGesture)
        }
    }

    func handleUIGestureRecognizerAction(_ recognizer: EarlyTouchRecognizer, context: Context) {}

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { true }
    }
}

final class EarlyTouchRecognizer: UIGestureRecognizer {
    /// In window coordinates.
    var onBegan: ((CGPoint) -> Void)?
    var onMoved: ((CGPoint) -> Void)?
    var onEnded: (() -> Void)?
    var onCancelled: (() -> Void)?

    private var tracked: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard tracked == nil, let touch = touches.first else { return }
        tracked = touch
        onBegan?(touch.location(in: nil))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard let tracked, touches.contains(tracked) else { return }
        onMoved?(tracked.location(in: nil))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        if finish(touches) { onEnded?() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        if finish(touches) { onCancelled?() }
    }

    private func finish(_ touches: Set<UITouch>) -> Bool {
        guard let tracked, touches.contains(tracked) else { return false }
        self.tracked = nil
        state = .failed
        return true
    }

    override func reset() {
        super.reset()
        guard tracked != nil else { return }
        tracked = nil
        onCancelled?()
    }
}
#endif
