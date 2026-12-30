//
//  CloudKeyValueStore+PlaybackSpeed.swift
//  UnwatchedShared
//

import Combine
import Foundation

public extension CloudKeyValueStore {
    static var defaultPlaybackSpeed: Double {
        get {
            let synced = shared.double(forKey: Const.playbackSpeed)
            // pre-sync value, until `SettingsMigration` moves it
            let speed = synced > 0 ? synced : UserDefaults.standard.double(forKey: Const.playbackSpeed)
            return speed > 0 ? speed : 1
        }
        set {
            setAndUpload(newValue, forKey: Const.playbackSpeed)
        }
    }

    /// Speeds set on other devices, delivered on the main queue.
    static var defaultPlaybackSpeedChanges: AnyPublisher<Double, Never> {
        externalChanges(of: Const.playbackSpeed)
            .map { defaultPlaybackSpeed }
            .eraseToAnyPublisher()
    }

    internal static func setAndUpload(_ value: Any, forKey key: String) {
        shared.set(value, forKey: key)
        // otherwise the write can sit in memory until the app is suspended or killed, and never upload
        NSUbiquitousKeyValueStore.default.synchronize()
    }

    /// A key set on another device, delivered on the main queue.
    internal static func externalChanges(of key: String) -> AnyPublisher<Void, Never> {
        NotificationCenter.default
            .publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
            .filter { notification in
                let keys = notification.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String]
                return keys?.contains(key) == true
            }
            .map { _ in }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
}
