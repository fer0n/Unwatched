//
//  SeekNumberLabel.swift
//  UnwatchedShared
//

import SwiftUI

/// The backward number is mirrored so the pair reads as mirror images.
public struct SeekNumberLabel: View {
    private let seconds: Double
    private let forward: Bool
    private let size: CGFloat
    private let weight: Font.Weight
    private let tapTrigger: Bool

    public init(seconds: Double, forward: Bool, size: CGFloat, weight: Font.Weight = .black, tapTrigger: Bool = false) {
        self.seconds = seconds
        self.forward = forward
        self.size = size
        self.weight = weight
        self.tapTrigger = tapTrigger
    }

    public var body: some View {
        let direction: CGFloat = forward ? 1 : -1
        let anchor: UnitPoint = forward ? .leading : .trailing
        let size = size
        Text(verbatim: "\(Int(seconds.rounded()))")
            .font(.system(size: size))
            .fontWeight(weight)
            .fontWidth(.compressed)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.numericText(value: seconds))
            .scaleEffect(x: direction, y: 1)
            .keyframeAnimator(initialValue: CGFloat(0), trigger: tapTrigger) { content, progress in
                content
                    .scaleEffect(x: 1 + 0.15 * progress, y: 1 - 0.06 * progress, anchor: anchor)
                    .rotationEffect(.degrees(direction * 12 * progress))
                    .offset(x: direction * 0.06 * size * progress)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.08)
                SpringKeyframe(0, duration: 0.4, spring: .bouncy)
            }
    }
}
