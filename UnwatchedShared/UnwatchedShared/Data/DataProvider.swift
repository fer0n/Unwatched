//
//  DataController.swift
//  Unwatched
//

import SwiftData
import OSLog

public extension ProcessInfo {
    var isXcodePreview: Bool {
        environment["XCODE_RUNNING_FOR_PREVIEWS"] != nil
    }
}

public final class DataProvider: Sendable {
    public static let shared = DataProvider()

    /// Shared between the main app and `UnwatchedShareExtension` so the extension can read/write
    /// the same SwiftData store without launching the app.
    static let appGroupIdentifier = "group.com.pentlandFirth.Unwatched"

    #if os(macOS)
    private static let groupContainer: ModelConfiguration.GroupContainer = .none

    public static func takeMacStoreMigrationOutcome() -> MacAppGroupMigration.Outcome? {
        MacAppGroupMigration.takeOutcome()
    }
    #else
    /// Whether the running target actually has the App Group entitlement — tvOS/other targets
    /// don't, so `groupContainer` below falls back to SwiftData's own default (non-shared)
    /// location there instead of failing to resolve the group.
    private static var hasAppGroupEntitlement: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier) != nil
    }

    /// SwiftData has a built-in mechanism for exactly this — persisting to (and migrating an
    /// existing store into) an App Group container — via `ModelConfiguration.groupContainer`.
    /// Per Apple's guidance ("Adopting SwiftData for a Core Data app"): "For an app that has the
    /// application-groups entitlement, it persists the data store to the root directory of the
    /// app group container. For apps that evolve from a version that doesn't have any app group
    /// container to a version that has one, SwiftData copies the existing store to the app group
    /// container" — automatically, with no application code needed. Passing an explicit `url:` to
    /// `ModelConfiguration` (the previous approach here) bypasses this entirely, since it skips
    /// SwiftData's own default-location resolution — which is what triggers the automatic copy.
    private static var groupContainer: ModelConfiguration.GroupContainer {
        hasAppGroupEntitlement ? .identifier(appGroupIdentifier) : .none
    }
    #endif

    public let container: ModelContainer
    public let openFailure: StoreRecovery.Failure?

    init() {
        let opened = Self.openContainer()
        container = opened.container
        openFailure = opened.failure
    }

    private static func openContainer() -> (container: ModelContainer, failure: StoreRecovery.Failure?) {
        LaunchTrace.mark(LaunchTrace.Phase.containerBegin)
        let hold = SuspensionGuard("openStore")
        defer { hold.end() }
        Log.data.info("getModelContainer")
        let enableIcloudSync = isIcloudSyncEnabled

        #if DEBUG
        if CommandLine.arguments.contains("enable-testing") || ProcessInfo.processInfo.isXcodePreview {
            return (DataProvider.previewContainer, nil)
        }
        #endif

        SettingsMigration.run()
        #if os(macOS)
        MacAppGroupMigration.handleSkippedMigration()
        #endif

        let opened: (container: ModelContainer, failure: StoreRecovery.Failure?)
        do {
            opened = (try openStore(enableIcloudSync: enableIcloudSync), nil)
        } catch {
            opened = handleOpenFailure(error, enableIcloudSync: enableIcloudSync)
        }
        LaunchTrace.mark(LaunchTrace.Phase.containerEnd)
        let container = opened.container
        Task { @MainActor in
            DataProvider.migrationWorkaround(container.mainContext)
        }
        return opened
    }

    private static var isIcloudSyncEnabled: Bool {
        #if os(tvOS)
        // No settings screen to turn sync on, and the store is only ever a mirror of what the
        // phone put in iCloud — without sync there would be nothing to show.
        true
        #elseif os(watchOS)
        // Mirroring the phone's whole store takes hours, so it is opt-in: until it is on, the
        // watch runs off the queue snapshot in `quickContainer` instead.
        UserDefaults.standard.bool(forKey: Const.watchFullSync)
        #else
        UserDefaults.standard.bool(forKey: Const.enableIcloudSync)
        #endif
    }

    private static var storeURL: URL {
        storeConfiguration(enableIcloudSync: false).url
    }

    private static func storeConfiguration(enableIcloudSync: Bool) -> ModelConfiguration {
        ModelConfiguration(
            schema: DataProvider.schema,
            groupContainer: DataProvider.groupContainer,
            cloudKitDatabase: enableIcloudSync ? .private("iCloud.com.pentlandFirth.Unwatched") : .none
        )
    }

    private static func openStore(enableIcloudSync: Bool) throws -> ModelContainer {
        Log.data.info("getModelContainer: config set")
        do {
            return try ModelContainer(
                for: DataProvider.schema,
                migrationPlan: UnwatchedMigrationPlan.self,
                configurations: [storeConfiguration(enableIcloudSync: enableIcloudSync)]
            )
        } catch {
            Log.data.error("getModelContainer error: \(error)")

            // workaround for migration (disable sync for initial launch)
            Log.data.info("getModelContainer: fallback")
            return try openLocalStore()
        }
    }

    private static func openLocalStore() throws -> ModelContainer {
        try ModelContainer(
            for: schema,
            migrationPlan: UnwatchedMigrationPlan.self,
            configurations: [storeConfiguration(enableIcloudSync: false)]
        )
    }

    private static func handleOpenFailure(
        _ error: any Error,
        enableIcloudSync: Bool
    ) -> (container: ModelContainer, failure: StoreRecovery.Failure?) {
        let failure = StoreRecovery.Failure(error, store: storeURL)
        Log.data.error("getModelContainer failed, store \(failure.store.rawValue): \(failure.error)")
        guard StoreRecovery.mayRecover else {
            fatalError("Could not create ModelContainer: \(error)")
        }
        if failure.store == .unknownSchema, let recovered = recoverUnknownSchema(enableIcloudSync: enableIcloudSync) {
            StoreRecovery.recordFailure(failure, outcome: .movedAside)
            return (recovered, nil)
        }
        #if os(tvOS) || os(watchOS)
        fatalError("Could not create ModelContainer: \(error)")
        #else
        StoreRecovery.recordFailure(failure, outcome: .errorScreen)
        return (makeUnavailableContainer(), failure)
        #endif
    }

    private static func recoverUnknownSchema(enableIcloudSync: Bool) -> ModelContainer? {
        do {
            try setStoreAside(syncWasOn: enableIcloudSync)
            Log.data.error("getModelContainer: unknown schema, moved the store aside")
            return try openStore(enableIcloudSync: enableIcloudSync)
        } catch {
            Log.data.error("getModelContainer: recovery failed: \(error)")
            return nil
        }
    }

    public static func setStoreAside(syncWasOn: Bool? = nil) throws {
        let store = storeURL
        let folder = StoreRecovery.asideFolder(for: store)
        try? FileManager.default.removeItem(at: folder)
        // SwiftData would copy the pre-app-group store into the freed spot
        let appContainerStore = ModelConfiguration(groupContainer: .none, cloudKitDatabase: .none).url
        if appContainerStore != store, FileManager.default.fileExists(atPath: appContainerStore.path) {
            try StoreRecovery.moveAside(appContainerStore, into: folder.appending(path: "App Container"))
        }
        try StoreRecovery.moveAside(store, into: folder)
        #if !os(tvOS) && !os(watchOS)
        StoreRecovery.record(syncWasOn: syncWasOn ?? isIcloudSyncEnabled)
        #endif
    }

    public static func probeStore() -> StoreRecovery.Failure? {
        do {
            _ = try openLocalStore()
            return nil
        } catch {
            return StoreRecovery.Failure(error, store: storeURL)
        }
    }

    private static func makeUnavailableContainer() -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not create the stand-in ModelContainer: \(error)")
        }
    }

    /// Applies video placements that `migrateV1p6toV1p7` collected but never got to write back.
    ///
    /// Runs on both container paths, not just the fallback: the stage's `didMigrate` can be
    /// skipped while the container itself opens fine (https://developer.apple.com/forums/thread/775060),
    /// so a successful open is no evidence the stage completed. No-op once the placements are gone.
    private static func migrationWorkaround(_ context: ModelContext) {
        if !UnwatchedMigrationPlan.subPlaceVideosIn.isEmpty {
            UnwatchedMigrationPlan.migrateV1p6toV1p7DidMigrate(context)
        }
    }

    #if os(watchOS)
    /// The queue snapshot the phone hands over, in a store of its own so those rows can never be
    /// exported once full sync is switched on.
    public static let quickContainer: ModelContainer = {
        let storeURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("watchQuickQueue.sqlite")
        let config = ModelConfiguration(schema: DataProvider.schema, url: storeURL, cloudKitDatabase: .none)

        do {
            return try ModelContainer(for: DataProvider.schema, configurations: [config])
        } catch {
            Log.data.error("Could not open the quick queue store, discarding it: \(error)")
            DataProvider.removeStore(at: storeURL)
            do {
                return try ModelContainer(for: DataProvider.schema, configurations: [config])
            } catch {
                fatalError("Could not create the quick queue ModelContainer: \(error)")
            }
        }
    }()
    #endif

    public let localCacheContainer: ModelContainer = {
        let hold = SuspensionGuard("openImageCache")
        defer { hold.end() }
        let schema = Schema(DataProvider.cacheEntries)
        let fileName = "imageCache.sqlite"

        // Shared with `UnwatchedShareExtension` (same reasoning as `groupContainer` above) so
        // images cached by one target are visible to the other, instead of each target
        // maintaining its own separate, never-synced `imageCache.sqlite`. Falls back to the
        // per-target sandbox location on targets without the entitlement (tvOS, previews, …).
        let storeURL: URL
        #if os(macOS)
        storeURL = URL.applicationSupportDirectory.appending(path: fileName)
        #else
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: DataProvider.appGroupIdentifier
        ) {
            storeURL = groupURL.appendingPathComponent(fileName)
        } else {
            #if os(tvOS) || os(watchOS)
            storeURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!.appendingPathComponent(fileName)
            #else
            storeURL = URL.documentsDirectory.appending(path: fileName)
            #endif
        }
        #endif

        let config = ModelConfiguration(
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )

        do {
            return try ModelContainer(
                for: schema,
                migrationPlan: CachedImageMigrationPlan.self,
                configurations: [config]
            )
        } catch {
            // Purely derived data, so a store that won't open is worth discarding rather than
            // crashing on: a store written by a newer schema can't migrate back, and on tvOS the
            // system may leave a partially purged store behind in Library/Caches.
            Log.data.error("Could not open CachedImage store, discarding it: \(error)")
            DataProvider.removeStore(at: storeURL)

            do {
                return try ModelContainer(
                    for: schema,
                    migrationPlan: CachedImageMigrationPlan.self,
                    configurations: [config]
                )
            } catch {
                fatalError("Could not create CachedImage ModelContainer: \(error)")
            }
        }
    }()

    private static func removeStore(at url: URL) {
        let directory = url.deletingLastPathComponent()
        for name in (try? StoreRecovery.storeFileNames(of: url)) ?? [] {
            do {
                try FileManager.default.removeItem(at: directory.appending(path: name))
            } catch {
                Log.data.error("Could not remove \(name): \(error)")
            }
        }
    }

    public static func newContext() -> ModelContext {
        ModelContext(shared.container)
    }

    /// Owns the one context every background data actor writes through, see `SharedContextActor`.
    public static let writeExecutor = DefaultSerialModelExecutor(modelContext: newContext())

    @MainActor
    public static var mainContext: ModelContext {
        shared.container.mainContext
    }

    public static let dbEntries: [any PersistentModel.Type] = [
        Video.self,
        Subscription.self,
        QueueEntry.self,
        InboxEntry.self,
        Chapter.self,
        WatchTimeEntry.self,
        Tag.self,
        QueueStack.self,
        ChapterSet.self,
        WatchTimeMonth.self
    ]

    public static let schema = Schema(DataProvider.dbEntries)

    public static let cacheEntries = CachedImageSchemaV2p6.models

    public static let previewContainer: ModelContainer = {
        var sharedModelContainer: ModelContainer = {
            let schema = Schema(DataProvider.dbEntries)
            let modelConfiguration = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )

            do {
                return try ModelContainer(for: schema, configurations: [modelConfiguration])
            } catch {
                fatalError("Could not create preview ModelContainer: \(error)")
            }
        }()
        return sharedModelContainer
    }()
}
