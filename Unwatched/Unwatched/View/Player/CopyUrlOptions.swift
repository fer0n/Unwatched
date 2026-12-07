//
//  CopyUrlOptions.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CopyUrlOptions: View {
    @AppStorage(Const.copyAppUrl) var copyAppUrl: Bool = false

    var asSection: Bool = false
    var video: Video
    var getTimestamp: (() -> Double)?
    var share: ((URL) -> Void)?
    var onCopied: (() -> Void)?

    var body: some View {
        if asSection {
            Section(title) {
                options
            }
        } else {
            Menu {
                options
            } label: {
                Text(title)
                Image(systemName: Const.shareSF)
            }
        }
    }

    var title: LocalizedStringKey {
        share == nil ? "copyUrl" : "shareVideo"
    }

    @ViewBuilder
    var options: some View {
        copyUrlButton
        copyUrlTimestampButton
        if !video.isPodcast {
            copyPlaylistUrlButton
            Divider()
            copyChannelUrlButton
        }
        Divider()
        appUrlToggle
    }

    var appUrlToggle: some View {
        let toggle = Button {
            copyAppUrl.toggle()
        } label: {
            Text("appUrlMenu")
            Text("appUrlSubtitle")
            Image(systemName: copyAppUrl ? "checkmark.square.fill" : "square")
        }
        .accessibilityAddTraits(copyAppUrl ? .isSelected : [])
        #if os(macOS)
        return toggle
        #else
        return toggle.menuActionDismissBehavior(.disabled)
        #endif
    }

    @ViewBuilder
    var copyChannelUrlButton: some View {
        if video.subscription != nil {
            Button {
                if let channel = video.subscription,
                   let urlString = UrlService.getYoutubeUrl(
                    userName: channel.youtubeUserName,
                    channelId: channel.youtubeChannelId,
                    mobile: false,
                    videosSubPath: false) {
                    deliver(urlString, "channel")
                }
            } label: {
                Label("channel", systemImage: "person.fill")
            }
        }
    }

    @ViewBuilder
    var copyPlaylistUrlButton: some View {
        if let playlistId = video.subscription?.youtubePlaylistId {
            Button {
                if let urlString = UrlService.getYoutubeUrl(
                    playlistId: playlistId,
                    mobile: false
                ) {
                    deliver(urlString, "playlist")
                }
            } label: {
                Text("playlist")
                iconPlaceholder
            }
        }
    }

    @ViewBuilder
    var copyUrlButton: some View {
        Button {
            guard let url = UrlService.getShareUrl(video) else { return }
            deliver(url, "video")
        } label: {
            Label("video", systemImage: "play.rectangle.fill")
                .fontWeight(.black)
        }
    }

    @ViewBuilder
    var copyUrlTimestampButton: some View {
        if let getTimestamp {
            Button {
                guard let url = UrlService.getShareUrl(video, timestamp: getTimestamp()) else { return }
                deliver(url, "timestamp")
            } label: {
                Text("videoAtTimestamp")
                iconPlaceholder
            }
        }
    }

    // Workaround: iOS 27 menus stopped indenting icon-less rows; remove once fixed
    @ViewBuilder
    var iconPlaceholder: some View {
        #if os(iOS)
        Image(size: CGSize(width: 1, height: 1)) { _ in }
        #endif
    }

    func deliver(_ url: String, _ option: String) {
        if let share {
            guard let url = URL(string: url) else { return }
            share(url)
            Signal.interaction("Player.MoreMenu", "shareUrl", parameters: ["option": option])
            return
        }
        ClipboardService.set(url)
        Signal.interaction("Player.MoreMenu", "copyUrl", parameters: ["option": option])
        onCopied?()
    }
}
