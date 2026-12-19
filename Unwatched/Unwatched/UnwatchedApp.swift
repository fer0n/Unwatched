//
//  UnwatchedApp.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import TipKit
import UnwatchedShared

@main
struct UnwatchedApp: App {
    #if os(iOS) || os(visionOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    #endif

    @AppStorage(Const.isFakePip) var isFakePip = false

    @State var player = PlayerManager.shared
    @State var refresher = RefreshManager.shared

    @State var sharedModelContainer: ModelContainer = DataProvider.shared.container

    private var isPipWindow: Bool {
        isFakePip && DataProvider.shared.openFailure == nil
    }

    private var app: some View {
        SetupView()
            .task {
                SponsorBlockSegmentSetting.migrateSkipSponsorSegmentsIfNeeded()
                UserDataService.migrateBackupContentSettingsIfNeeded()
                UserDataService.migrateKeepMediaSettingsIfNeeded()
                UserDataService.migratePodcastCellularSettingIfNeeded()
                UserDataService.migrateMenuOnPlayIfNeeded()
                UserDataService.removeSettingsWithoutControl()
                UserDataService.migrateTealAppIconIfNeeded()
                UserDataService.resetHiddenLiveStreamIdsIfNeeded()
                try? Tips.configure([
                    .displayFrequency(.immediate),
                    .datastoreLocation(.applicationDefault)
                ])
            }
            .modelContainer(sharedModelContainer)
            .environment(player)
            .environment(refresher)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if let storeFailure = DataProvider.shared.openFailure {
                    StoreErrorView(failure: storeFailure)
                } else {
                    app
                }
            }
            .onAppear {
                #if os(macOS)
                appDelegate.handleAppear()
                #endif
            }

            #if os(macOS)
            // without this, every incoming unwatched:// link opens a second window,
            // which then fights over the shared web view and app delegate state
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            // a pinned fullscreen toolbar covers SidebarPage's header
            .windowToolbarFullScreenVisibility(.onHover)
            .frame(
                minWidth: isPipWindow ? 300 : nil,
                idealWidth: isPipWindow ? 400 : 1000,
                minHeight: isPipWindow ? 100 : MacOSSplitView.minWindowSize.height,
                idealHeight: isPipWindow ? 100 : 700
            )
            #elseif os(visionOS)
            // with the immersive space the app supports several scenes: keep links in this window
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            .frame(minWidth: 900, minHeight: 500)
            .spatialWindowBackground()
            #endif
        }
        #if os(visionOS)
        .windowResizability(.contentSize)
        // the window draws its own glass, so that it can disappear in the immersive space
        .windowStyle(.plain)
        #endif
        .commands {
            if DataProvider.shared.openFailure == nil {
                PlayerCommands()
                AppCommands()
            }
            #if os(visionOS)
            // one main window: the player's state is shared
            CommandGroup(replacing: .newItem) {}
            #endif
        }

        #if os(visionOS)
        SpatialImmersiveSpace()
        #endif

        #if os(macOS)
        Settings {
            if DataProvider.shared.openFailure == nil {
                SettingsWindowView()
                    .environment(player)
                    .environment(ImageCacheManager.shared)
                    .environment(NavigationManager.shared)
            }
        }

        Window("faq", id: Const.windowHelp) {
            FaqWindow()
        }
        .windowResizability(.contentSize)

        Window("browser", id: Const.windowBrowser) {
            BrowserWindow()
                .environment(refresher)
                .environment(player)
                // workaround: YouTube dark mode doesn't work on macOS & tips become invisible
                .environment(\.colorScheme, .light)
        }
        .windowResizability(.contentSize)

        Window("unwatchedPremium", id: Const.windowPremium) {
            PremiumOfferView()
                .frame(width: 450, height: 650)
        }
        .windowResizability(.contentSize)
        #endif
    }
}
