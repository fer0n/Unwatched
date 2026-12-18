//
//  PlaybackPositionSync.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

/// Newest position of the last `maxRecords` videos; a device only takes one over if it was played after its own
/// last play, pause or seek
@MainActor
final class PlaybackPositionSync {
    static let shared = PlaybackPositionSync()

    private static let publishInterval: TimeInterval = 60
    private static let maxInteractions = 30
    nonisolated static let maxRecords = 20

    struct Record: Codable, Equatable {
        let youtubeId: String
        let seconds: Double
        let playedAt: Date
    }

    private let cloud = NSUbiquitousKeyValueStore.default
    private var lastPublished: Date?
    private var interactions: [String: Date]
    private var seenRecords: [Record] = []

    private init() {
        interactions = UserDefaults.standard.dictionary(forKey: Const.localPlaybackInteractions)
            as? [String: Date] ?? [:]
        seenRecords = cloudRecords()
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: nil,
            queue: .main
        ) { notification in
            let keys = notification.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            guard keys.contains(Const.playbackPositionRecords) || keys.contains(Const.playbackPositionRecord) else {
                return
            }
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            MainActor.assumeIsolated {
                let sync = PlaybackPositionSync.shared
                if reason == NSUbiquitousKeyValueStoreAccountChange {
                    sync.seenRecords = sync.cloudRecords()
                } else {
                    sync.writeBackMissingRecords()
                }
                PlayerManager.shared.applyRemotePosition()
            }
        }
    }

    func noteInteraction(_ youtubeId: String, at date: Date = .now) {
        interactions[youtubeId] = date
        if interactions.count > Self.maxInteractions {
            let newest = interactions.sorted { $0.value > $1.value }.prefix(Self.maxInteractions)
            interactions = Dictionary(uniqueKeysWithValues: Array(newest))
        }
        UserDefaults.standard.set(interactions, forKey: Const.localPlaybackInteractions)
    }

    func publish(_ youtubeId: String, seconds: Double, throttled: Bool) {
        let now = Date.now
        if throttled, let lastPublished, now.timeIntervalSince(lastPublished) < Self.publishInterval {
            return
        }
        // a device whose clock runs ahead mustn't outrank this later play
        let previous = seenRecords.first { $0.youtubeId == youtubeId }?.playedAt ?? .distantPast
        let record = Record(youtubeId: youtubeId, seconds: seconds, playedAt: max(now, previous + 1))
        noteInteraction(youtubeId, at: record.playedAt)
        seenRecords = Self.merge(seenRecords, [record])
        set(seenRecords, forKey: Const.playbackPositionRecords)
        set(record, forKey: Const.playbackPositionRecord)
        lastPublished = now
    }

    func takeRemotePosition(for youtubeId: String) -> Double? {
        guard let record = seenRecords.first(where: { $0.youtubeId == youtubeId }),
              record.playedAt > interactions[youtubeId] ?? .distantPast else {
            return nil
        }
        noteInteraction(youtubeId, at: record.playedAt)
        return record.seconds
    }

    /// Converges: writes only while this device holds records the incoming list lacks
    private func writeBackMissingRecords() {
        let incoming = Self.merge(cloudRecords(), [])
        seenRecords = Self.merge(incoming, seenRecords)
        if seenRecords != incoming {
            set(seenRecords, forKey: Const.playbackPositionRecords)
        }
    }

    /// Includes the legacy single record
    private func cloudRecords() -> [Record] {
        var records: [Record] = decode(Const.playbackPositionRecords) ?? []
        if let legacy: Record = decode(Const.playbackPositionRecord) {
            records.append(legacy)
        }
        return records
    }

    private func decode<T: Decodable>(_ key: String) -> T? {
        cloud.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func set(_ value: some Encodable, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        cloud.set(data, forKey: key)
    }

    /// Newest record per video, newest first; deterministic so all devices agree
    nonisolated static func merge(_ lhs: [Record], _ rhs: [Record], limit: Int = maxRecords) -> [Record] {
        var newest: [String: Record] = [:]
        for record in lhs + rhs {
            if let existing = newest[record.youtubeId], !isNewer(record, than: existing) { continue }
            newest[record.youtubeId] = record
        }
        return Array(newest.values.sorted { isNewer($0, than: $1) }.prefix(limit))
    }

    private nonisolated static func isNewer(_ lhs: Record, than rhs: Record) -> Bool {
        if lhs.playedAt != rhs.playedAt { return lhs.playedAt > rhs.playedAt }
        if lhs.youtubeId != rhs.youtubeId { return lhs.youtubeId > rhs.youtubeId }
        return lhs.seconds > rhs.seconds
    }
}
