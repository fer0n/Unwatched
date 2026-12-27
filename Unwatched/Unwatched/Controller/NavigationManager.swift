//
//  NavigationManager.swift
//  Unwatched
//

import Foundation
import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

@Observable class NavigationManager: Codable {
    @MainActor
    static let shared: NavigationManager = {
        NavigationManager.load()
    }()

    var showMenu = false
    var showBrowser = false
    var openWindow: OpenWindowAction?
    var columnVisibility: NavigationSplitViewVisibility = .automatic
    var showDeferDateSelector = false
    var deferRequest: DeferRequest?
    var createStackRequest: CreateStackRequest?
    var showPremiumOffer = false
    var editedTag: TagEdit?
    var renamedStack: QueueStack?
    var showOnboarding = false
    var showSettingsSplash = false

    var isMacosFullscreen = false
    var settingsWindowTab = SettingsWindowTab.general

    var playerTab: ControlNavigationTab = .controls
    @ObservationIgnored var scrollToCurrentChapter = false

    var tab = NavigationTab.queue

    var askForReviewPoints = 0
    var askForReviewCount = 0

    var presentedQueue = [MenuRoute]()
    var presentedInbox = [MenuRoute]()
    // Transient (not persisted) — the Search tab's result page and the channel previews on top of it.
    var presentedSearch = [SearchRoute]()
    // Toggled (e.g. via the "Search" home-screen quick action) to request the
    // Search tab focus its search field. SearchView observes and consumes it.
    var pendingSearchFocus = false
    // seeded for the first switch to the tab, before SearchView exists to update it
    var searchTabShouldAutoFocus = (Const.autoFocusSearch.bool ?? true)
        && !UserDefaults.standard.bool(forKey: Const.showSearchRecommendations)
    var presentedLibrary = NavigationPath()

    @ObservationIgnored var topListItemId: String?
    @ObservationIgnored var linkTask: Task<Void, Never>?
    var lastLibrarySubscriptionId: PersistentIdentifier?
    /// Subscription and video detail pages on screen; the tab bar goes neutral meanwhile.
    var visibleChannelPages = Set<PersistentIdentifier>()

    /// The slice on screen; what plays next is latched on `PlayerManager` instead.
    var queueTag: QueueTagSelection = .all

    func queueFilter(_ context: ModelContext) -> QueueFilter {
        QueueFilter(queueTag, context)
    }

    init() { }

    static func load() -> NavigationManager {
        if let savedNavManager = UserDefaults.standard.data(forKey: Const.navigationManager),
           let loadedNavManager = try? JSONDecoder().decode(NavigationManager.self, from: savedNavManager) {
            return loadedNavManager
        } else {
            Log.info("navManager not found")
            let newNavigationManager = NavigationManager()
            newNavigationManager.showMenu = true
            return newNavigationManager
        }
    }

    func save() {
        let encoder = JSONEncoder()
        if let encoded = try? encoder.encode(self) {
            UserDefaults.standard.set(encoded, forKey: Const.navigationManager)
        }
    }

    required init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: NavManagerCodingKeys.self)

        showMenu = try container.decode(Bool.self, forKey: .showMenu)
        tab = try container.decode(NavigationTab.self, forKey: .tab)
        askForReviewPoints = try container.decode(Int.self, forKey: .askForReviewPoints)
        askForReviewCount = try container.decodeIfPresent(Int.self, forKey: .askForReviewCount) ?? 0
        playerTab = (try? container.decodeIfPresent(ControlNavigationTab.self, forKey: .playerTab)) ?? .controls

        presentedLibrary = (try? container.decode(NavigationPath.CodableRepresentation.self, forKey: .presentedLibrary))
            .map(NavigationPath.init) ?? NavigationPath()

        presentedInbox = (try? container.decodeIfPresent([MenuRoute].self, forKey: .presentedInbox)) ?? []
        // `try?`, so a selection this build can no longer read costs the tag and not the whole navigation state
        queueTag = (try? container.decodeIfPresent(QueueTagSelection.self, forKey: .queueTag)) ?? .all
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: NavManagerCodingKeys.self)

        try container.encode(showMenu, forKey: .showMenu)
        try container.encode(tab, forKey: .tab)
        try container.encode(askForReviewPoints, forKey: .askForReviewPoints)
        try container.encode(askForReviewCount, forKey: .askForReviewCount)
        try container.encode(playerTab, forKey: .playerTab)

        if let representation = presentedLibrary.codable {
            try container.encode(representation, forKey: .presentedLibrary)
        }
        try container.encode(presentedInbox, forKey: .presentedInbox)
        try container.encode(queueTag, forKey: .queueTag)
    }

    @MainActor
    func presentOnboarding() {
        if !SheetPositionReader.shared.bigScreen {
            showMenu = true
        }
        showOnboarding = true
    }

    func presentSettingsSplash() {
        showMenu = false
        showSettingsSplash = true
    }

    func dismissSettingsSplash() {
        showSettingsSplash = false
        showMenu = true
    }

    func navigateTo(_ tab: NavigationTab) {
        if self.tab != tab {
            self.tab = tab
        }
        revealMenu()
    }

    /// Ignores the auto-focus setting.
    func focusSearch() {
        presentedSearch.removeAll()
        navigateTo(.search)
        pendingSearchFocus = true
    }

    func revealMenu() {
        if !showMenu {
            showMenu = true
        }
        if isSidebarHidden {
            toggleSidebar(show: true)
        }
        Task { @MainActor in
            if SheetPositionReader.shared.isMinimumSheet {
                SheetPositionReader.shared.setDetentVideoPlayer()
            }
        }
    }

    func navigateToQueue() {
        if tab != .queue {
            self.tab = .queue
        } else {
            presentedQueue.removeAll()
        }
    }

    func setScrollId(_ value: String?, _ differentiator: String = "") {
        topListItemId = NavigationManager.getScrollId(value, differentiator)
    }

    static func getScrollId(_ value: String?, _ differentiator: String = "") -> String {
        "scrollId-\(differentiator)-\(value ?? "")"
    }

    func handleTappedTwice() -> Bool {
        var isOnTopView = false
        switch tab {
        case .inbox:
            isOnTopView = presentedInbox.isEmpty
        case .queue:
            isOnTopView = presentedQueue.isEmpty
        case .library:
            isOnTopView = presentedLibrary.isEmpty
        case .browser:
            Task { @MainActor in
                BrowserManager.shared.loadUrl(BrowserUrl.youtubeStartPage.getUrl)
            }
        case .search:
            isOnTopView = presentedSearch.isEmpty
        }

        return isOnTopView
    }

    func clearNavigationStack(_ tab: NavigationTab) {
        switch tab {
        case .inbox:
            presentedInbox.removeAll()
        case .queue:
            presentedQueue.removeAll()
        case .library:
            lastLibrarySubscriptionId = nil
            presentedLibrary = NavigationPath()
        case .search:
            presentedSearch.removeAll()
        case .browser:
            break
        }
    }

    @MainActor
    func openUrlInApp(_ url: BrowserUrl?) {
        // "Open Links" setting: route "View in Browser" links to the external browser
        // when chosen, do nothing when disabled, otherwise show them in the in-app
        // browser sheet. The Search tab's result fallback bypasses this and always uses
        // the in-app browser directly.
        let browserMode = BrowserDisplayMode.setting

        if browserMode == .disabled {
            return
        }

        #if os(visionOS)
        // the browser, in the app or not, can't show in the immersive space: out of it first
        if SpatialImmersion.shared.isOpen {
            Task {
                await SpatialImmersion.shared.leave()
                showUrl(url, browserMode: browserMode)
            }
            return
        }
        #endif
        showUrl(url, browserMode: browserMode)
    }

    @MainActor
    private func showUrl(_ url: BrowserUrl?, browserMode: BrowserDisplayMode) {
        if browserMode == .external, let resolvedUrl = url?.getUrl {
            let player = PlayerManager.shared
            let enablePip = !player.pipEnabled && player.isPlaying
            if enablePip {
                // Keep playback visible while leaving the app.
                player.setPip(true)
                Task {
                    try? await Task.sleep(for: .seconds(0.2))
                    UrlService.open(resolvedUrl)
                }
            } else {
                UrlService.open(resolvedUrl)
            }
            return
        }

        presentBrowser(url)
    }

    /// Always the in-app browser: signing in elsewhere doesn't sign the app in
    @MainActor
    func openYoutubeLogin() {
        openBrowser(.url(UrlService.youtubeLoginUrl.absoluteString))
    }

    @MainActor
    func openBrowser(_ url: BrowserUrl?) {
        #if os(visionOS)
        // the sheet would come up in the main window while the immersive space still hides it
        if SpatialImmersion.shared.isOpen {
            Task {
                await SpatialImmersion.shared.leave()
                presentBrowser(url)
            }
            return
        }
        #endif
        presentBrowser(url)
    }

    @MainActor
    private func presentBrowser(_ url: BrowserUrl?) {
        UserDefaults.standard.set(false, forKey: Const.hideControlsFullscreen)
        if let url {
            BrowserManager.shared.loadUrl(url.getUrl)
        }
        showBrowser = true
        showMenu = true
        #if os(macOS)
        openWindow?(id: Const.windowBrowser)
        #endif
    }

    @MainActor
    func handlePlay() {
        let rotateOnPlay = UserDefaults.standard.bool(forKey: Const.rotateOnPlay)
        let returnToQueue = Const.returnToQueue.bool ?? true

        if showBrowser != false {
            showBrowser = false
        }

        var menuOnPlay = Device.isIphone && rotateOnPlay ? .hide : MenuOnPlay.setting
        if menuOnPlay == .lower && SheetPositionReader.shared.bigScreen {
            menuOnPlay = .hide
        }
        applyMenuOnPlay(menuOnPlay)

        if SheetPositionReader.shared.landscapeFullscreen {
            showMenu = false
        }

        if returnToQueue {
            navigateToQueue()
        }
    }

    func handleRequestReview(_ requestReview: @escaping () -> Void) {
        guard askForReviewCount < Const.askForReviewMaxCount else { return }
        askForReviewPoints += 1
        if askForReviewPoints >= Const.askForReviewPointThreshold {
            askForReviewPoints = -70
            askForReviewCount += 1
            requestReview()
        }
    }

    func handleVideoDetail(scrollToCurrentChapter: Bool = false) {
        self.scrollToCurrentChapter = scrollToCurrentChapter
        withAnimation {
            playerTab = .chapterDescription
        }
    }

    func toggleSidebar(show: Bool? = nil) {
        let shouldShow = show ?? isSidebarHidden
        columnVisibility = shouldShow ? .all : .detailOnly
    }

    var isSidebarHidden: Bool {
        columnVisibility == .detailOnly
    }

    static func getDummy(_ showMenu: Bool = true) -> NavigationManager {
        let navManager = NavigationManager()
        navManager.showMenu = showMenu
        // navManager.playerTab = .chapterDescription
        return navManager
    }
}

extension NavigationManager {
    @MainActor
    private func applyMenuOnPlay(_ menuOnPlay: MenuOnPlay) {
        switch menuOnPlay {
        case .hide:
            #if os(macOS)
            toggleSidebar(show: false)
            #else
            withAnimation {
                if SheetPositionReader.shared.bigScreen || Device.isVision {
                    UserDefaults.standard.set(true, forKey: Const.hideControlsFullscreen)
                }
                SheetPositionReader.shared.setDetentMinimumSheet()
            }
            #endif
        case .lower:
            #if os(iOS)
            let sheetPos = SheetPositionReader.shared
            let player = PlayerManager.shared
            if !sheetPos.landscapeFullscreen, let video = player.incomingVideo ?? player.video {
                withAnimation {
                    sheetPos.setDetentVideoPlayer(for: video)
                }
            }
            #endif
        case .nothing:
            break
        }
    }
}

enum NavManagerCodingKeys: CodingKey {
    case showMenu,
         tab,
         askForReviewPoints,
         askForReviewCount,
         presentedLibrary,
         presentedInbox,
         queueTag,
         playerTab
}

enum NavigationTab: String, Codable, CustomStringConvertible {
    case inbox
    case queue
    case library
    case browser
    case search

    var description: String {
        switch self {
        case .inbox:
            return String(localized: "inbox")
        case .queue:
            return String(localized: "queue")
        case .library:
            return String(localized: "library")
        case .browser:
            return String(localized: "browserShort")
        case .search:
            return String(localized: "search")
        }
    }

    var stringKey: LocalizedStringKey {
        switch self {
        case .inbox:
            return "inbox"
        case .queue:
            return "queue"
        case .library:
            return "library"
        case .browser:
            return "browserShort"
        case .search:
            return "search"
        }
    }
}

enum ControlNavigationTab: Int, Codable {
    case controls
    case chapterDescription
}
