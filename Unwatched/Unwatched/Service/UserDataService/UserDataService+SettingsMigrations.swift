//
//  UserDataService+SettingsMigrations.swift
//  Unwatched
//

import UnwatchedShared

extension UserDataService {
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

    /// A stored legacy `true` was chosen explicitly, so it stays `.hide`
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
        guard let legacyValue = defaults.object(forKey: legacyKey) as? Bool else {
            return
        }
        if defaults.object(forKey: newKey) == nil {
            defaults.set(!legacyValue, forKey: newKey)
        }
        defaults.removeObject(forKey: legacyKey)
    }
}
