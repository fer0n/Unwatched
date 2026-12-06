//
//  StoreRecovery.swift
//  UnwatchedShared
//

import CoreData
import Foundation
import SwiftData

/// SwiftData throws the same error for a store no schema version describes as for a corrupt or
/// locked one, so the store's own metadata decides whether it may be moved aside.
public enum StoreRecovery {
    public enum StoreCheck: Equatable {
        case unknownSchema
        case knownSchema
        case unreadable
    }

    public enum Pending: String {
        case syncOn
        case syncOff
    }

    static let pendingKey = "storeRecoveryPending"
    static let reportKey = "storeRecoveryReport"

    public static func check(
        _ store: URL,
        against schemas: [any VersionedSchema.Type] = UnwatchedMigrationPlan.schemas
    ) -> StoreCheck {
        let metadata: [String: Any]
        do {
            metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: store)
        } catch {
            Log.data.error("StoreRecovery: metadata unreadable: \(error)")
            return .unreadable
        }
        let isKnown = schemas.contains { version in
            NSManagedObjectModel.makeManagedObjectModel(for: version.models)?
                .isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) == true
        }
        return isKnown ? .knownSchema : .unknownSchema
    }

    public static func asideFolder(for store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "Unreadable Library", directoryHint: .isDirectory)
    }

    public static func moveAside(_ store: URL, into folder: URL) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let directory = store.deletingLastPathComponent()
        for name in try storeFileNames(of: store) {
            try fileManager.moveItem(at: directory.appending(path: name), to: folder.appending(path: name))
        }
    }

    /// The store, its `-wal`/`-shm` sidecars and its `_SUPPORT` folder of external data.
    public static func storeFileNames(of store: URL) throws -> [String] {
        let supportDirectory = ".\(store.deletingPathExtension().lastPathComponent)_SUPPORT"
        return try FileManager.default.contentsOfDirectory(atPath: store.deletingLastPathComponent().path)
            .filter { $0.hasPrefix(store.lastPathComponent) || $0 == supportDirectory }
    }

    static var mayRecover: Bool {
        Bundle.main.bundleURL.pathExtension != "appex"
    }

    public static func record(syncWasOn: Bool, defaults: UserDefaults = .standard) {
        let pending: Pending = syncWasOn ? .syncOn : .syncOff
        defaults.set(pending.rawValue, forKey: pendingKey)
        defaults.set(pending.rawValue, forKey: reportKey)
        if !syncWasOn {
            defaults.set(false, forKey: Const.onboardingCompleted)
            defaults.set(false, forKey: Const.onboardingStarted)
            defaults.set(false, forKey: Const.welcomeBackHandled)
        }
    }

    public static var pending: Pending? {
        UserDefaults.standard.string(forKey: pendingKey).flatMap(Pending.init)
    }

    public static func finish() {
        UserDefaults.standard.removeObject(forKey: pendingKey)
    }

    public static func takeReport(defaults: UserDefaults = .standard) -> String? {
        let report = defaults.string(forKey: reportKey)
        defaults.removeObject(forKey: reportKey)
        return report
    }
}
