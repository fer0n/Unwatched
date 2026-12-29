//
//  HelpCommands.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct AppCommands: Commands {
    @Environment(\.openWindow) var openWindow
    @State var navManager = NavigationManager.shared
    @AppStorage(Const.isFakePip) var isFakePip = false

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Section {
                Link(destination: UrlService.writeReviewUrl) {
                    Text("rateUnwatched")
                }
            }
        }

        // before the system's Find item, which also claims ⌘F
        CommandGroup(before: .textEditing) {
            Section {
                PlayerShortcut.focusSearch.render()
            }
        }

        CommandGroup(after: .toolbar) {
            Section {
                Menu {
                    PlayerShortcut.goToQueue.render()
                    PlayerShortcut.goToInbox.render()
                    PlayerShortcut.goToLibrary.render()
                    PlayerShortcut.goToSearch.render()
                } label: {
                    Text("goToTab")
                }

                #if os(macOS)
                // the sidebar's back button can't always be clicked (#227)
                Button("goBack") {
                    navManager.popCurrentTab()
                }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!navManager.canPopCurrentTab)
                #endif
            }

            Section {
                PlayerShortcut.refresh.render()
                #if os(macOS)
                // the toolbar's refresh button has no menu on macOS
                Button("hardReload") {
                    Task { await RefreshManager.shared.refreshAll(hardRefresh: true) }
                }
                #endif
                PlayerShortcut.reloadPlayer.render()
            }

            Section {
                PlayerShortcut.hideControls.render()
                PlayerShortcut.toggleFullscreen.render()
            }

            #if os(macOS)
            Section {
                Button {
                    isFakePip.toggle()
                } label: {
                    Label(String(localized: "togglePip"), systemImage: "pip.fill")
                }
                .keyboardShortcut("p", modifiers: .command)
            }
            #endif
        }

        #if os(macOS)
        CommandGroup(after: .windowList) {
            Section {
                Button("browser") {
                    openWindow(id: Const.windowBrowser)
                }
                .keyboardShortcut("B", modifiers: .command)

                // the browser with the playing video, like "View in Browser"
                Button(PlayerShortcut.openInAppBrowser.title) {
                    PlayerShortcut.openInAppBrowser.trigger()
                }
                .keyboardShortcut("B", modifiers: [.command, .shift])
            }
        }
        #endif

        CommandGroup(after: .importExport) {
            #if os(macOS)
            Section {
                Button("pasteUrl") {
                    NotificationCenter.default.post(name: .pasteUrl, object: nil)
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            #endif

            Section {
                Button("importSubscriptions") {
                    navManager.presentOnboarding()
                }
            }

            Section {
                ExportSubscriptionsShareLink(showsMenuTitle: false) {
                    Text("exportSubscriptions")
                }
            }
        }

        CommandGroup(replacing: .help) {
            Button("unwatchedHelp") {
                openWindow(id: Const.windowHelp)
            }
            .keyboardShortcut("?", modifiers: .command)

            Link(destination: UrlService.issuesUrl) {
                Text("reportAnIssue")
            }

            Section {
                Link(destination: UrlService.getEmailUrl(body: Device.versionInfo)) {
                    Text("contactUs")
                }

                Link(destination: UrlService.githubUrl) {
                    Text("unwatchedOnGithub")
                }

                Link(destination: UrlService.mastodonUrl) {
                    Text("unwatchedOnMastodon")
                }

                Link(destination: UrlService.blueskyUrl) {
                    Text("unwatchedOnBluesky")
                }
            }
        }
    }
}
