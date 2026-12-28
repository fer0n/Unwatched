//
//  StackCountBadge.swift
//  UnwatchedShared
//

import SwiftUI

struct StackCountBadge: View {
    let hiddenCount: Int
    let radius: CGFloat
    let padding: CGFloat

    #if os(tvOS)
    @ScaledMetric private var baseSize = 26
    #else
    @ScaledMetric private var baseSize = 10
    #endif

    private var totalCount: Int { hiddenCount + 1 }

    var body: some View {
        let iconSize = baseSize * 0.85
        let symbolCentering = -0.05 * iconSize
        let downloadIndicatorHeight = baseSize * 1.17
        HStack(spacing: 1) {
            Image(systemName: Const.queueStackSF)
                .font(.system(size: iconSize))
                .offset(y: symbolCentering)
            Text(verbatim: "\(totalCount)")
                .font(.system(size: baseSize * 1.25, weight: .bold))
                .monospacedDigit()
                .fixedSize()
        }
        .frame(height: downloadIndicatorHeight)
        .foregroundStyle(.primary.opacity(0.9))
        .padding(padding)
        .background(.thinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("stackMore \(hiddenCount)")
    }
}
