//
//  EmptyView.swift
//  UnwatchedTV
//

import SwiftUI
import UnwatchedShared
import SwiftData

struct EmptyQueueView: View {
    @Environment(SyncManager.self) private var syncer
    @Environment(SyncProgress.self) private var progress

    var body: some View {
        let totals = SyncTotals.published
        let isImporting = !SyncTotals.installHasCaughtUp && progress.isImporting(isSyncing: syncer.isSyncing)
        Group {
            if isImporting {
                importingContent(share: progress.pendingShare(of: totals))
            } else {
                emptyContent
            }
        }
        .frame(maxWidth: 600)
        .animation(.default, value: isImporting)
    }

    private func importingContent(share: Double?) -> some View {
        VStack(spacing: 20) {
            SyncImportRing(share: share, color: ThemeColor.defaultTheme.color, size: 110)
                .padding(.bottom, 10)

            Text("syncImportTitle")
                .font(.title3)

            Text("syncImportDescription")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var emptyContent: some View {
        VStack(spacing: 20) {
            Image(systemName: "cloud.fill")
                .font(.title)

            Text("videosUnavailable")
                .font(.title3)
                .padding(.bottom, 5)

            Text("videosUnavailableDescription")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            SyncStatusLabel()
                .font(.caption)
                .padding(.top, 10)

            #if DEBUG
            AddTestDataButton()
            #endif
        }
    }
}

struct AddTestDataButton: View {
    @Environment(\.modelContext) var modelContext

    var body: some View {
        Button {
            fillData()
        } label: {
            HStack(spacing: 20) {
                Image(systemName: "plus")
                Text(verbatim: "Test Data")
            }
        }
    }

    func fillData() {
        DataProvider.fillWithTestData(modelContext)
    }
}

#Preview {
    EmptyQueueView()
        .environment(SyncManager())
        .environment(SyncProgress())
}
