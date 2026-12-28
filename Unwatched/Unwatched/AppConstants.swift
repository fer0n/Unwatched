//
//  App Constants.swift
//  Unwatched
//

import Foundation
import UniformTypeIdentifiers
import SwiftUI
import UnwatchedShared

extension Const {
    static let syncedSettingsDefaults: [String: Sendable] = [
        // Filter
        Const.defaultShortsSetting: ShortsSetting.defaultSetting.rawValue,
        Const.defaultLiveStreamSetting: LiveStreamSetting.show.rawValue,
        Const.skipChapterText: "",
        Const.autoSkipRecurringChapters: true,
        Const.customYoutubeApiKey: "",
        Const.allowOnMatch: false,
        Const.mergeSponsorBlockChapters: false,
        Const.youtubePremium: false,
        Const.sponsorSegmentSetting: SponsorBlockSegmentSetting.sponsorDefault.rawValue,
        Const.selfPromoSegmentSetting: SponsorBlockSegmentSetting.selfPromoDefault.rawValue,

        // Queue
        Const.quickSwitchAllVideos: true,
        Const.firstPodcastAdded: false,

        // Playback
        Const.playbackSpeed: 1.0,
        Const.recentPlaybackSpeeds: "",

        // Keep Media
        Const.autoDeleteWatchedVideos: 180,
        Const.autoDeleteOrphanedVideos: 30,
        Const.autoDeleteInboxVideosLimit: 100,

        // Premium
        // Lives in the key-value store, so it has to be registered here to be backed up at all.
        Const.unwatchedPremiumAcknowledged: false
    ]

    static let settingsDefaults: [String: Sendable] = [
        // Notifications
        Const.videoAddedToInboxNotification: false,
        Const.videoAddedToQueueNotification: false,
        Const.showNotificationBadge: false,

        // General
        Const.defaultVideoPlacement: VideoPlacement.inbox.rawValue,
        Const.autoClearNew: false,
        Const.requireClearConfirmation: true,
        Const.showClearQueueButton: true,
        Const.stackSeries: true,
        Const.enableQueueContextMenu: false,
        Const.autoRefreshIgnoresSync: false,
        Const.useNoCookieUrl: false,
        Const.showSearchRecommendations: false,
        Const.showSearchYoutubeButton: true,
        Const.autoFocusSearch: true,
        Const.showRecentSearches: true,

        // Playback
        Const.fullscreenControlsSetting: FullscreenControls.autoHide.rawValue,
        Const.preferPlayerType: false,
        Const.originalAudio: true,
        Const.trimSilence: false,
        Const.podcastPlaysVideo: false,
        Const.backgroundPlayback: true,
        Const.pipAutoEnable: true,
        Const.menuOnPlay: MenuOnPlay.defaultValue.rawValue,
        Const.returnToQueue: true,
        Const.rotateOnPlay: false,
        Const.markWatchedOnEnded: true,
        Const.shufflePlay: false,
        Const.temporarySpeedUp: Const.speedMax,
        Const.temporarySlowDown: Const.speedMin,
        Const.playVideoFullscreen: false,
        Const.autoCaptionsOnSeekBack: false,
        Const.doubleTapSeekDuration: Const.seekSeconds,

        Const.swipeGestureUp: true,
        Const.swipeGestureDown: true,
        Const.swipeGestureLeft: true,
        Const.swipeGestureRight: true,

        Const.suggestVideos: false,
        Const.nativePlayerFallback: true,
        Const.nativeQualityWifi: 0,
        Const.nativeQualityCellular: 0,
        Const.playBrowserVideosInApp: true,
        Const.copyAppUrl: false,
        Const.surroundingEffect: true,

        // Appearance
        Const.browserDisplayMode: BrowserDisplayMode.inApp.rawValue,
        Const.showTabBarBadge: true,
        Const.hidePlayerPageIndicator: false,
        Const.videoListFormat: VideoListFormat.compact.rawValue,
        Const.inboxAppearance: InboxAppearance.cards.rawValue,
        Const.inboxOldestFirst: false,
        Const.lightModeTheme: AppAppearance.unwatched.rawValue,
        Const.darkModeTheme: AppAppearance.dark.rawValue,
        Const.themeColor: ThemeColor().rawValue,
        Const.lightAppIcon: false,

        // User Data
        Const.enableIcloudSync: false,
        Const.automaticBackups: true,
        Const.includeWatchHistoryInBackup: true,
        Const.includeUnimportantVideosInBackup: false,
        Const.autoDeleteBackups: true,

        // Podcast downloads
        Const.podcastDownloadLimitHours: Const.podcastDownloadDefaultHours,
        Const.podcastDownloadKeepDays: Const.podcastDownloadDefaultKeepDays,
        Const.podcastDownloadCellularHours: Const.podcastDownloadDefaultCellularHours,

        // Chapters
        Const.chapterShortcutAutomation: false,
        Const.chapterAutomationPodcasts: ChapterAutomationScope.off.rawValue,
        Const.chapterAutomationVideos: ChapterAutomationScope.off.rawValue,
        Const.chapterGenerationMode: ChapterGenerationMode.off.rawValue,
        Const.maxAutoTranscriptions: ChapterAutomation.liveTranscriptions,

        // Premium
        Const.hidePremium: false
    ]
}
