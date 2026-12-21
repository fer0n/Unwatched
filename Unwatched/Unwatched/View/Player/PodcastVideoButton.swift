//
//  PodcastVideoButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Switches a podcast episode between its audio and its video, in the player type button's place
struct PodcastVideoButton<Content: View>: View {
    @Environment(PlayerManager.self) var player
    @State var hapticToggle = false

    var extraGroups: [MenuActionGroup] = []
    @ViewBuilder let contentImage: (Image) -> Content

    var body: some View {
        let playsVideo = player.playsPodcastVideo
        let action = String(localized: playsVideo ? "playPodcastAudio" : "playPodcastVideo")
        contentImage(Image(systemName: playsVideo ? "film.fill" : "headphones"))
            .contentTransition(.symbolEffect(.replace.magic(fallback: .replace)))
            .animation(.default, value: playsVideo)
            .modifier(PendingSwitchEffect(isPending: player.isPodcastSwitchPending))
            .buttonWithMenu(accessibilityLabel: action, groups: extraGroups) {
                player.togglePodcastVideo()
                hapticToggle.toggle()
                Signal.interaction("Player.MoreMenu", "podcastVideoButton")
            }
            .help(action)
            .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }
}
