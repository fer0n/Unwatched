//
//  SeekArrow.swift
//  UnwatchedShared
//

import SwiftUI

struct SeekArrow: Shape {
    static let bounds = CGSize(width: 320, height: 306)
    static let lineWidth: CGFloat = 32
    static let numberTop: CGFloat = 162
    static let numberInset: CGFloat = 72

    private static let center = CGPoint(x: 180.0, y: 150.9)
    private static let radius: CGFloat = 141.1
    private static let startAngle = -142.2 * CGFloat.pi / 180
    private static let sweep = 183.5 * CGFloat.pi / 180
    private static let headLength: CGFloat = 97
    private static let gapBetweenArrows: CGFloat = 0.3

    var entryProgress: CGFloat
    var exitProgress: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(entryProgress, exitProgress) }
        set { (entryProgress, exitProgress) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let front = min(1, max(0, Self.travelled(entryProgress) - Self.gapBetweenArrows))
        let back = min(front, Self.travelled(exitProgress))

        var path = Path()
        if front - back > 0.001 {
            path.addRelativeArc(
                center: Self.center,
                radius: Self.radius,
                startAngle: .radians(Self.startAngle + Self.sweep * (1 - front)),
                delta: .radians(Self.sweep * (front - back))
            )
        }
        addHead(to: &path, at: front)

        let scale = min(rect.width / Self.bounds.width, rect.height / Self.bounds.height)
        return path
            .applying(CGAffineTransform(scaleX: scale, y: scale))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }

    private func addHead(to path: inout Path, at front: CGFloat) {
        let size = 0.35 * min(1, front / 0.15) + 0.65 * front * front * (3 - 2 * front)
        let distanceLeft = 1 + Self.gapBetweenArrows - Self.travelled(exitProgress)
        let remainder = min(1, max(0, distanceLeft / Self.gapBetweenArrows))
        guard size * remainder > 0.01 else { return }

        let half = Self.headLength / 2 * size
        let side = 2 * half * remainder
        let corners = [
            CGPoint(x: -half, y: half - side),
            CGPoint(x: -half, y: half),
            CGPoint(x: side - half, y: half)
        ]
        let inset = side * (1 - 0.5.squareRoot())
        let middle = CGPoint(x: inset - half, y: half - inset)
        let fillingCorners = corners.map {
            CGPoint(x: middle.x + ($0.x - middle.x) * 0.45, y: middle.y + ($0.y - middle.y) * 0.45)
        }

        var head = Path()
        for triangle in [corners, fillingCorners] {
            head.addLines(triangle)
            head.closeSubpath()
        }
        let attached = Self.point(at: front)
        path.addPath(
            head,
            transform: CGAffineTransform(rotationAngle: Self.sweep * (1 - front))
                .concatenating(CGAffineTransform(translationX: attached.x, y: attached.y))
        )
    }

    private static func travelled(_ progress: CGFloat) -> CGFloat {
        (1 - (1 - progress) * (1 - progress)) * (1 + gapBetweenArrows)
    }

    /// From 0 at the end of the line to 1 at the head.
    private static func point(at position: CGFloat) -> CGPoint {
        let angle = startAngle + sweep * (1 - position)
        return CGPoint(
            x: center.x + radius * cos(angle),
            y: center.y + radius * sin(angle)
        )
    }
}
