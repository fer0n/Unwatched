//
//  SyncImportRing.swift
//  UnwatchedShared
//

import SwiftUI

/// Fills with the share of the library that has arrived; without known totals a spinner shows
public struct SyncImportRing: View {
    private let share: Double?
    private let color: Color
    private let size: Double

    public init(share: Double?, color: Color, size: Double = 64) {
        self.share = share
        self.color = color
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: share ?? 0)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if share == nil {
                ProgressView()
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(share == nil)
        .accessibilityValue(Text(share ?? 0, format: .percent.precision(.fractionLength(0))))
    }

    private var lineWidth: Double { size * 5 / 64 }
}
