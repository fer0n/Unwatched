//
//  ClearAllInboxEntriesButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared
import SwiftData

struct ClearAllInboxEntriesButton: View {
    @Environment(\.modelContext) var modelContext

    var willClearAll: () -> Void

    var body: some View {
        ClearAllMediaButton(clearAll: clearAll)
    }

    func clearAll() {
        willClearAll()
        withAnimation {
            VideoService.clearAllInboxEntries(modelContext)
        }
    }
}
