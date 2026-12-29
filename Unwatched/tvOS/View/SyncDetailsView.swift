//
//  SyncDetailsView.swift
//  UnwatchedTV
//

import SwiftUI
import UnwatchedShared

struct SyncDetailsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 40) {
            Text("icloudSync")
                .font(.title3)
            SyncCountsView()
            Text("syncCountsFooter")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("close") {
                dismiss()
            }
        }
        .frame(maxWidth: 800)
        .padding(60)
    }
}

#Preview {
    SyncDetailsView()
        .environment(SyncProgress())
}
