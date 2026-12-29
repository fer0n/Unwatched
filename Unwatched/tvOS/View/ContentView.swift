//
//  ContentView.swift
//  UnwatchedTV
//

import SwiftUI
import SwiftData
import UnwatchedShared

struct ContentView: View {
    @State var imageManager = ImageCacheManager()
    @State var progress = SyncProgress()
    @Environment(SyncManager.self) private var syncer
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            QueueGridView()
                .tabItem {
                    Label("queue", systemImage: "rectangle.stack")
                }
            TvSettingsView()
                .tabItem {
                    Label("settings", systemImage: Const.settingsViewSF)
                }
        }
        .environment(imageManager)
        .environment(progress)
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            NSUbiquitousKeyValueStore.default.synchronize()
            await progress.track(in: modelContext.container)
        }
        .onChange(of: isFirstSyncDone) { _, isDone in
            guard isDone else { return }
            UserDefaults.standard.set(true, forKey: Const.syncTotalsCaughtUp)
        }
    }

    private var isFirstSyncDone: Bool {
        guard !SyncTotals.installHasCaughtUp, progress.counts.total > 0 else { return false }
        if let totals = SyncTotals.published, !progress.hasCaughtUp(with: totals) { return false }
        return !progress.isImporting(isSyncing: syncer.isSyncing)
    }
}

#Preview {
    ContentView()
        .environment(ImageCacheManager())
        .environment(SyncManager())
        .modelContainer(DataProvider.previewContainerFilled)
}
