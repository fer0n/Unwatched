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
        resetDefaultSettingsIfNeeded()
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
        #if os(iOS)
        NotificationManager.ensurePermissionsAreGivenForSettings()
        #endif
        setAppIconIfNeeded(settings)
    }

    /// Folds the legacy exclude-toggle keys into their inverted `include...InBackup`
    /// counterparts. Only migrates when the legacy key is actually set — an untouched
    /// toggle already resolves to the right default under its new name.
    static func migrateBackupContentSettingsIfNeeded(defaults: UserDefaults = .standard) {
        migrateInvertedBool(legacyKey: Const.legacyExcludeWatchHistoryInBackup,
                            newKey: Const.includeWatchHistoryInBackup,
                            defaults: defaults)
        migrateInvertedBool(legacyKey: Const.legacyExcludeStatsInBackup,
                            newKey: Const.includeStatsInBackup,
                            defaults: defaults)
        migrateInvertedBool(legacyKey: Const.legacyMinimalBackups,
                            newKey: Const.includeUnimportantVideosInBackup,
                            defaults: defaults)
    }

    static func migrateKeepMediaSettingsIfNeeded(
        store: KeyValueStoring = CloudKeyValueStore.shared,
        defaults: UserDefaults = .standard
    ) {
        for key in [Const.autoDeleteWatchedVideos, Const.autoDeleteOrphanedVideos, Const.autoDeleteInboxVideosLimit] {
            guard let legacyValue = defaults.object(forKey: key) as? Int else {
                continue
            }
            if legacyValue > 0 && store.object(forKey: key) == nil {
                store.set(Int64(legacyValue), forKey: key)
            }
            defaults.removeObject(forKey: key)
        }
    }

    static func migratePodcastCellularSettingIfNeeded(defaults: UserDefaults = .standard) {
        guard let legacyValue = defaults.object(forKey: Const.legacyPodcastDownloadOnCellular) as? Bool else {
            return
        }
        defaults.set(legacyValue ? -1 : 0, forKey: Const.podcastDownloadCellularHours)
        defaults.removeObject(forKey: Const.legacyPodcastDownloadOnCellular)
    }

    /// A stored legacy `true` was chosen explicitly, so it stays `.hide`; backups can bring unsupported options
    static func migrateMenuOnPlayIfNeeded(defaults: UserDefaults = .standard) {
        if let legacyValue = defaults.object(forKey: Const.legacyHideMenuOnPlay) as? Bool {
            let value: MenuOnPlay = legacyValue ? .hide : .nothing
            defaults.set(value.rawValue, forKey: Const.menuOnPlay)
            defaults.removeObject(forKey: Const.legacyHideMenuOnPlay)
        }
        if let rawValue = defaults.object(forKey: Const.menuOnPlay) as? Int {
            let value = MenuOnPlay(rawValue: rawValue)?.supported ?? .defaultValue
            if value.rawValue != rawValue {
                defaults.set(value.rawValue, forKey: Const.menuOnPlay)
            }
        }
    }

    /// The primary icon was teal until blue became the default theme. Users who picked teal
    /// themselves keep it, which now needs the teal alternate icon.
    static func migrateTealAppIconIfNeeded(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Const.tealAppIconMigrated) else {
            return
        }
        #if os(iOS)
        if defaults.object(forKey: Const.themeColor) as? Int == ThemeColor.teal.rawValue,
           !defaults.bool(forKey: Const.lightAppIcon) {
            ThemeColor.teal.setAppIcon {
                defaults.set(true, forKey: Const.tealAppIconMigrated)
            }
            return
        }
        #endif
        defaults.set(true, forKey: Const.tealAppIconMigrated)
    }

    static func enableRecommendationsForBrowserTabUsersIfNeeded(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: Const.showSearchRecommendations) == nil else {
            return false
        }
        let displayMode = defaults.object(forKey: Const.browserDisplayMode) as? Int
        let hadBrowserTab = displayMode == BrowserDisplayMode.inApp.rawValue
            || (displayMode == nil && defaults.bool(forKey: Const.browserAsTab))
        if hadBrowserTab {
            defaults.set(true, forKey: Const.showSearchRecommendations)
        }
        return hadBrowserTab
    }

    /// The totals used to be counted on the episode's clock, which runs at the playback rate, and
    /// there's no rate left to divide them by after the fact.
    static func resetTrimSilenceStatsIfNeeded(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Const.trimSilenceStatsAreWallClock) else { return }
        defaults.set(true, forKey: Const.trimSilenceStatsAreWallClock)
        defaults.removeObject(forKey: Const.trimSilenceSecondsSaved)
        defaults.removeObject(forKey: Const.trimSilenceSecondsPlayed)
    }

    /// The old list held premieres as well as streams. Dropping it lets those still in a feed be
    /// checked again and show up; the streams among them are simply re-confirmed.
    static func resetHiddenLiveStreamIdsIfNeeded(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: Const.legacyHiddenLiveStreamIds)
    }

    static private func migrateInvertedBool(legacyKey: String, newKey: String, defaults: UserDefaults) {
        guard defaults.object(forKey: newKey) == nil,
              let legacyValue = defaults.object(forKey: legacyKey) as? Bool else {
            return
        }
        defaults.set(!legacyValue, forKey: newKey)
        defaults.removeObject(forKey: legacyKey)
    }

    static private func setAppIconIfNeeded(_ settings: [String: AnyCodable]?) {
        if let item = settings?.first(where: { $0.key == Const.themeColor }),
           let oldValue = item.value.value as? Int,
           let theme = ThemeColor(rawValue: oldValue) {
            theme.setAppIcon()
        }
    }

    static private func resetDefaultSettingsIfNeeded() {
        for (key, value) in Const.settingsDefaults {
            let oldValue = UserDefaults.standard.object(forKey: key)
            if oldValue != nil {
                UserDefaults.standard.setValue(value, forKey: key)
            }
        }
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
