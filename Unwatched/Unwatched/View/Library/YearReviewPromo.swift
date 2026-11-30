//
//  YearReviewPromo.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

@MainActor
@Observable
final class YearReviewPromo {
    static let shared = YearReviewPromo()
    static let symbol = "party.popper.fill"

    static var isInSeason: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "forceYearReviewSeason") { return true }
        #endif
        let today = Calendar.current.dateComponents([.month, .day], from: .now)
        switch today.month {
        case 12: return (today.day ?? 1) >= seasonStartDay
        case 1: return true
        default: return false
        }
    }

    private static let seasonStartDay = 5

    private var hintDismissedYear = UserDefaults.standard.integer(forKey: Const.yearReviewHintDismissedYear) {
        didSet { UserDefaults.standard.set(hintDismissedYear, forKey: Const.yearReviewHintDismissedYear) }
    }

    private var rowDismissedYear = UserDefaults.standard.integer(forKey: Const.yearReviewRowDismissedYear) {
        didSet { UserDefaults.standard.set(rowDismissedYear, forKey: Const.yearReviewRowDismissedYear) }
    }

    var showsHint: Bool {
        Self.isInSeason && hintDismissedYear != YearReviewVM.defaultYear
    }

    var showsLibraryRow: Bool {
        Self.isInSeason && rowDismissedYear != YearReviewVM.defaultYear
    }

    func dismissHint() {
        guard hintDismissedYear != YearReviewVM.defaultYear else { return }
        hintDismissedYear = YearReviewVM.defaultYear
    }

    func dismissLibraryRow() {
        guard rowDismissedYear != YearReviewVM.defaultYear else { return }
        rowDismissedYear = YearReviewVM.defaultYear
    }
}

extension View {
    /// Closing the recap from anywhere retires the hint for the year.
    func yearReviewCover(isPresented: Binding<Bool>) -> some View {
        #if os(macOS)
        sheet(
            isPresented: isPresented,
            onDismiss: { YearReviewPromo.shared.dismissHint() },
            content: { YearReviewView().frame(width: 420, height: 720) }
        )
        #else
        fullScreenCover(
            isPresented: isPresented,
            onDismiss: { YearReviewPromo.shared.dismissHint() },
            content: { YearReviewView() }
        )
        #endif
    }
}
