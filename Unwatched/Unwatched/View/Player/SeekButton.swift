//
//  SeekButton.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CoreSeekButton<Content>: View where Content: View {
    @Environment(PlayerManager.self) var player
    @State private var hapticToggle = false

    private let contentImage: ((Image, _ tapTrigger: Bool) -> Content)
    let forward: Bool

    init(
        forward: Bool,
        @ViewBuilder content: @escaping (Image, _ tapTrigger: Bool) -> Content
    ) {
        self.forward = forward
        self.contentImage = content
    }

    var body: some View {
        let label = forward
            ? String(localized: "seekForward\(Int(player.userSeekSeconds))")
            : String(localized: "seekBackward\(Int(player.userSeekSeconds))")

        Button {
            _ = forward ? player.seekForward() : player.seekBackward()
            hapticToggle.toggle()
        } label: {
            let symbol = SeekSymbol.name(forward: forward, seconds: player.userSeekSeconds)
            contentImage(Image(systemName: symbol), hapticToggle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label, shortcut: forward ? .seekForwardCustom : .seekBackwardCustom)
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }
}

struct SeekButtonLabel: View {
    static let textRatio: CGFloat = 0.36
    private static let glyphRatio: CGFloat = 0.47

    @Environment(PlayerManager.self) private var player
    @AppStorage(Const.seekButtonsShowNumber) private var showNumber = Const.seekButtonsShowNumberDefault

    let image: Image
    let forward: Bool
    let size: CGFloat
    let tapTrigger: Bool

    var body: some View {
        if showNumber {
            SeekNumberLabel(
                seconds: player.userSeekSeconds,
                forward: forward,
                size: size * Self.textRatio,
                tapTrigger: tapTrigger
            )
        } else {
            image
                .font(.system(size: size * Self.glyphRatio))
                .fontWeight(.medium)
                // the glyph isn't optically centered within the symbol's bounding box
                .offset(y: -0.7)
        }
    }
}

struct SeekButton: View {
    private static let contentScale: CGFloat = 0.9

    let forward: Bool
    var isSmall: Bool = false

    @ScaledMetric private var smallSize: CGFloat = PlayerToggleModifier.baseSmallSize
    @ScaledMetric private var normalSize: CGFloat = PlayerToggleModifier.baseNormalSize

    var body: some View {
        CoreSeekButton(forward: forward) { image, tapTrigger in
            SeekButtonLabel(image: image, forward: forward, size: size * Self.contentScale, tapTrigger: tapTrigger)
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
