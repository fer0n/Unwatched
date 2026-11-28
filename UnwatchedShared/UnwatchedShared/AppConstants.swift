//
//  App Constants.swift
//  Unwatched
//

import CoreMedia
import Foundation
import UniformTypeIdentifiers
import SwiftUI

public struct Const {
    public static let mergeSponsorBlockChapters = "mergeSponsorBlockChapters"
    public static let youtubePremium = "youtubePremium"
    public static let unwatchedPremiumAcknowledged = "unwatchedPremiumAcknowledged"
    public static let hidePremium = "hidePremium"
    /// Legacy on/off skip toggle, folded into `sponsorSegmentSetting`
    /// (see `SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded`)
    public static let skipSponsorSegments = "skipSponsorSegments"
    public static let sponsorSegmentSetting = "sponsorSegmentSetting"
    public static let selfPromoSegmentSetting = "selfPromoSegmentSetting"
    public static let skipChapterText = "skipChapterText"
    public static let autoSkipRecurringChapters = "autoSkipRecurringChapters"
    public static let customYoutubeApiKey = "customYoutubeApiKey"
    public static let filterVideoTitleText = "filterVideoTitleText"
    public static let allowOnMatch = "allowOnMatch"
    public static let nowPlayingVideo = "nowPlayingVideo"
    public static let playbackPositionRecord = "playbackPositionRecord"
    public static let playbackPositionRecords = "playbackPositionRecords"
    public static let syncTotals = "syncTotals"
    public static let syncTotalsCaughtUp = "syncTotalsCaughtUp"
    public static let localPlaybackInteractions = "localPlaybackInteractions"
    public static let enableIcloudSync = "enableIcloudSync"
    public static let watchFullSync = "watchFullSync"
    public static let watchQueueUpdatedDate = "watchQueueUpdatedDate"
    public static let watchSyncTotals = "watchSyncTotals"
    public static let watchQueueFromPhone = "watchQueueFromPhone"
    public static let watchSelectedTagName = "watchSelectedTagName"
    public static let watchControlsPhone = "watchControlsPhone"
    public static let watchAudioQualityWifi = "watchAudioQualityWifi"
    public static let watchAudioQualityCellular = "watchAudioQualityCellular"
    public static let tvSelectedTagName = "tvSelectedTagName"
    public static let requiresDurationFetch = "requiresDurationFetch"
    public static let wasLoggedIntoYoutube = "wasLoggedIntoYoutube"

    public static let inboxVideoAddedCategory = "inboxVideoAddedCategory"
    public static let queueVideoAddedCategory = "queueVideoAddedCategory"

    public static let themeColor = "themeColor"
    public static let yearReviewHintDismissedYear = "yearReviewHintDismissedYear"
    public static let yearReviewRowDismissedYear = "yearReviewRowDismissedYear"

    // MARK: - SF Symbols
    public static let watchedSF = "checkmark.circle.fill"
    public static let clearNoFillSF = "xmark"
    public static let checkmarkSF = "checkmark"
    public static let errorSF = "exclamationmark.triangle.fill"
    public static let copySF = "document.on.document.fill"

    public static let bundleId = "com.pentlandFirth.Unwatched"

    public static let dotString = "•"
    public static let hapticIntensity = 0.6
    public static let sensoryFeedback = SensoryFeedback.impact(intensity: hapticIntensity)
    public static let deniedFeedback = SensoryFeedback.error

    public static let playerAboveSheetHeight: CGFloat = 75
    /// Widest the player's button rows may get: roughly an iPhone 16 Pro's content width, wider screens center them
    public static let playerRowMaxWidth: CGFloat = 370
    public static let minSheetDetent: CGFloat = 75
    public static let backupType = UTType("com.pentlandFirth.unwatchedbackup")


    /// Max video IDs supported by a single YouTube API request
    public static let maxVideoIdsPerRequest = 50
    public static let tapDestination = "tapDestination"
    public static let defaultVideoAspectRatio: Double = 16/9

    /// Longest edge, in pixels, that a cached thumbnail/cover is decoded at.
    public static let maxDecodedImagePixelSize: CGFloat = 1200
    public static let videoAspectRatios: [Double] = [18/9, 4/3]
    
    /// Video thumbnail list item corner radius
    public static let videoCornerRadius: CGFloat = 15
    
    public static let videoPlayerCornerRadius: CGFloat = 9
    
    public static let consideredWideAspectRatio: Double = 18/9
    public static let consideredTallAspectRatio: Double = 1
    public static let maxYtShortsDuration: Double = 60 * 3
    public static let aspectRatioTolerance: Double = 0.1
    public static let secondsConsideredCloseToEnd: CGFloat = 18
    public static let autoRefreshIgnoresSync = "autoRefreshIgnoresSync"
    public static let markAsWatched = "markAsWatched"
    public static let tvPlaybackMode = "tvPlaybackMode"
    public static let descriptionPopover = "descriptionPopover"
    public static let descriptionTab = "descriptionTab"

    /// Cooldown period before fetching the duration again (might happen sooner if batched with other requests)
    public static let durationFetchInterval: Double = 12 * 60 * 60 // 10 hours
    public static let overdueStartFetchInterval: Double = 15 * 60
    public static let overdueStartWindow: Double = 6 * 60 * 60
    
    /// When seeking to the end, the video will seek to duraiton - thisBuffer
    public static let seekToEndBuffer: CGFloat = 0.5

    /// Default seconds to seek forward/back
    public static let seekSeconds: Double = 10

    /// Seconds the arrow keys seek until a custom seek duration is set
    public static let arrowKeySeekSeconds: Double = 5

    /// Update the current time if it differs by x seconds
    public static let updateTimeMinimum: Double = 10

    public static let speeds = [
        0.2,
        0.3,
        0.4,
        0.5,
        0.6,
        0.7,
        0.8,
        0.9,
        1,
        1.1,
        1.2,
        1.3,
        1.4,
        1.5,
        1.6,
        1.7,
        1.8,
        1.9,
        2,
        2.1,
        2.2,
        2.3,
        2.4,
        2.5,
        2.6,
        2.7,
        2.8,
        2.9,
        3
    ]
    public static let speedMin: Double = 0.6
    public static let speedMax: Double = 2

    /// The margin at which it will skip to the chapter start instead of the previous chapter
    public static let previousChapterDelaySeconds: Double = 4

    /// If current playback speed is bigger than this, it will temporarily increase, otherwise decrease
    public static let temporarySpeedSwap: Double = 1.6

    /// Number of videos from a new subscription that will be triaged, scaled down by how many
    /// subscriptions load for the first time in the same run: subscribing to one channel should
    /// be worth a look, importing a list of twenty should not bury the inbox.
    public static func triageNewSubs(newSubCount: Int) -> Int {
        switch newSubCount {
        case ..<2: 4
        case ..<6: 2
        default: 1
        }
    }

    /// Watch Later pages (100 videos each) read per refresh; the whole list is reloaded every time.
    public static let watchLaterRefreshPages = 3

    /// Episodes triaged from a new podcast subscription, independent of how many subscriptions load
    /// with it: unlike a channel's feed, the rest of the catalogue stays in `PodcastEpisodeCache`.
    public static let podcastTriageNewSubs = 1

    /// Episodes parsed from a podcast feed on a regular refresh, enough to triage what's new.
    public static let podcastRefreshEpisodeLimit = 20

    /// Episodes parsed from a feed when caching a show's catalogue, see `PodcastEpisodeCache`.
    public static let podcastEpisodeCacheLimit = 500

    /// Episodes a show's list renders before paging in more.
    public static let podcastEpisodePageSize = 20

    /// Cached episodes a library search can turn up alongside the stored videos.
    public static let podcastEpisodeSearchLimit = 50

    /// Episodes listed for a show that isn't in the library yet.
    public static let podcastPreviewEpisodeLimit = 50

    /// How long a podcast episode's `Video` row survives after the user's last state on it went
    /// away, see `deleteStatelessPodcastEpisodes`.
    public static let podcastStatelessRowGraceDays = 30
    /// Marking an already watched video again counts as another play only after this long.
    public static let rewatchCountInterval: TimeInterval = 12 * 60 * 60

    /// Hours of queue that can be kept downloaded; 0 is off, -1 unlimited
    public static let podcastDownloadHourOptions = [0, 1, 2, 3, 5, 10, 50, 100, -1]
    public static let podcastDownloadKeepDayOptions = [0, 1, 7]
    /// Off on the watch: its downloads go over the phone's connection, cellular included.
    #if os(watchOS)
    public static let podcastDownloadDefaultHours = 0
    #else
    public static let podcastDownloadDefaultHours = 5
    #endif
    public static let podcastDownloadDefaultKeepDays = 1
    public static let podcastDownloadDefaultCellularHours = 0

    /// Shorter than the phone's, and without "unlimited": the watch holds the next walk, not a library.
    public static let watchPodcastDownloadHourOptions = [0, 1, 3, 5, 10]

    public static let podcastDownloadSessionId = bundleId + ".podcastDownloads"

    // "Trim silence" drops the samples inside a pause as the episode plays (see `SilenceRemover`).

    /// A block counts as quiet when no sample in it peaks above this.
    public static let silenceThresholdDb: Double = -48

    /// Every quiet block of this many frames plays as `silenceKeptFrames`: its start cross-faded into its end. Fixed
    /// frame counts rather than seconds, so a pause keeps the same share of itself whatever its length.
    public static let silenceBlockFrames = 148
    public static let silenceKeptFrames = 46

    /// Blocks are judged a buffer of this many frames at a time, and none spans two: the end of each buffer always
    /// plays as is, so a long pause keeps a little more than its blocks alone would.
    public static let silenceSegmentFrames = 4096

    public static let autoRefreshIntervalSeconds: Double = 10 * 60

    /// How long work deferred for an in-flight iCloud sync waits before going ahead anyway.
    public static let maxSyncRefreshDeferSeconds: Double = 5 * 60

    /// Share of YouTube feeds whose fetch has to fail in the same refresh before the reload button shows its
    /// failed state.
    public static let refreshFailedThreshold: Double = 0.5

    public static func isRefreshOutage(failed: Int, total: Int) -> Bool {
        total > 0 && Double(failed) / Double(total) >= refreshFailedThreshold
    }

    /// Consecutive failed refreshes before a feed is flagged to the user, see `SubscriptionData.hasFeedIssue`.
    public static let subscriptionFailureThreshold = 3
    public static let episodeLimits = 1...5
    public static let stackKeepReadyOptions = Array(1...5)
    public static let stackKeepReadyDefault = 3

    public static let earliestBackgroundBeginSeconds: Double = 30 * 60
    public static let backgroundAppRefreshId = "com.pentlandFirth.Unwatched.refreshVideos"

    public static let askForReviewPointThreshold = 20
    public static let askForReviewMaxCount = 2

    /// Time difference within which it will be considered the same time between start/end of chapters
    public static let chapterTimeTolerance: Double = 2.0

    public static let playlistPageRequestLimit: Int = 25 // 25 * 50 videos per page/request -> 1250 videos

    public static let recentVideoDedupeCheck: Int = 30

    /// How often playback is sampled for watch-time stats. Kept short so a sample can't span a
    /// long stall; the samples are accumulated in memory and only written out on `flush`.
    public static let updateDbTimeSeconds: Int = 30

    /// How often the elapsed time is written to the database while playing. Pause, video change
    /// and backgrounding all persist it too, so this only bounds what a crash or a jetsam kill
    /// during uninterrupted (usually background) playback can lose.
    public static let elapsedTimePersistSeconds: Int = 300

    public static let elapsedTimeSaveDebounceSeconds: Double = 3
    public static let elapsedTimeSaveMaxDelaySeconds: Double = 15

    /// Safety flush for accumulated watch time when playback never pauses
    public static let statsFlushIntervalSeconds: Double = 1800
    public static let statsPauseFlushMinimumSeconds: Double = 60
    public static let durationChangeTolerance: Double = 1
    public static let sponsorBlockRecentRefreshInterval: TimeInterval = 5 * 60

    /// Timer interval to monitor the current playback
    public static let elapsedTimeMonitorSeconds: Double = 1

    /// Seconds before player controls are automatically hidden
    public static let controlsAutoHideDebounce: Double = 3

    /// Time in seconds before the scrubber is hidden after a seek (shorter than the
    /// regular controls debounce so it disappears quickly once seeking stops)
    public static let seekScrubberAutoHideDebounce: Double = 0.75

    /// Number of notifications that will be sent at once per inbox/queue
    public static let simultaneousNotificationsLimit = 1

    /// The maximum number of videos that will be shown in the inbox (performance reasons)
    /// Workaround, can be removed if @Query fetches in background or fixes performance
    public static let inboxFetchLimit = 200

    /// The maximum number of videos shown in the queue before a "show all" button appears
    public static let queueFetchLimit = 200

    /// Stored videos a channel page shows before its "show more" row
    public static let channelVideoFetchLimit = 100

    /// Option to keep the last x videos in the inbox when clearing it
    public static let inboxOverflowKeepCount = 20
    public static let inboxOverflowKeepCountAlt = 50
    
    /// Days after which cached images will be cleaned up
    public static let cleanupCacheDays = 40

    public static let notificationImageUrl = "notificationImageUrl"
    public static let notificationActionQueue = "notificationActionQueue"
    public static let notificationActionClear = "notificationActionClear"
    public static let notificationVideoId = "notificationVideoId"
    public static let addEntriesOnReceive = "addEntriesOnReceive"
    // MARK: - SF Symbols
    public static let queueTagSF = "rectangle.stack"
    public static let tagSF = "tag.fill"
    public static let untaggedSF = "tag.slash.fill"
    public static let inboxTabEmptySF = "tray"
    public static let clearSF = "xmark.circle.fill"
    public static let removeNewSF = "circle.slash.fill"

    public static let queueNextSF = "text.insert"
    public static let queueLastSF = "text.append"

    public static let refreshSF = "arrow.triangle.2.circlepath"
    public static let refreshFailedSF = "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90"
    public static let refreshWarningSF = "exclamationmark.triangle"
    public static let inboxTabFullSF = "tray.full"

    public static let settingsViewSF = "gearshape.fill"
    public static let allVideosViewSF = "square.stack.3d.down.forward.fill"
    public static let queueStackSF = "square.stack.3d.up.fill"
    public static let premiumIndicatorSF = "star.circle.fill"

    public static let filterSF = "line.3.horizontal.decrease.circle.fill"
    public static let filterEmptySF = "line.3.horizontal.decrease.circle"

    public static let customPlaybackSpeedSF = "lock.fill"
    public static let customPlaybackSpeedOffSF = "lock.open.fill"
    /// Which lock holds the speed: filled when it does, outline for a menu entry that is off.
    public static let channelSpeedLockSF = "person"
    public static let channelSpeedLockFillSF = "person.fill"
    public static let tagSpeedLockSF = "tag"
    public static let tagSpeedLockFillSF = "tag.fill"
    public static let trimSilenceSF = "waveform.circle.fill"
    public static let trimSilenceOffSF = "waveform.circle"

    public static let contactMailSF = "envelope.fill"

    public static let circleBackgroundSF = "circle.fill"

    public static let videoDescriptionSF = "custom.line.3.text"
    public static let videoDescriptionCircleSF = "custom.line.3.text.circle.fill"
    public static let chaptersSF = "checklist.checked"

    public static let youtubeSF = "play.rectangle.fill"
    public static let podcastSF = "waveform"
    public static let downloadedSF = "arrow.down"
    public static let transcribingSF = "gearshape.fill"
    public static let viewInBrowserSF = "arrow.up.right"

    public static let nextChapterSF = "chevron.right.2"
    public static let previousChapterSF = "chevron.left.2"
    public static let nextVideoSF = "forward.end.fill"
    public static let nextVideoCircleSF = "forward.end.circle.fill"
    public static let continuousPlaySF = "text.line.first.and.arrowtriangle.forward"

    public static let enableFullscreenSF = "arrow.up.left.and.arrow.down.right"
    public static let disableFullscreenSF = "arrow.down.right.and.arrow.up.left"

    public static let reloadSF = "arrow.clockwise"
    public static let reloadCircleSF = "arrow.clockwise.circle.fill"
    public static let shareSF = "square.and.arrow.up.fill"
    public static let channelSF = "person.fill"

    // Settings
    public static let notificationsSettingsSF = "app.badge"
    public static let playbackSettingsSF = "play.fill"
    public static let filterSettingsSF = "line.3.horizontal.decrease"
    public static let appearanceSettingsSF = "paintbrush.fill"
    public static let userDataSettingsSF = "opticaldiscdrive.fill"
    public static let debugSettingsSF = "ladybug.fill"

    // Windows
    public static let windowHelp = "windowHelp"
    public static let windowBrowser = "windowBrowser"
    public static let mainWindowFrame = "mainWindowFrame"
    public static let preFakePipWindowFrame = "preFakePipWindowFrame"
    public static let fakePipWindowFrame = "fakePipWindowFrame"
    public static let isFakePip = "isFakePip"
    public static let windowPremium = "windowPremium"

    // MARK: - AppStorage
    public static let subscriptionSortOrder = "subscriptionSortOrder"
    public static let playVideoFullscreen = "playVideoFullscreen"
    public static let backgroundPlayback = "backgroundPlayback"
    public static let hideControlsFullscreen = "hideControlsFullscreen"
    public static let bigScreenFullscreenToRestore = "bigScreenFullscreenToRestore"
    public static let surroundingEffect = "surroundingEffect"
    public static let returnToQueue = "returnToQueue"
    public static let rotateOnPlay = "rotateOnPlay"
    public static let defaultVideoPlacement = "defaultVideoPlacement"
    public static let autoClearNew = "autoClearNew"
    public static let playbackSpeed = "playbackSpeed"
    public static let recentPlaybackSpeeds = "recentPlaybackSpeeds"
    public static let continuousPlay = "continuousPlay"
    public static let shufflePlay = "shufflePlay"
    public static let markWatchedOnEnded = "markWatchedOnEnded"
    public static let suggestVideos = "suggestVideos"
    public static let nativePlayerFallback = "nativePlayerFallback"
    /// Native player quality cap (a height, 0 for automatic) on Wi-Fi and on metered networks.
    public static let nativeQualityWifi = "nativeQualityWifi"
    public static let nativeQualityCellular = "nativeQualityCellular"
    public static let enableLogging = "enableLogging"
    public static let originalAudio = "originalAudio"
    public static let trimSilence = "trimSilence"
    /// Seconds the listener got back, added up as they're played; reset whenever trimming is switched on.
    public static let trimSilenceSecondsSaved = "trimSilenceSecondsSaved"
    /// Time spent listening while trimming was on, which makes the saving expressible as a speed.
    public static let trimSilenceSecondsPlayed = "trimSilenceSecondsPlayed"
    public static let playBrowserVideosInApp = "playBrowserVideosInApp"
    public static let copyAppUrl = "copyAppUrl"
    public static let inboxFullDismissedDate = "inboxFullDismissedDate"
    public static let inboxTipHiddenPermanently = "inboxTipHiddenPermanently"
    public static let temporarySpeedUp = "temporarySpeedUp"
    public static let temporarySlowDown = "temporarySlowDown"
    public static let cleanupImageCache = "cleanupImageCache"
    public static let autoDeleteWatchedVideos = "autoDeleteWatchedVideos"
    public static let autoDeleteOrphanedVideos = "autoDeleteOrphanedVideos"
    public static let autoDeleteInboxVideosLimit = "autoDeleteInboxVideosLimit"
    public static let cleanupPodcastEpisodes = "cleanupPodcastEpisodes"
    public static let purgeLegacyUrlCache = "purgeLegacyUrlCache"

    /// Videos donated as media suggestions, which the system has no way to list
    public static let donatedMediaIds = "donatedMediaIds"
    /// Donations made before `donatedMediaIds` existed have been deleted
    public static let untrackedMediaDonationsDeleted = "untrackedMediaDonationsDeleted"

    /// Persisted history tokens, keyed by model type name
    public static let historyTokens = "historyTokens"
    public static let cleanupHistoryTransactions = "cleanupHistoryTransactions"

    /// Legacy setting, moved to `defaultShortsSetting`
    public static let hideShorts = "hideShortsEverywhere"
    public static let defaultShortsSetting = "defaultShortsSetting"
    public static let defaultLiveStreamSetting = "defaultLiveStreamSetting"
    /// Held premieres too, until those were told apart (see `resetHiddenLiveStreamIdsIfNeeded`)
    public static let legacyHiddenLiveStreamIds = "hiddenLiveStreamIds"
    public static let hiddenLiveStreamIds = "hiddenLiveStreamIdsV2"
    public static let hiddenLiveStreamIdsLimit = 500
    public static let feedFallbackChannels = "feedFallbackChannels"
    public static let watchLaterSeenIds = "watchLaterSeenIds"
    public static let feedFallbackConcurrency = 4

    public static let navigationManager = "NavigationManager"
    public static let playerManager = "PlayerManager"
    public static let lastAutoRefreshDate = "lastAutoRefreshDate"
    public static let requireClearConfirmation = "requireClearConfirmation"
    public static let showClearQueueButton = "showClearQueueButton"
    public static let stackSeries = "stackSeries"
    public static let createStackAutoFill = "createStackAutoFill"
    public static let createStackOrder = "createStackOrder"
    public static let createStackKeepReady = "createStackKeepReady"
    public static let createStackSkipWatched = "createStackSkipWatched"
    public static let createStackFillsNewestFirst = "createStackFillsNewestFirst"
    public static let useNoCookieUrl = "useNoCookieUrl"
    public static let enableQueueContextMenu = "enableQueueContextMenu"

    /// Quick switch for the two queue slices that aren't tags, and so have nowhere else to keep it
    public static let quickSwitchAllVideos = "quickSwitchAllVideos"
    public static let firstPodcastAdded = "firstPodcastAdded"
    public static let podcastTagHint = "podcastTagHint"
    public static let infoSF = "info"
    public static let disableCaptions = "disableCaptions"
    public static let autoCaptionsOnSeekBack = "autoCaptionsOnSeekBack"
    public static let swipeGestureUp = "swipeGestureUp"
    public static let swipeGestureDown = "swipeGestureDown"
    public static let swipeGestureLeft = "swipeGestureLeft"
    public static let swipeGestureRight = "swipeGestureRight"
    public static let doubleTapSeekDuration = "doubleTapSeekDuration"

    public static let automaticBackups = "automaticBackups"
    public static let lastAutoBackupDate = "lastAutoBackupDate"
    public static let includeUnimportantVideosInBackup = "includeUnimportantVideosInBackup"
    public static let includeStatsInBackup = "includeStatsInBackup"
    public static let includeWatchHistoryInBackup = "includeWatchHistoryInBackup"
    public static let autoDeleteBackups = "autoDeleteBackups"
    /// Legacy inverted keys, folded into their `include...InBackup` counterparts
    /// (see `UserDataService.migrateBackupContentSettingsIfNeeded`)
    public static let legacyMinimalBackups = "minimalBackups"
    public static let legacyExcludeStatsInBackup = "excludeStatsInBackup"
    public static let legacyExcludeWatchHistoryInBackup = "exludeWatchHistoryInBackup"
    public static let analytics = "analytics"

    public static let sideloadingSortOrder = "sideloadingSortOrder"
    public static let showTabBarBadge = "showTabBarBadge"
    public static let browserAsTab = "browserAsTab"
    public static let browserDisplayMode = "browserDisplayMode"
    public static let showSearchRecommendations = "showSearchRecommendations"
    public static let showSearchYoutubeButton = "showSearchYoutubeButton"
    public static let autoFocusSearch = "autoFocusSearch"
    public static let showRecentSearches = "showRecentSearches"
    public static let searchSources = "searchSources"

    public static let selectedDetent = "selectedDetent"
    public static let playerControlHeight = "playerControlHeight"
    public static let sheetHeight = "sheetHeight"
    public static let menuOnPlay = "menuOnPlay"
    public static let legacyHideMenuOnPlay = "hideMenuOnPlay"

    public static let videoAddedToInboxNotification = "videoAddedToInboxNotification"
    public static let videoAddedToQueueNotification = "videoAddedToQueueNotification"
    public static let monitorBackgroundFetchesNotification = "monitorBackgroundFetchesNotification"
    public static let playbackPositionBackup = "playbackPositionBackup"
    public static let blockDeadMediaHosts = "blockDeadMediaHosts"
    public static let seekButtonsShowNumber = "seekButtonsShowNumber"
    public static let seekButtonsShowNumberDefault = true
    public static let secondarySymbolOpacity: Double = 0.4
    public static let badgeCount = "badgeCount"
    public static let showNotificationBadge = "showNotificationBadge"

    public static let lightModeTheme = "lightModeTheme"
    public static let darkModeTheme = "darkModeTheme"
    public static let onboardingCompleted = "onboardingCompleted"
    public static let onboardingStarted = "onboardingStarted"
    public static let welcomeBackHandled = "welcomeBackHandled"
    public static let cleanupPendingSinceRestore = "cleanupPendingSinceRestore"
    public static let backupOnlyWithContent = "backupOnlyWithContent"
    public static let settingsSplashShown = "settingsSplashShown"
    public static let lightAppIcon = "lightAppIcon"
    public static let tealAppIconMigrated = "tealAppIconMigrated"

    public static let reloadVideoId = "reloadVideoId"
    public static let playbackId = "playbackId"
    public static let fullscreenControlsSetting = "fullscreenControlsSetting"
    public static let preferPlayerType = "preferPlayerType"

    public static let videoListFormat = "videoListFormat"
    public static let inboxAppearance = "inboxAppearance"
    public static let inboxOldestFirst = "inboxOldestFirst"
    public static let tagShowsChannels = "tagShowsChannels"
    public static let hidePlayerPageIndicator = "hidePlayerPageIndicator"

    public static let playerType = "playerType"
    public static let previousPlayerType = "previousPlayerType"
    public static let playerTypeBeforeAudio = "playerTypeBeforeAudio"
    public static let podcastPlaysVideo = "podcastPlaysVideo"
    /// Transient, not a user setting: marks that `playerType` holds a fallback pick rather than
    /// the user's own, so it can be put back on the next video.
    public static let nativeFallbackActive = "nativeFallbackActive"
    public static let pipAutoEnable = "pipAutoEnable"
    /// visionOS: play 3D videos in stereo rather than flat
    public static let spatialVideo3D = "spatialVideo3D"

    /// Hours of unplayed queue kept downloaded ahead: 0 off, -1 unlimited
    public static let podcastDownloadLimitHours = "podcastDownloadLimitHours"
    /// Days a downloaded episode is kept after it's been watched or has otherwise left the download window;
    /// 0 deletes it right away
    public static let podcastDownloadKeepDays = "podcastDownloadKeepDays"
    /// Device-local `[youtubeId: Date]` of when an unwatched download left the window, see `podcastDownloadKeepDays`
    public static let podcastDownloadLeftWindowDates = "podcastDownloadLeftWindowDates"
    /// Hours of the download-ahead window that may use cellular data, same scale as `podcastDownloadLimitHours`.
    public static let podcastDownloadCellularHours = "podcastDownloadCellularHours"
    public static let legacyPodcastDownloadOnCellular = "podcastDownloadOnCellular"

    public static let chapterShortcutAutomation = "chapterShortcutAutomation"
    public static let chapterAutomationPodcasts = "chapterAutomationPodcasts"
    public static let chapterAutomationVideos = "chapterAutomationVideos"
    public static let chapterGenerationMode = "chapterGenerationMode"
    public static let maxAutoTranscriptions = "maxAutoTranscriptions"
    public static let installedChapterShortcut = "installedChapterShortcut"

    public static let shareExtensionAction = "shareExtensionAction"
    public static let shareExtensionAskedToRemember = "shareExtensionAskedToRemember"
}

public extension Const {
    static var macOS26: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    static var iOS26_1: Bool {
        if #available(iOS 26.1, *) {
            return true
        }
        return false
    }
}
