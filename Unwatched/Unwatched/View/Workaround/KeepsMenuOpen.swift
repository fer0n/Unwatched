//
//  KeepsMenuOpen.swift
//  Unwatched
//

import SwiftUI

extension View {
    @ViewBuilder
    func keepsMenuOpen(_ isOn: Bool = true) -> some View {
        #if os(macOS)
        self
        #else
        menuActionDismissBehavior(isOn ? .disabled : .automatic)
        #endif
    }
}
