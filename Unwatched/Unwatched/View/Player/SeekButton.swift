//
//  SeekButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CoreSeekButton<Content>: View where Content: View {
    @Environment(PlayerManager.self) var player
    @State private var hapticToggle = false

    private let content: ((_ tapTrigger: Bool) -> Content)
    let forward: Bool

    init(
        forward: Bool,
        @ViewBuilder content: @escaping (_ tapTrigger: Bool) -> Content
    ) {
        self.forward = forward
        self.content = content
    }

    var body: some View {
        let label = forward
            ? String(localized: "seekForward\(Int(player.userSeekSeconds))")
            : String(localized: "seekBackward\(Int(player.userSeekSeconds))")

        Button {
            _ = forward ? player.seekForward() : player.seekBackward()
            hapticToggle.toggle()
        } label: {
            content(hapticToggle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label, shortcut: forward ? .seekForwardCustom : .seekBackwardCustom)
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }
}

struct SeekButtonLabel: View {
    static let textRatio: CGFloat = 0.36

    @Environment(PlayerManager.self) private var player

    let forward: Bool
    let size: CGFloat
    let tapTrigger: Bool

    var body: some View {
        SeekNumberLabel(
            seconds: player.userSeekSeconds,
            forward: forward,
            size: size * Self.textRatio,
            tapTrigger: tapTrigger
        )
    }
}

struct SeekButton: View {
    private static let contentScale: CGFloat = 0.9

    let forward: Bool
    var isSmall: Bool = false

    @ScaledMetric private var smallSize: CGFloat = PlayerToggleModifier.baseSmallSize
    @ScaledMetric private var normalSize: CGFloat = PlayerToggleModifier.baseNormalSize

    var body: some View {
        CoreSeekButton(forward: forward) { tapTrigger in
            SeekButtonLabel(forward: forward, size: size * Self.contentScale, tapTrigger: tapTrigger)
                .playerToggleModifier(isOn: false, isSmall: isSmall)
        }
        .geometryGroup()
    }

    private var size: CGFloat {
        isSmall ? smallSize : normalSize
    }
}

#Preview {
    HStack {
        SeekButton(forward: false)
        SeekButton(forward: true)
    }
    .modelContainer(DataProvider.previewContainer)
    .environment(PlayerManager())
}
