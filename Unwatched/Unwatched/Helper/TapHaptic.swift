//
//  TapHaptic.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Unlike `sensoryFeedback`, doesn't wait for the next view update
@MainActor
enum TapHaptic {
    #if os(iOS)
    private static let generator = UIImpactFeedbackGenerator()
    #endif

    static func play(mutingSheetHaptics: Bool = false) {
        #if os(iOS)
        generator.impactOccurred(intensity: Const.hapticIntensity)
        if mutingSheetHaptics {
            SheetPositionReader.shared.muteHapticsAfterTap()
        }
        #endif
    }
}
