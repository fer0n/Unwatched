//
//  YearReviewLibraryRow.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct YearReviewLibraryRow: View {
    @AppStorage(Const.themeColor) private var theme = ThemeColor()
    @State private var showReview = false
    @ScaledMetric(relativeTo: .largeTitle) private var yearSize = 44

    var body: some View {
        Button {
            showReview = true
        } label: {
            HStack(spacing: 16) {
                Image(systemName: YearReviewPromo.symbol)
                    .font(.largeTitle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: -4) {
                    Text(verbatim: String(YearReviewVM.defaultYear))
                        .font(.system(size: yearSize, weight: .heavy))
                    Text("yearReview")
                        .fontWeight(.semibold)
                }
                .padding(.top, -yearSize * 0.15)
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            dismissButton
        }
        .foregroundStyle(theme.darkContrastColor)
        .listRowInsets(.vertical, 16)
        .listRowBackground(Rectangle().fill(theme.darkColor.gradient))
        .yearReviewCover(isPresented: $showReview)
    }

    private var dismissButton: some View {
        Button {
            withAnimation {
                YearReviewPromo.shared.dismissLibraryRow()
            }
        } label: {
            Image(systemName: "xmark")
                .font(.footnote)
                .fontWeight(.bold)
                .opacity(0.7)
                .padding(10)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("dismissHint")
        .padding(.trailing, -10)
    }
}
