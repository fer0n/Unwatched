//
//  SeekNumberLabel.swift
//  UnwatchedShared
//

import SwiftUI

public struct SeekNumberLabel: View {
    /// From the top of the line to the top of the digits, relative to the font size.
    private static let spaceAboveDigits: CGFloat = 0.262

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var newestArrow = 0
    @State private var oldestVisibleArrow = 0

    private let seconds: Double
    private let forward: Bool
    private let size: CGFloat
    private let tapTrigger: Bool

    public init(seconds: Double, forward: Bool, size: CGFloat, tapTrigger: Bool = false) {
        self.seconds = seconds
        self.forward = forward
        self.size = size
        self.tapTrigger = tapTrigger
    }

    public var body: some View {
        let bounds = SeekArrow.bounds
        let unit = size * 1.45 / bounds.width
        let direction: CGFloat = forward ? 1 : -1

        ZStack {
            ForEach(oldestVisibleArrow...newestArrow, id: \.self) { index in
                MovingSeekArrow(
                    isNew: index > 0,
                    isLeaving: index < newestArrow,
                    lineWidth: SeekArrow.lineWidth * unit
                )
                .transition(.identity)
            }
        }
        // overlapping arrows would look brighter
        .compositingGroup()
        .opacity(Const.secondarySymbolOpacity)
        .scaleEffect(x: -direction, y: 1)
        .frame(width: bounds.width * unit, height: bounds.height * unit)
        .overlay(alignment: forward ? .topLeading : .topTrailing) {
            number
                .offset(
                    x: direction * SeekArrow.numberInset * unit,
                    y: SeekArrow.numberTop * unit - fontSize * Self.spaceAboveDigits
                )
        }
        .onChange(of: tapTrigger) {
            guard !reduceMotion else { return }
            withAnimation(MovingSeekArrow.animation) {
                newestArrow += 1
            } completion: {
                oldestVisibleArrow += 1
            }
        }
    }

    private var fontSize: CGFloat {
        size * (seconds.rounded() > 99 ? 0.7 : 0.92)
    }

    private var number: some View {
        Text(verbatim: "\(Int(seconds.rounded()))")
            .font(.system(size: fontSize))
            .fontWeight(.black)
            .fontWidth(.condensed)
            .lineLimit(1)
            .fixedSize()
            .contentTransition(.numericText(value: seconds))
            #if os(watchOS)
            // watchOS ignores fontWidth
            .scaleEffect(x: 0.91, y: 1, anchor: forward ? .leading : .trailing)
            #endif
    }
}

private struct MovingSeekArrow: View {
    // linear, SeekArrow eases
    static let animation = Animation.linear(duration: 0.42)

    let isNew: Bool
    let isLeaving: Bool
    let lineWidth: CGFloat

    @State private var hasEntered = false

    var body: some View {
        SeekArrow(entryProgress: !isNew || hasEntered ? 1 : 0, exitProgress: isLeaving ? 1 : 0)
            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
            .onAppear {
                guard isNew else { return }
                withAnimation(Self.animation) { hasEntered = true }
            }
    }
}

#Preview {
    @Previewable @State var tapTrigger = false

    HStack(spacing: 60) {
        SeekNumberLabel(seconds: 10, forward: false, size: 60, tapTrigger: tapTrigger)
        SeekNumberLabel(seconds: 10, forward: true, size: 60, tapTrigger: tapTrigger)
    }
    .padding(60)
    .contentShape(.rect)
    .onTapGesture { tapTrigger.toggle() }
}
