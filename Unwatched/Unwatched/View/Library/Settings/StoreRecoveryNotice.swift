//
//  StoreRecoveryNotice.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct StoreRecoveryNoticeModifier: ViewModifier {
    @State private var showNotice = false

    func body(content: Content) -> some View {
        content
            .task {
                showNotice = StoreRecovery.pending == .syncOn
            }
            .alert("storeRecoverySyncTitle", isPresented: $showNotice) {
                Button("ok", role: .cancel) {
                    StoreRecovery.finish()
                }
            } message: {
                Text("storeRecoverySyncBody")
            }
    }
}

extension View {
    func storeRecoveryNotice() -> some View {
        modifier(StoreRecoveryNoticeModifier())
    }
}
