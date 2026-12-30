//
//  CloudKeyValueStore+TrimSilence.swift
//  UnwatchedShared
//

import Combine
import Foundation

public extension CloudKeyValueStore {
    static var trimSilence: Bool {
        get {
            // pre-sync value, until `SettingsMigration` moves it
            shared.object(forKey: Const.trimSilence) as? Bool
                ?? UserDefaults.standard.bool(forKey: Const.trimSilence)
        }
        set {
            setAndUpload(newValue, forKey: Const.trimSilence)
        }
    }

    /// Set on another device, delivered on the main queue.
    static var trimSilenceChanges: AnyPublisher<Bool, Never> {
        externalChanges(of: Const.trimSilence)
            .map { trimSilence }
            .eraseToAnyPublisher()
    }
}
