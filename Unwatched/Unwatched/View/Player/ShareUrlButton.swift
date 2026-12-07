//
//  ShareUrlButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Takes the PiP button's spot for audio episodes, where PiP has no picture to show.
struct ShareUrlButton: View {
    @Environment(PlayerManager.self) var player

    #if os(iOS)
    @State var shareRequest: IdentifiableURL?

    var body: some View {
        Button {
            guard let video = player.video,
                  let url = UrlService.getShareUrl(video).flatMap(URL.init(string:)) else { return }
            shareRequest = IdentifiableURL(url: url)
            Signal.interaction("Player.ShareUrl")
        } label: {
            icon(Const.shareSF)
        }
        .buttonStyle(.plain)
        .background(ShareSheetPresenter(request: shareRequest))
        .help(Text("shareVideo"))
        .accessibilityLabel(Text("shareVideo"))
    }
    #else
    @State var copied = false

    var body: some View {
        Button(action: copy) {
            icon(copied ? "checkmark" : Const.shareSF)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(s: 1)
            withAnimation {
                copied = false
            }
        }
        .sensoryFeedback(Const.sensoryFeedback, trigger: copied) { _, isCopied in
            isCopied
        }
        .help(Text("copyUrl"))
        .accessibilityLabel(Text("copyUrl"))
    }

    func copy() {
        guard let video = player.video, let url = UrlService.getShareUrl(video) else { return }
        ClipboardService.set(url)
        Signal.interaction("Player.CopyUrl")
        withAnimation {
            copied = true
        }
    }
    #endif

    func icon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .playerToggleModifier(isOn: false, isSmall: true)
    }
}
