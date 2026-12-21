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
            contentImage(Image(systemName: seekSymbol), hapticToggle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label, shortcut: forward ? .seekForwardCustom : .seekBackwardCustom)
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle)
    }

    /// The numbered symbols only exist for a handful of values; any other seek length falls back to the plain arrow
    /// rather than to a number that isn't the one being seeked.
    private var seekSymbol: String {
        let base = forward ? "goforward" : "gobackward"
        let seconds = Int(player.userSeekSeconds)
        let available: Set<Int> = [5, 10, 15, 30, 45, 60, 75, 90]
        return available.contains(seconds) ? "\(base).\(seconds)" : base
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
    let forward: Bool
    var isSmall: Bool = false

    @ScaledMetric private var smallSize: CGFloat = PlayerToggleModifier.baseSmallSize
    @ScaledMetric private var normalSize: CGFloat = PlayerToggleModifier.baseNormalSize

    var body: some View {
        CoreSeekButton(forward: forward) { image, tapTrigger in
            SeekButtonLabel(image: image, forward: forward, size: size, tapTrigger: tapTrigger)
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
