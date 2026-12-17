//
//  SettingsView.swift
//  Unwatched
//

import SwiftUI
import OSLog
import UnwatchedShared

struct SettingsView: View {
    @Environment(NavigationManager.self) var navManager
    @AppStorage(Const.themeColor) var theme = ThemeColor()

    var body: some View {
        ZStack {
            MyBackgroundColor(macOS: false)

            MyForm {
                MySection {
                    PremiumNavListItem()
                }

                MySection("app") {
                    NavigationLink(value: LibraryDestination.settingsNewVideos) {
                        Label("generalSettings", systemImage: Const.settingsViewSF)
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsInbox) {
                        Label("inbox", systemImage: "tray.fill")
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsQueue) {
                        Label("queue", systemImage: "rectangle.stack.fill")
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsSearch) {
                        Label("search", systemImage: "magnifyingglass")
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsPlayback) {
                        Label("playback", systemImage: Const.playbackSettingsSF)
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsPodcastDownloads) {
                        Label("podcasts", systemImage: Const.downloadedSF)
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsNotifications) {
                        Label("notifications", systemImage: Const.notificationsSettingsSF)
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.filter) {
                        Label("mediaFilter", systemImage: Const.filterSettingsSF)
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsChapters) {
                        Label("chapters", systemImage: Const.chaptersSF)
                            .fontWeight(.listRow)
                    }

                    NavigationLink(value: LibraryDestination.settingsAppearance) {
                        Label("appearance", systemImage: Const.appearanceSettingsSF)
                            .fontWeight(.listRow)
                    }
                }

                MySection("userData") {
                    YoutubeLoginButton()

                    Button {
                        navManager.presentOnboarding()
                    } label: {
                        LibraryNavListItem("importSubscriptions", systemName: "square.and.arrow.down.fill")
                    }
                    ExportSubscriptionsShareLink {
                        LibraryNavListItem("exportSubscriptions", systemName: "square.and.arrow.up.fill")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    NavigationLink(value: LibraryDestination.userData) {
                        Label("userData", systemImage: Const.userDataSettingsSF)
                            .fontWeight(.listRow)
                    }
                    NavigationLink(value: LibraryDestination.privacy) {
                        Label("privacyPolicy", systemImage: "checkmark.shield.fill")
                            .fontWeight(.listRow)
                    }
                }

                MySection("sendFeedback") {
                    Link(destination: UrlService.writeReviewUrl) {
                        LibraryNavListItem("rateUnwatched", systemName: "star.fill")
                    }
                    .settingsListRow()
                    NavigationLink(value: LibraryDestination.help) {
                        Label("feedbackAndFaq", systemImage: Const.contactMailSF)
                            .fontWeight(.listRow)
                    }
                    Link(destination: UrlService.githubUrl) {
                        LibraryNavListItem("unwatchedOnGithub", imageName: "github-logo")
                    }
                    .settingsListRow()
                    Link(destination: UrlService.mastodonUrl) {
                        LibraryNavListItem("unwatchedOnMastodon", imageName: "mastodon-logo")
                    }
                    .settingsListRow()
                    Link(destination: UrlService.blueskyUrl) {
                        LibraryNavListItem("unwatchedOnBluesky", imageName: "bluesky_logo")
                    }
                    .settingsListRow()
                }

                MySection {
                    Link(destination: UrlService.releasesUrl) {
                        LibraryNavListItem(
                            "releases",
                            systemName: "sparkles.2"
                        )
                    }
                    .settingsListRow()
                    Link(destination: UrlService.testFlightUrl) {
                        LibraryNavListItem(
                            "testFlight",
                            systemName: "airplane.departure"
                        )
                    }
                    .settingsListRow()
                    .contextMenu {
                        Button {
                            ClipboardService.set(UrlService.testFlightUrl.absoluteString)
                        } label: {
                            Label("copyUrl", systemImage: "document.on.document.fill")
                        }
                    }
                }
                .myListInsetBackground()

                Section {
                    ZStack {
                        UserTipsView()
                            .padding(.top)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(theme.color.mix(with: .black, by: 0.4))
                .foregroundStyle(theme.darkContrastColor)

                #if os(visionOS)
                NavigationLink(value: LibraryDestination.licenses) {
                    Label("licenses", systemImage: "doc.text")
                        .fontWeight(.listRow)
                }
                .myListInsetBackground()
                #endif

                NavigationLink(value: LibraryDestination.debug) {
                    Label("debug", systemImage: Const.debugSettingsSF)
                        .fontWeight(.listRow)
                }
                .myListInsetBackground()

                Section {
                    VersionAndBuildNumber()
                }
                .myListRowBackground()
            }
            .myNavigationTitle("settings")
            .myTint()
        }
    }
}

extension View {
    /// visionOS gives a `Link` in a list its own button chrome, which indents the row past
    /// the plain rows next to it, and its own hover effect instead of the row-wide highlight.
    func settingsListRow() -> some View {
        self
            #if os(visionOS)
            .buttonStyle(.plain)
            .hoverEffectDisabled()
            .listRowHoverEffect(.highlight)
        #endif
    }
}

#Preview {
    SettingsView()
        .previewEnvironments()
}
