//
//  MiniPlayerLayout.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct MiniPlayerLayout<Content: View>: View {
    @Environment(PlayerManager.self) var player
    var hideMiniPlayer: Bool
    var handleMiniPlayerTap: () -> Void
    /// An audio episode animates the size change at the cover art itself instead — see
    /// `AVPlayerView.artworkLayout`. Animating it here wraps the whole player subtree.
    var animatesLayout: Bool = true
    /// The collapsed player's width: the title starts after it, the same as when the two were laid
    /// out side by side.
    var miniPlayerWidth: CGFloat
    var titleVideo: Video?
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack(alignment: .leading) {
            // Behind the player rather than beside it, already where it ends up: the player shrinking uncovers it,
            // instead of it appearing on top of the video or the cover art.
            Group {
                if !hideMiniPlayer {
                    HStack {
                        Color.clear
                            .frame(width: miniPlayerWidth + PlayerView.miniPlayerHorizontalPadding, height: 0)

                        MiniPlayerContent(
                            videoTitle: (titleVideo ?? player.video)?.title,
                            channelTitle: (titleVideo ?? player.video)?.subscription?.title,
                            handleMiniPlayerTap: handleMiniPlayerTap
                        )
                    }
                    .frame(height: Const.playerAboveSheetHeight)
                    // going back it has to outlive the player growing, so the fade only starts once it's covered
                    .transition(.asymmetric(
                        insertion: titleInsertion,
                        removal: .opacity.animation(.easeOut(duration: 0.1).delay(0.25))
                    ))
                }
            }
            // its own, since the audio layout leaves the subtree below unanimated
            .animation(.linear(duration: 0.35), value: hideMiniPlayer)
            // while it's covered the player owns every tap
            .allowsHitTesting(!hideMiniPlayer)

            content()
        }
        .animation(animatesLayout ? .bouncy(duration: 0.4) : nil, value: hideMiniPlayer)
        .frame(height: !hideMiniPlayer ? Const.playerAboveSheetHeight : nil)
    }

    /// The outgoing video's title stays out until the transition covers it.
    private var titleInsertion: AnyTransition {
        player.incomingVideo == nil
            ? .identity
            : .opacity.animation(.linear(duration: 0.1).delay(PlayerManager.videoTransitionFade))
    }
}

/// The mini player at the top of the description page, standing in for the cover art that swiped away with the first
/// page.
struct InlineMiniPlayer: View {
    @Environment(PlayerManager.self) var player

    var video: Video?
    var goToControls: () -> Void

    var body: some View {
        MiniPlayerLayout(hideMiniPlayer: false,
                         handleMiniPlayerTap: goToControls,
                         miniPlayerWidth: miniPlayerWidth,
                         titleVideo: video) {
            VideoArtwork(video: video, isMiniPlayer: true)
                .frame(width: miniPlayerWidth, height: PlayerView.miniPlayerHeight)
                .overlay {
                    Color.tappableClear
                        .onTapGesture(perform: goToControls)
                }
                .padding(.leading, PlayerView.miniPlayerHorizontalPadding)
        }
    }

    private var miniPlayerWidth: CGFloat {
        video.map(player.miniPlayerWidth) ?? player.miniPlayerWidth
    }
}
