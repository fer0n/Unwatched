//
//  DebugView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct DebugView: View {
    @AppStorage(Const.monitorBackgroundFetchesNotification) var monitorBackgroundFetches: Bool = false
    @AppStorage(Const.backgroundPlayback) var backgroundPlayback: Bool = true
    @AppStorage(Const.playbackPositionBackup) var positionBackup: Bool = PlaybackPositionBackup.defaultEnabled
    @AppStorage(Const.blockDeadMediaHosts) var blockDeadMediaHosts: Bool = false
    @AppStorage(Const.seekButtonsShowNumber) var seekButtonsShowNumber = Const.seekButtonsShowNumberDefault
    @Environment(NavigationManager.self) var navManager

    #if os(iOS)
    @Environment(Alerter.self) var alerter
    #endif

    var body: some View {
        ZStack {
            MyBackgroundColor()

            MyForm {
                MySection {
                    Button {
                        navManager.presentSettingsSplash()
                    } label: {
                        Text("showSettingsSplash")
                    }
                }

                MySection("notifications") {
                    Toggle(isOn: $monitorBackgroundFetches) {
                        Text("monitorBackgroundFetches")
                    }
                }

                MySection("playback", footer: "playbackPositionBackupHelper") {
                    #if os(iOS)
                    Toggle(isOn: $backgroundPlayback) {
                        Text("backgroundPlayback")
                    }
                    #endif
                    Toggle(isOn: $positionBackup) {
                        Text("playbackPositionBackup")
                    }
                }

                MySection(footer: "Off shows arrows on the seek buttons, the double-tap overlay and the watch.") {
                    Toggle(isOn: $seekButtonsShowNumber) {
                        Text("Seek buttons show duration")
                    }
                }
                #if os(iOS)
                .onChange(of: seekButtonsShowNumber) {
                    WatchQueueProvider.pushRemoteState()
                }
                #endif

                MySection(footer: "blockDeadMediaHostsHelper") {
                    Toggle(isOn: $blockDeadMediaHosts) {
                        Text("blockDeadMediaHosts")
                    }
                    if blockDeadMediaHosts {
                        BlockedMediaHostsView()
                    }
                }
                .onChange(of: blockDeadMediaHosts) {
                    DeadMediaHosts.shared.update()
                }

                YoutubeApiKeyView()

                DebugLoggerView()
            }
        }
        #if os(iOS)
        .task(id: monitorBackgroundFetches) {
            if monitorBackgroundFetches {
                do {
                    try await NotificationManager.askNotificationPermission()
                } catch {
                    alerter.showError(error)
                }
            }
        }
        #endif
        .myNavigationTitle("debug")
    }
}

#Preview {
    DebugView()
        .environment(Alerter())
        .environment(NavigationManager())
}
