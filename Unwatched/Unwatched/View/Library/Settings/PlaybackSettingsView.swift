//
//  PlaybackSettingsView.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct PlaybackSettingsView: View {
    @AppStorage(Const.fullscreenControlsSetting) var fullscreenControlsSetting: FullscreenControls = .autoHide
    @AppStorage(Const.continuousPlay) var continuousPlay: Bool = false
    @AppStorage(Const.shufflePlay) var shufflePlay: Bool = false
    @AppStorage(Const.markWatchedOnEnded) var markWatchedOnEnded: Bool = true
    @AppStorage(Const.menuOnPlay) var menuOnPlay: MenuOnPlay = .defaultValue
    @AppStorage(Const.playVideoFullscreen) var playVideoFullscreen: Bool = false
    @AppStorage(Const.returnToQueue) var returnToQueue: Bool = true
    @AppStorage(Const.rotateOnPlay) var rotateOnPlay: Bool = false
    @AppStorage(Const.originalAudio) var originalAudio: Bool = true
    @AppStorage(Const.playerType) var playerType: PlayerTypeSetting = .defaultValue
    @AppStorage(Const.preferPlayerType) var preferPlayerType: Bool = false
    @AppStorage(Const.nativePlayerFallback) var nativePlayerFallback: Bool = true
    @AppStorage(Const.pipAutoEnable) var pipAutoEnable: Bool = true
    @AppStorage(Const.backgroundPlayback) var backgroundPlayback: Bool = true
    @AppStorage(Const.nativeQualityWifi) var nativeQualityWifi: Int = 0
    @AppStorage(Const.nativeQualityCellular) var nativeQualityCellular: Int = 0
    @Environment(PlayerManager.self) var player
    #if os(visionOS)
    @State private var spatial = SpatialVideoManager.shared
    #endif

    var body: some View {
        ZStack {
            MyBackgroundColor()
            @Bindable var player = player

            MyForm {
                #if os(iOS)
                MySection {
                    NavigationLink(value: LibraryDestination.settingsPlayerType) {
                        LabeledContent("playerType") {
                            Text(playerType.description)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                #endif

                MySection(footer: "preferPlayerTypeHelper") {
                    Toggle(isOn: $preferPlayerType) {
                        Text("preferPlayerType")
                    }
                }

                #if os(iOS)
                MySection(footer: "nativePlayerFallbackHelper") {
                    Toggle(isOn: $nativePlayerFallback) {
                        Text("nativePlayerFallback")
                    }
                }
                .onChange(of: nativePlayerFallback) {
                    MediaSuggestionService.refreshSuggestions()
                }
                #endif

                #if os(iOS) || os(visionOS)
                MySection("backgroundPlaybackSettings", footer: "pipAutoEnableHelper") {
                    Toggle(isOn: $pipAutoEnable) {
                        Text("pipAutoEnable")
                    }
                    #if os(iOS)
                    Toggle(isOn: $backgroundPlayback) {
                        Text("continueAudio")
                    }
                    #endif
                }
                #endif

                MySection("videoQuality", footer: "nativeVideoQualityHelper") {
                    qualityPicker("videoQualityWifi", selection: $nativeQualityWifi)
                    qualityPicker("videoQualityCellular", selection: $nativeQualityCellular)
                }

                #if os(visionOS)
                MySection(footer: "spatialVideo3DHelper") {
                    @Bindable var spatial = spatial
                    Toggle(isOn: $spatial.prefers3D) {
                        Text("spatialVideo3D")
                        Text("experimental")
                    }
                }
                #endif

                if Device.supportsFullscreenControls {
                    MySection(footer: "showFullscreenControlsHelper") {
                        Picker("fullscreenControls", selection: $fullscreenControlsSetting) {
                            ForEach(FullscreenControls.allCases, id: \.self) { option in
                                Text(option.description)
                                    .tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                }

                MySection {
                    Toggle(isOn: $originalAudio) {
                        Text("forceOriginalAudio")
                    }
                    .onChange(of: originalAudio) { _, _ in
                        PlayerManager.reloadPlayer()
                    }

                    #if os(iOS)
                    Toggle(isOn: $playVideoFullscreen) {
                        Text("startVideosInFullscreen")
                    }
                    #endif
                }

                MySection(footer: "continuousPlayHelper") {
                    Toggle(isOn: $player.isRepeating) {
                        Text("loopMedia")
                    }

                    Toggle(isOn: $continuousPlay) {
                        Text("continuousPlay")
                    }

                    Toggle(isOn: $shufflePlay) {
                        Text("shuffle")
                    }
                }

                MySection(footer: "markWatchedOnEndedHelper") {
                    Toggle(isOn: $markWatchedOnEnded) {
                        Text("markWatchedOnEnded")
                    }
                }

                MySection("onPlaySettings") {
                    Picker("menuOnPlay", selection: $menuOnPlay) {
                        ForEach(MenuOnPlay.options, id: \.self) { option in
                            Text(option.description)
                                .tag(option)
                        }
                    }
                    .pickerStyle(.menu)

                    Toggle(isOn: $returnToQueue) {
                        Text("returnToQueue")
                    }

                    if Device.isIphone {
                        Toggle(isOn: $rotateOnPlay) {
                            Text("rotateOnPlay")
                        }
                    }
                }

                HideControlsSettings()

                SwipeGestureSettings()

                TemporaryPlaybackSpeedSettings()
            }
            .myNavigationTitle("playback")
        }
    }

    func qualityPicker(_ title: LocalizedStringKey, selection: Binding<Int>) -> some View {
        Picker(title, selection: selection) {
            ForEach(StreamQualityHelper.preferenceOptions, id: \.self) { height in
                Group {
                    if height == 0 {
                        Text("qualityAuto")
                    } else {
                        Text(verbatim: "\(height)p")
                    }
                }
                .tag(height)
            }
        }
        .pickerStyle(.menu)
    }
}

#Preview {
    PlaybackSettingsView()
        .environment(PlayerManager())
}
