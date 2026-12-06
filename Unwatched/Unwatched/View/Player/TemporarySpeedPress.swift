//
//  TemporarySpeedPress.swift
//  Unwatched
//

import SwiftUI

struct TemporarySpeedPress: ViewModifier {
    @Environment(PlayerManager.self) private var player
    @State private var isPressed = false

    let slowDown: Bool
    var enabled = true

    static let minDuration: Double = 0.2
    static let maxDistance: Double = 10

    func body(content: Content) -> some View {
        #if canImport(UIKit) && !os(visionOS)
        content
            .gesture(
                LongPressRecognizer(
                    minDuration: Self.minDuration,
                    maxDistance: Self.maxDistance,
                    enabled: enabled,
                    onPress: press,
                    onRelease: release
                )
            )
        #else
        content
            .onLongPressGesture(minimumDuration: Self.minDuration, maximumDistance: Self.maxDistance) {
                press()
            } onPressingChanged: { pressing in
                if !pressing { release() }
            }
        #endif
    }

    private func press() {
        isPressed = true
        if slowDown {
            player.temporarySlowDown()
        } else {
            player.temporarySpeedUp()
        }
    }

    private func release() {
        guard isPressed else { return }
        isPressed = false
        player.resetTemporaryPlaybackSpeed()
    }
}

#if canImport(UIKit) && !os(visionOS)
private struct LongPressRecognizer: UIGestureRecognizerRepresentable {
    let minDuration: Double
    let maxDistance: Double
    let enabled: Bool
    let onPress: () -> Void
    let onRelease: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        UILongPressGestureRecognizer()
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.minimumPressDuration = minDuration
        recognizer.allowableMovement = maxDistance
        recognizer.isEnabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: onPress()
        case .ended, .cancelled: onRelease()
        default: break
        }
    }
}
#endif
