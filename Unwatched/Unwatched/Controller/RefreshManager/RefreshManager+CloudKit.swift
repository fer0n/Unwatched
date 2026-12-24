//
//  RefreshManager+CloudKit.swift
//  Unwatched
//

import Foundation
import OSLog
import CoreData
import SwiftData
import UnwatchedShared

extension RefreshManager {
    func setupCloudKitListener() {
        guard enableIcloudSync, cancellables.isEmpty else {
            return
        }

        Log.sync.info("iCloud sync: Setting up sync notification")
        NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .sink { [weak self] notification in
                guard let self,
                      let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                        as? NSPersistentCloudKitContainer.Event else {
                    return
                }

                syncDoneTask?.cancel()
                if event.endDate == nil {
                    Task { @MainActor in
                        if !self.isSyncingIcloud {
                            self.isSyncingIcloud = true
                            self.syncStartedAt = .now
                        }
                    }
                } else {
                    let isImport = event.type == .import
                    let startDate = event.startDate
                    syncDoneTask = Task {
                        if isImport {
                            self.syncIncludedImport = true
                            self.lastImportStart = startDate
                        }
                        do {
                            try await Task.sleep(for: .seconds(3))
                            await self.handleIcloudSyncDone()
                        } catch { }
                    }
                }
            }
            .store(in: &cancellables)
    }

    func cancelCloudKitListener() {
        Log.sync.info("iCloud sync: cancelling sync notification")
        cancellables.removeAll()
        clearSyncState()
    }

    func handleIcloudSyncDone() async {
        Log.sync.info("iCloud sync: handleIcloudSyncDone")
        let includedImport = syncIncludedImport
        clearSyncState()
        PlayerManager.shared.handlePotentialUpdate()
        HistoryMaintenance.pruneConsumedHistoryIfDue()
        let importMayHaveDuplicates = autoRefreshIgnoresSync && includedImport
        if hasImportedSinceRestore {
            await cleanupAfterRestore()
        } else if pendingQuickCleanup || importMayHaveDuplicates {
            await quickCleanup()
        }
        if !autoRefreshIgnoresSync {
            await executeAutoRefresh()
        }
    }

    func cleanup(
        hardRefresh: Bool
    ) async {
        if hardRefresh {
            let task = CleanupService.cleanupDuplicatesAndInboxDate(quickCheck: false, videoOnly: false)
            _ = await task.value
        } else {
            await quickCleanup()
        }
    }

    private var hasImportedSinceRestore: Bool {
        guard let restoreDate = UserDefaults.standard.object(forKey: Const.cleanupPendingSinceRestore) as? Date,
              let lastImportStart else {
            return false
        }
        return lastImportStart > restoreDate
    }

    /// The quick cleanup only checks recent videos.
    private func cleanupAfterRestore() async {
        Log.sync.info("cleanupAfterRestore")
        pendingQuickCleanup = false
        await cleanup(hardRefresh: true)
        UserDefaults.standard.removeObject(forKey: Const.cleanupPendingSinceRestore)
    }

    private func quickCleanup() async {
        guard enableIcloudSync else {
            return
        }
        guard !shouldDeferForSync else {
            Log.sync.info("quickCleanup deferred, iCloud sync in progress")
            pendingQuickCleanup = true
            return
        }
        pendingQuickCleanup = false
        Log.sync.info("quickCleanup")

        let task = CleanupService.cleanupDuplicatesAndInboxDate(quickCheck: true)
        _ = await task.value
    }
}
