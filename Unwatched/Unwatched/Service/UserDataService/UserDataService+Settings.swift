//
//  UserDataService+Settings.swift
//  Unwatched
//

import UnwatchedShared
import OSLog

// MARK: - Settings Management
extension UserDataService {
    static func getSettings() -> [String: AnyCodable] {
        var result = [String: AnyCodable]()
        for (key, _) in Const.settingsDefaults {
            if let value = UserDefaults.standard.object(forKey: key) {
                result[key] = AnyCodable(value)
            } else {
                Log.data.warning("Encoding settings key not set/found: \(key)")
            }
        }
        for (key, _) in Const.syncedSettingsDefaults {
            if let value = CloudKeyValueStore.shared.object(forKey: key) {
                result[key] = AnyCodable(value)
            } else {
                Log.data.warning("Encoding sync settings key not set/found: \(key)")
            }
        }
        return result
    }

    static func restoreSettings(_ settings: [String: AnyCodable]?, includeSynced: Bool = true) {
        guard let settings else {
            return
        }
        removeLocalSettings()
        for (key, value) in settings {
            if Const.syncedSettingsDefaults.contains(where: { $0.key == key }) {
                guard includeSynced else { continue }
                CloudKeyValueStore.shared.set(value.value, forKey: key)
            } else {
                UserDefaults.standard.setValue(value.value, forKey: key)
            }
        }
        // a backup can still carry the legacy skipSponsorSegments toggle
        SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded()
        // ...or the legacy exclude-toggle backup content settings
        migrateBackupContentSettingsIfNeeded()
        migratePodcastCellularSettingIfNeeded()
        migrateMenuOnPlayIfNeeded()
        removeSettingsWithoutControl()
        #if os(iOS) || os(visionOS)
        NotificationManager.ensurePermissionsAreGivenForSettings()
        #endif
        setAppIcon()
    }

    static private func setAppIcon() {
        let rawValue = UserDefaults.standard.object(forKey: Const.themeColor) as? Int
        (rawValue.flatMap(ThemeColor.init) ?? ThemeColor()).setAppIcon()
    }

    /// Removing rather than writing defaults: some settings behave differently while unset
    static func removeLocalSettings(defaults: UserDefaults = .standard) {
        for key in Const.settingsDefaults.keys {
            defaults.removeObject(forKey: key)
        }
    }

    static func removeSettingsWithoutControl(defaults: UserDefaults = .standard) {
        for key in settingsWithoutControl {
            defaults.removeObject(forKey: key)
        }
    }

    static var settingsWithoutControl: [String] {
        #if os(iOS)
        Device.supportsFullscreenControls ? [] : [Const.fullscreenControlsSetting]
        #else
        var keys = [
            Const.playVideoFullscreen,
            Const.hidePlayerPageIndicator,
            Const.enableQueueContextMenu,
            Const.maxAutoTranscriptions
        ]
        #if os(visionOS)
        keys += [Const.lightModeTheme, Const.darkModeTheme]
        #endif
        return keys
        #endif
    }

    /// Non-default settings, used only to build the analytics `SettingsSnapshot`.
    /// String-typed values are deliberately dropped: a snapshot must only ever carry
    /// bool / enum / number values, never free text or secrets (e.g. `skipChapterText`,
    /// `customYoutubeApiKey`).
    static func getNonDefaultSettings(prefixValue: String?) -> [String: String] {
        var result = [String: String]()
        // Check local settings
        for (key, defaultValue) in Const.settingsDefaults {
            if let currentValue = UserDefaults.standard.object(forKey: key) {
                if currentValue is String { continue }
                let currentAnyCodable = AnyCodable(currentValue)
                let defaultAnyCodable = AnyCodable(defaultValue)
                if currentAnyCodable != defaultAnyCodable {
                    result[key] = "\(prefixValue ?? "")\(currentAnyCodable.asString)"
                }
            }
        }
        // Check synced settings
        for (key, defaultValue) in Const.syncedSettingsDefaults {
            if let currentValue = CloudKeyValueStore.shared.object(forKey: key) {
                if currentValue is String { continue }
                let currentAnyCodable = AnyCodable(currentValue)
                let defaultAnyCodable = AnyCodable(defaultValue)
                if currentAnyCodable != defaultAnyCodable {
                    result[key] = "\(prefixValue ?? "")\(currentAnyCodable.asString)"
                }
            }
        }
        return result
    }
}
