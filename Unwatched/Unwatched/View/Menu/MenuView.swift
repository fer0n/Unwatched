//
//  MenuView.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

struct MenuView: View {
    @Environment(NavigationManager.self) var navManager
    @Environment(\.bigScreenLayout) var bigScreenLayout
    @AppStorage(Const.themeColor) var theme = ThemeColor()

    var body: some View {
        @Bindable var navManager = navManager

        tabs
            .environment(\.horizontalSizeClass, .compact)
            .browserViewSheet(navManager: $navManager)
            .premiumOfferSheet()
            .tagEditSheet()
            .deferRequestSheet()
            .createStackSheet()
            .renameStackAlert()
            // not on the root: an alert there can't present while the menu sheet is up
            .acceptsSyncRequests()
            .storeRecoveryNotice()
            .background {
                (Const.macOS26 || Device.isVision
                    ? Color.clear
                    : Color.backgroundColor)
                    .ignoresSafeArea(.all)
            }
    }

    @ViewBuilder
    var tabs: some View {
        #if os(iOS)
        if MenuTabBarController.usesProminentPlayButton && !bigScreenLayout {
            MenuTabBar()
                .ignoresSafeArea()
        } else {
            // no role: .search here — a search-role tab always renders detached from the
            // others, which only makes sense once the play button takes that treatment instead
            tabView(searchRole: nil)
                .horizontalBars()
        }
        #else
        tabView(searchRole: .search)
        #endif
    }

    @ViewBuilder
    func tabView(searchRole: TabRole?) -> some View {
        @Bindable var navManager = navManager

        ScrollViewReader { proxy in
            TabView(selection: $navManager.tab.onUpdate { newValue in
                handleTabChanged(newValue, proxy)
            }) {
                Tab(value: NavigationTab.queue) {
                    QueueTabItemView()
                        .spatialHidesTabBar()
                } label: {
                    QueueTabLabel()
                }

                Tab(value: NavigationTab.inbox) {
                    InboxTabItemView()
                        .spatialHidesTabBar()
                } label: {
                    InboxTabLabel()
                }

                Tab(value: NavigationTab.library) {
                    LibraryView()
                        .spatialHidesTabBar()
                } label: {
                    MenuTabLabel(image: Image(systemName: "books.vertical"), tag: .library)
                }

                if let searchRole {
                    Tab(value: NavigationTab.search, role: searchRole) {
                        SearchView()
                            .spatialHidesTabBar()
                    }
                } else {
                    Tab(value: NavigationTab.search) {
                        SearchView()
                            .spatialHidesTabBar()
                    } label: {
                        MenuTabLabel(image: Image(systemName: "magnifyingglass"), tag: .search)
                    }
                }
            }
            .environment(\.scrollViewProxy, proxy)
            .tint(!navManager.visibleChannelPages.isEmpty ? .neutralAccentColor : theme.color)
        }
    }

    @MainActor
    func handleTabChanged(_ newTab: NavigationTab, _ proxy: ScrollViewProxy) {
        Log.info("handleTabChanged \(newTab.rawValue)")
        if newTab == navManager.tab {
            let isTopView = navManager.handleTappedTwice()
            #if os(visionOS) || os(iOS)
            // Tapping the search tab again asks for a new search; the results page pops on its own.
            if newTab == .search && isTopView {
                navManager.pendingSearchFocus = true
            }
            #endif
            Task { @MainActor in
                withAnimation {
                    if isTopView {
                        proxy.scrollTo(navManager.topListItemId, anchor: .bottom)
                    }
                }
            }
        } else if newTab == .search {
            #if os(macOS) || os(iOS)
            if navManager.searchTabShouldAutoFocus {
                navManager.pendingSearchFocus = true
            }
            #endif
        }
    }
}

#Preview {
    MenuView()
        .modelContainer(DataProvider.previewContainer)
        .environment(NavigationManager.getDummy())
        .environment(RefreshManager())
        .environment(Alerter())
        .environment(PlayerManager())
        .environment(ImageCacheManager())
}
