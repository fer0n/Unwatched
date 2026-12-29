//
//  UserDataService.swift
//  Unwatched
//

import Foundation
import SwiftData
import SwiftUI
import OSLog
import UnwatchedShared

struct UserDataService {
    // saves user data as .unwatchedbackup
    static func exportUserData() throws -> Data {
        var backup = UnwatchedBackup()
        let context = DataProvider.newContext()

        func fetchMapExportable<T: PersistentModel & Exportable>(
            _ model: T.Type,
            _ fetchDesc: FetchDescriptor<T>? = nil,
            prefetching: [PartialKeyPath<T>] = [],
            export: ((T) -> T.ExportType?)? = nil
        ) -> [T.ExportType] {
            // Prefetched relationships load with the fetch. Faulting them in later crashes
            // (SwiftData assertion) if another context deleted the row mid-export.
            var fetch = fetchDesc ?? FetchDescriptor<T>()
            fetch.relationshipKeyPathsForPrefetching = prefetching
            if let items = try? context.fetch(fetch) {
                return items.compactMap { export?($0) ?? $0.toExport }
            }
            return []
        }

        let fetchVideos = getVideoFetchIfMinimal()
        let fetched = fetchMapExportable(Video.self, fetchVideos, prefetching: [\.queueEntry])
        Log.data.info("fetched \(fetched.count)")
        backup.videos = fetched
        if fetchVideos != nil {
            _ = fetchMapExportable(Video.self)
            // Bug: otherwise subscription fails (maybe because it doesn't have the videos ready otherwise?)
            // also happens if subscriptions is called before fetching videos
        }

        if Const.includeStatsInBackup.bool ?? true {
            let stats = try WatchTimeMonth.allEntries(in: context)
            let grouped = Dictionary(grouping: stats, by: { $0.channelId })
            backup.channelStatistics = grouped.map { (key, value) in
                SendableChannelStatistics(
                    channelId: key,
                    channelName: value.lazy.map(\.channelName).first { !$0.isEmpty },
                    entries: value.map {
                        SendableChannelStatistics.Entry(
                            date: $0.date,
                            time: $0.watchTime,
                            finished: $0.finishedCount > 0 ? $0.finishedCount : nil
                        )
                    }
                )
            }
        }
        backup.settings         = getSettings()
        backup.deviceId         = DeviceIdentity.id
        backup.deviceKind       = SyncDeviceKind.current.rawValue
        backup.queueEntries     = fetchMapExportable(QueueEntry.self, prefetching: [\.video])
        backup.inboxEntries     = fetchMapExportable(InboxEntry.self, prefetching: [\.video])
        var subs                = fetchMapExportable(Subscription.self, export: \.toBackupExport)
        subs = subs.map { var sub = $0; sub.persistentId = nil; return sub }
        backup.stacks           = fetchMapExportable(QueueStack.self, prefetching: [\.entries, \.subscription])
        let stackSources        = Set((backup.stacks ?? []).compactMap(\.subscriptionDuplicateKey))
        backup.subscriptions = subs.filter {
            !$0.isArchived || !$0.videosIds.isEmpty || $0.duplicateKey.map(stackSources.contains) == true
        }
        backup.tags             = fetchMapExportable(Tag.self)

        if backup.isEmpty {
            Log.data.info("checkIfBackupEmpty")
            throw UserDataServiceError.noDataToBackupFound
        }

        let encoder = JSONEncoder()
        let json = try encoder.encode(backup)
        return compress(json)
    }

    // backups are zlib-compressed JSON; older backups (and test fixtures) are still plain JSON
    private static let compressionMagic = Data([0x55, 0x57, 0x5a, 0x31]) // "UWZ1"

    private static func compress(_ data: Data) -> Data {
        guard let compressed = try? (data as NSData).compressed(using: .zlib) as Data else {
            return data
        }
        return compressionMagic + compressed
    }

    private static func decompress(_ data: Data) -> Data {
        guard data.starts(with: compressionMagic) else {
            return data
        }
        let payload = data.dropFirst(compressionMagic.count)
        guard let decompressed = try? (payload as NSData).decompressed(using: .zlib) as Data else {
            return data
        }
        return decompressed
    }

    static func getVideoFetchIfMinimal() -> FetchDescriptor<Video>? {
        let includeUnimportantVideos = UserDefaults.standard.object(
            forKey: Const.includeUnimportantVideosInBackup
        ) as? Bool ?? false
        if !includeUnimportantVideos {
            guard let lastWeek = Calendar.current.date(byAdding: .weekOfYear, value: -1, to: Date()) else {
                return nil
            }
            let includeWatched = UserDefaults.standard.object(
                forKey: Const.includeWatchHistoryInBackup
            ) as? Bool ?? true
            Log.data.info("returning fetch")
            return FetchDescriptor<Video>(predicate: #Predicate {
                $0.bookmarkedDate != nil
                    || (includeWatched && $0.watchedDate != nil)
                    || $0.queueEntry != nil
                    || $0.inboxEntry != nil
                    || ($0.publishedDate ?? lastWeek) > lastWeek
            })
        }
        return nil
    }

    static func restoreVideoData(from backup: UnwatchedBackup, mode: BackupRestorer.Mode) async throws {
        try await RestoreActor().restore(backup, mode: mode)
        UserDefaults.standard.set(Date.now, forKey: Const.cleanupPendingSinceRestore)
    }

    static func exportFile() throws -> Data {
        do {
            return try UserDataService.exportUserData()
        } catch {
            Log.data.error("couldn't export: \(error)")
            throw error
        }
    }

    @MainActor
    static func getBackupFileName(manual: Bool = false) -> String {
        let deviceName = Device.deviceName
        return self.getFileName(deviceName, manual: manual)
    }

    static func saveToIcloud(manual: Bool = false) -> Task<(), Error> {
        return Task {
            let filename = await MainActor.run {
                self.getBackupFileName(manual: manual)
            }
            do {
                guard let directory = getBackupsDirectory()?.appendingPathComponent(filename) else {
                    throw UserDataServiceError.directoryError
                }
                let data = try SuspensionGuard.run("backup") { try self.exportFile() }
                try data.write(to: directory)
            } catch {
                Log.data.error("saveToIcloud: \(error)")
                throw error
            }
        }
    }

    @discardableResult
    static func autoDeleteBackups() async -> Int {
        await Task.detached(priority: .utility) {
            let files = getFilesToDelete()
            for file in files {
                deleteFile(file)
            }
            return files.count
        }.value
    }

    static func getFilesToDelete() -> [URL] {
        guard let directory = getBackupsDirectory(createIfMissing: false) else {
            return []
        }
        do {
            let fileNames = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            let files = fileNames.map { directory.appendingPathComponent($0) }

            let toDelete = filterOutKeeperFiles(files)
            Log.data.info("deleting: \(toDelete.count) files")
            return toDelete
        } catch {
            Log.data.error("getFilesToDelete: \(error)")
            return []
        }
    }

    static func filterOutKeeperFiles(_ files: [URL]) -> [URL] {
        let calendar = Calendar.current
        let now = Date()
        let oneWeekAgo = calendar.date(byAdding: .weekOfYear, value: -1, to: now)!
        let halfYearAgo = calendar.date(byAdding: .month, value: -6, to: now)!
        let oneYearAgo = calendar.date(byAdding: .year, value: -1, to: now)!

        var manualFiles = [URL]()
        var lastWeekFiles = [URL]()
        var weeklyBuckets = [String: URL]()
        var monthlyBuckets = [String: URL]()
        var halfYearlyBuckets = [String: URL]()

        func bucketKey(_ date: Date, _ component: Calendar.Component) -> String {
            let year = calendar.component(.year, from: date)
            let value = calendar.component(component, from: date)
            return "\(year)-\(value)"
        }

        for file in files {
            if isManualBackup(file) {
                manualFiles.append(file)
                continue
            }

            let creationDate = file.creationDate

            if creationDate >= oneWeekAgo {
                lastWeekFiles.append(file)
            } else if creationDate >= halfYearAgo {
                let key = bucketKey(creationDate, .weekOfYear)
                if weeklyBuckets[key] == nil {
                    weeklyBuckets[key] = file
                }
            } else if creationDate >= oneYearAgo {
                let key = bucketKey(creationDate, .month)
                if monthlyBuckets[key] == nil {
                    monthlyBuckets[key] = file
                }
            } else {
                let year = calendar.component(.year, from: creationDate)
                let half = calendar.component(.month, from: creationDate) <= 6 ? 1 : 2
                let key = "\(year)-\(half)"
                if halfYearlyBuckets[key] == nil {
                    halfYearlyBuckets[key] = file
                }
            }
        }
        let keepers = manualFiles + lastWeekFiles
            + Array(weeklyBuckets.values) + Array(monthlyBuckets.values) + Array(halfYearlyBuckets.values)
        return files.filter { !keepers.contains($0) }
    }

    static func deleteFile(_ filepath: URL) {
        do {
            try FileManager.default.removeItem(at: filepath)
        } catch {
            Log.data.error("deleteFile: \(error)")
        }
    }

    static func getBackupsDirectory(createIfMissing: Bool = true) -> URL? {
        if let containerUrl = FileManager.default.url(
            forUbiquityContainerIdentifier: nil
        )?.appendingPathComponent("Documents/Backups") {
            Log.data.info("containerUrl \(containerUrl)")
            if !FileManager.default.fileExists(atPath: containerUrl.path, isDirectory: nil) {
                guard createIfMissing else {
                    Log.data.info("backupsDirectory: doesn't exist")
                    return nil
                }
                do {
                    Log.data.info("create directory")
                    try FileManager.default.createDirectory(
                        at: containerUrl, withIntermediateDirectories: true, attributes: nil
                    )
                } catch {
                    Log.data.error("\(error.localizedDescription)")
                }
            }
            return containerUrl
        }
        Log.data.info("backupsDirectory: nil")
        return nil
    }

    static func clearMemory() {
        Log.data.info("clearMemory")
        Task { @MainActor in
            BrowserManager.shared.releaseWebView()
            await ImageCacheManager.shared.clearMemory()
        }
    }
}

extension UserDataService {
    static func decodeBackup(_ data: Data) throws -> UnwatchedBackup {
        try JSONDecoder().decode(UnwatchedBackup.self, from: decompress(data))
    }

    static func decodeBackupSummary(_ data: Data) throws -> BackupSummary {
        try JSONDecoder().decode(BackupSummary.self, from: decompress(data))
    }

    /// Only adds to what is there, for previews and tests.
    static func importBackup(_ data: Data) {
        Log.data.info("importBackup, userdataservice")
        do {
            let backup = try decodeBackup(data)
            restoreSettings(backup.settings)
            var restorer = BackupRestorer(context: DataProvider.newContext(), mode: .addMissing)
            try restorer.restore(backup)
        } catch {
            Log.data.error("error decoding: \(error)")
            Signal.error("backupRestoreFailed")
        }
    }
}

struct UnwatchedBackup: Codable {
    var settings: [String: AnyCodable]? = [:]
    var subscriptions   = [SendableSubscription]()
    var tags: [SendableTag]? = []
    var videos          = [SendableVideo]()
    var queueEntries    = [SendableQueueEntry]()
    var inboxEntries    = [SendableInboxEntry]()
    var stacks: [SendableQueueStack]?
    var channelStatistics: [SendableChannelStatistics]? = []
    var deviceId: String?
    var deviceKind: String?

    var watchEntries    = [SendableWatchEntry]() // Legacy

    var isEmpty: Bool {
        videos.isEmpty
            && queueEntries.isEmpty
            && watchEntries.isEmpty
            && inboxEntries.isEmpty
            && subscriptions.isEmpty
            && (settings?.isEmpty ?? true)
    }
}

extension UnwatchedBackup {
    enum CodingKeys: String, CodingKey {
        case settings, subscriptions, tags, videos, queueEntries, inboxEntries, stacks, channelStatistics,
             deviceId, deviceKind, watchEntries
    }

    /// One unreadable row is skipped so it can't make the whole backup unrestorable.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        settings = try container.decodeIfPresent([String: Lossy<AnyCodable>].self, forKey: .settings)?
            .compactMapValues { $0.value }
        subscriptions = try Self.lossy(container, .subscriptions)
        tags = try Self.lossyIfPresent(container, .tags)
        videos = try Self.lossy(container, .videos)
        queueEntries = try Self.lossy(container, .queueEntries)
        inboxEntries = try Self.lossy(container, .inboxEntries)
        stacks = try Self.lossyIfPresent(container, .stacks)
        channelStatistics = try Self.lossyIfPresent(container, .channelStatistics)
        deviceId = try? container.decodeIfPresent(String.self, forKey: .deviceId)
        deviceKind = try? container.decodeIfPresent(String.self, forKey: .deviceKind)
        watchEntries = try Self.lossy(container, .watchEntries)
    }

    private static func lossy<T: Decodable>(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) throws -> [T] {
        try readable(container.decode([Lossy<T>].self, forKey: key), key)
    }

    private static func lossyIfPresent<T: Decodable>(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) throws -> [T]? {
        try container.decodeIfPresent([Lossy<T>].self, forKey: key).map { readable($0, key) }
    }

    private static func readable<T>(_ rows: [Lossy<T>], _ key: CodingKeys) -> [T] {
        for (index, row) in rows.enumerated() {
            if let error = row.error {
                Log.data.error("backup: skipped unreadable \(key.stringValue)[\(index)]: \(error)")
            }
        }
        return rows.compactMap(\.value)
    }
}

struct Lossy<T: Decodable>: Decodable {
    let value: T?
    let error: Error?

    init(from decoder: Decoder) throws {
        do {
            value = try T(from: decoder)
            error = nil
        } catch {
            value = nil
            self.error = error
        }
    }
}
