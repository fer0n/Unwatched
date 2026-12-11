//
//  CombinedPlaybackSpeedSetting.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct CombinedPlaybackSpeedSettingPlayer: View {
    @Environment(PlayerManager.self) var player

    @State var hapticToggle: Bool = false
    var spacing: CGFloat = 10
    var showTemporarySpeed = false
    var hasHaptics = true
    var isTransparent = true

    var body: some View {
        @Bindable var player = player
        let isOn = Binding(get: {
            player.video?.settingsSubscription?.customSpeedSetting != nil
        }, set: { value in
            player.setCustomSpeedEnabled(value)
            hapticToggle.toggle()
        })
        let isLocked = Binding(get: {
            player.hasSpeedLock
        }, set: { value in
            player.setSpeedLockEnabled(value)
            hapticToggle.toggle()
        })

        CombinedPlaybackSpeedSetting(
            selectedSpeed: $player.debouncedPlaybackSpeed,
            isOn: isOn,
            isLocked: isLocked,
            tagLock: .forPlayer(player) { hapticToggle.toggle() },
            hapticToggle: $hapticToggle,
            hasHaptics: hasHaptics,
            spacing: spacing,
            showTemporarySpeed: showTemporarySpeed,
            isTransparent: isTransparent
        )
        .onChange(of: player.video?.subscription) {
            // workaround
        }
        .overlay {
            if player.temporaryPlaybackSpeed != nil {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                player.temporaryPlaybackSpeed = nil
                            }
                    )
            }
        }
    }
}

struct CombinedPlaybackSpeedSetting: View {
    @ScaledMetric var controlHeight: CGFloat = PlayerToggleModifier.baseSmallSize

    @Binding var selectedSpeed: Double
    @Binding var isOn: Bool
    @Binding var isLocked: Bool
    var tagLock: TagSpeedLockOption?
    @Binding var hapticToggle: Bool

    let borderWidth: CGFloat = 2
    var hasHaptics = true

    var spacing: CGFloat = 10
    var showTemporarySpeed = false
    var isTransparent = true

    var body: some View {
        HStack(spacing: spacing) {
            InlineSpeedControl(
                selectedSpeed: $selectedSpeed,
                isOn: $isOn,
                isLocked: $isLocked,
                tagLock: tagLock,
                height: controlHeight,
                borderWidth: borderWidth,
                showTemporarySpeed: showTemporarySpeed,
                isTransparent: isTransparent
            )
        }
        .sensoryFeedback(Const.sensoryFeedback, trigger: hapticToggle) { _, _ in
            return hasHaptics
        }
    }
}

/// Vertically scrollable speed selection next to the speed lock, sharing one background.
/// Tapping the speed opens a menu that stays open while stepping, picking a common speed
/// or locking the speed to the current channel or tag.
struct InlineSpeedControl: View {
    @Environment(PlayerManager.self) var player
    @AppStorage(Const.trimSilence) var trimSilence: Bool = false

    @Binding var selectedSpeed: Double
    /// The channel lock, as the menu shows it.
    @Binding var isOn: Bool
    /// Any lock in effect, channel or tag.
    @Binding var isLocked: Bool
    var tagLock: TagSpeedLockOption?

    @State private var isInteracting = false

    private let iconOverlap: CGFloat = -8

    var height: CGFloat
    var borderWidth: CGFloat = 2
    var showTemporarySpeed = false
    var isTransparent = true

    var body: some View {
        HStack(spacing: 0) {
            CustomSettingsButton(isOn: $isLocked)
                .toggleStyle(
                    CustomSettingsToggleStyle(
                        imageOn: player.speedLockSF,
                        imageOff: Const.customPlaybackSpeedOffSF
                    )
                )
                .disabled(!player.canSetSpeedLock || hasTempSpeed)
                .padding(.leading, 3)
                .padding(.trailing, iconOverlap)

            speedSelection
                .modifier(SpeedCapBadge(speed: selectedSpeed))
                .help(
                    String(localized: "playbackSpeed"),
                    shortcuts: [PlayerShortcut.speedUp.primary, PlayerShortcut.slowDown.primary]
                )
                // no `disabled` while a temporary speed is set: toggling it rebuilds the label, which
                // resets the speed's scroll position. Taps are caught by the overlay in the player variant.
                .frame(maxHeight: .infinity)
                .padding(.trailing, showTemporarySpeed ? iconOverlap : 2)

            if showTemporarySpeed {
                Button {
                    player.toggleTemporaryPlaybackSpeed()
                } label: {
                    Image(systemName: "waveform")
                        .font(.title3)
                        .speedSettingsImageStyle(
                            isOn: hasTempSpeed,
                            imageOn: "gauge.with.needle.fill",
                            imageOff: "gauge.with.needle"
                        )
                }
                .buttonStyle(.plain)
                .help(String(localized: "temporarySpeed"), shortcut: player.temporarySpeedToggleShortcut)
                .accessibilityLabel("temporarySpeed")
            }
        }
        .font(.system(size: 18))
        .fontWidth(.condensed)
        .fontWeight(.semibold)
        .padding(borderWidth)
        .frame(height: height)
        .speedSelectionBackground(isTransparent: isTransparent)
        #if !os(visionOS)
        .playerControlBackground(in: Capsule())
        #endif
        .fixedSize(horizontal: true, vertical: false)
    }

    /// On iOS the menu is anchored on a `UIButton`: a SwiftUI `Menu` swallows every pan inside
    /// its label as of iOS 27, which would leave the speed unscrollable.
    @ViewBuilder
    var speedSelection: some View {
        #if os(iOS)
        SpeedMenuButton(
            selectedSpeed: $selectedSpeed,
            isOn: $isOn,
            canSetCustomSpeed: player.video?.subscription != nil,
            tagLock: tagLock,
            trimSilence: .forPlayer(player, isOn: trimSilence),
            accessibilityLabel: accessibilityLabel,
            speedCapNote: player.speedCapNote(for: selectedSpeed)
        ) {
            speedScroller
        }
        #else
        SpeedMenu(
            selectedSpeed: $selectedSpeed,
            isOn: $isOn,
            canSetCustomSpeed: player.video?.subscription != nil,
            tagLock: tagLock,
            trimSilence: .forPlayer(player, isOn: trimSilence)
        ) {
            speedScroller
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        #endif
    }

    var speedScroller: some View {
        FullscreenSpeedControlContent(
            value: selectedSpeed,
            onChange: { selectedSpeed = $0 },
            triggerInteraction: { },
            isInteracting: $isInteracting,
            fontSize: 18,
            fontWidth: .standard,
            frameWidth: 50
        )
        .foregroundStyle(Color.automaticBlack)
    }

    var hasTempSpeed: Bool {
        player.temporaryPlaybackSpeed != nil
    }

    var accessibilityLabel: String {
        let speedText = SpeedHelper.formatSpeed(selectedSpeed)
        return String(localized: "playbackSpeed \(speedText)")
    }
}

/// Shows the speed selection anchored to `label`, keeping it open while stepping through speeds.
/// A menu can't stay open on macOS, so a popover with hand-built entries is used there instead.
struct SpeedMenu<Label: View>: View {
    @Binding var selectedSpeed: Double
    @Binding var isOn: Bool

    var canSetCustomSpeed = true
    var customSettingLabel: LocalizedStringResource = "customSpeedSetting"
    var tagLock: TagSpeedLockOption?
    var trimSilence: TrimSilenceOption?
    var usePopover = false
    var arrowEdge: Edge?
    var onPopoverChange: ((Bool) -> Void)?
    @ViewBuilder var label: () -> Label

    @Environment(\.colorScheme) var colorScheme
    @State private var showPopover = false

    @Namespace private var namespace
    private let transitionId = "speedPopoverTransition"

    var showsPopover: Bool {
        #if os(macOS)
        true
        #else
        usePopover
        #endif
    }

    var body: some View {
        if showsPopover {
            popoverVariant
        } else {
            menuVariant
        }
    }

    // no button style: each call site brings its own, same as the menu below
    var popoverVariant: some View {
        Button {
            showPopover.toggle()
        } label: {
            label()
        }
        .modifier(MyMatchedTransitionSource(id: transitionId, namespace: namespace))
        .popover(isPresented: $showPopover, arrowEdge: arrowEdge ?? .top) {
            SpeedPopoverContent(
                selectedSpeed: $selectedSpeed,
                isOn: $isOn,
                canSetCustomSpeed: canSetCustomSpeed,
                customSettingLabel: customSettingLabel,
                tagLock: tagLock,
                trimSilence: trimSilence
            )
            .presentationCompactAdaptation(.popover)
            // the popover doesn't inherit the app's appearance
            .environment(\.colorScheme, colorScheme)
            #if os(iOS) || os(visionOS)
            .navigationTransition(
                .zoom(sourceID: transitionId, in: namespace)
            )
            #else
            .presentationBackground(Color.backgroundColor)
            #endif
        }
        .onChange(of: showPopover) {
            onPopoverChange?(showPopover)
        }
    }

    var menuVariant: some View {
        Menu {
            SpeedMenuContent(
                selectedSpeed: $selectedSpeed,
                isOn: $isOn,
                canSetCustomSpeed: canSetCustomSpeed,
                customSettingLabel: customSettingLabel,
                tagLock: tagLock,
                trimSilence: trimSilence
            )
        } label: {
            label()
        }
        .menuIndicator(.hidden)
        .environment(\.menuOrder, .fixed)
        #if !os(macOS)
        .menuActionDismissBehavior(.disabled)
        #endif
    }
}

/// `SpeedMenu` bound to the currently playing video
struct PlayerSpeedMenu<Label: View>: View {
    @Environment(PlayerManager.self) var player
    @AppStorage(Const.trimSilence) var trimSilence: Bool = false

    var usePopover = false
    var arrowEdge: Edge?
    var onPopoverChange: ((Bool) -> Void)?
    @ViewBuilder var label: () -> Label

    var body: some View {
        @Bindable var player = player
        let isOn = Binding(get: {
            player.video?.settingsSubscription?.customSpeedSetting != nil
        }, set: { value in
            player.setCustomSpeedEnabled(value)
        })

        SpeedMenu(
            selectedSpeed: $player.debouncedPlaybackSpeed,
            isOn: isOn,
            canSetCustomSpeed: player.video?.subscription != nil,
            tagLock: .forPlayer(player),
            trimSilence: .forPlayer(player, isOn: trimSilence),
            usePopover: usePopover,
            arrowEdge: arrowEdge,
            onPopoverChange: onPopoverChange,
            label: label
        )
    }
}

extension PlayerManager {
    /// Which lock holds the speed, for the compact controls; the channel's wins.
    @MainActor
    var speedLockSF: String {
        if video?.settingsSubscription?.customSpeedSetting != nil {
            Const.channelSpeedLockFillSF
        } else if let tag = video.flatMap(Tag.playbackSpeedTag(for:)) {
            tag.displaySymbol
        } else {
            Const.customPlaybackSpeedOffSF
        }
    }
}

/// Locks the speed to the tag that decides it. Grayed out while the channel's own speed is locked, which wins.
struct TagSpeedLockOption {
    let isOn: Binding<Bool>
    let isEnabled: Bool
    let tagName: String
    var title: String {
        "\(String(localized: "Tag")): \(tagName)"
    }
    let onSymbol: String
    let offSymbol: String

    var symbol: String {
        isOn.wrappedValue ? onSymbol : offSymbol
    }

    @MainActor
    static func forPlayer(_ player: PlayerManager, onToggle: (() -> Void)? = nil) -> TagSpeedLockOption? {
        guard let video = player.video, let tag = Tag.speedLockTag(for: video) else {
            return nil
        }
        return TagSpeedLockOption(
            isOn: Binding(
                get: { tag.playbackSpeed != nil },
                set: { value in
                    player.setTagSpeedEnabled(value)
                    onToggle?()
                }
            ),
            isEnabled: video.settingsSubscription?.customSpeedSetting == nil,
            tagName: tag.name,
            onSymbol: tag.displaySymbol,
            offSymbol: offSymbol(for: tag.displaySymbol)
        )
    }

    /// The tag's symbol without its fill, or the plain tag when it has no unfilled variant.
    private static func offSymbol(for symbol: String) -> String {
        let unfilled = symbol.replacingOccurrences(of: ".fill", with: "")
        guard unfilled != symbol, symbolExists(unfilled) else {
            return Const.tagSpeedLockSF
        }
        return unfilled
    }

    private static func symbolExists(_ name: String) -> Bool {
        #if os(macOS)
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        UIImage(systemName: name) != nil
        #endif
    }
}

extension View {
    public func speedSelectionBackground(isTransparent: Bool = true) -> some View {
        self.background {
            Capsule()
                .fill(Color.backgroundColor.opacity(isTransparent ? 0.5 : 1))
        }
    }
}

#Preview {
    @Previewable @State var isOn = false
    @Previewable @State var selectedSpeed: Double = 1

    CombinedPlaybackSpeedSetting(
        selectedSpeed: $selectedSpeed,
        isOn: $isOn,
        isLocked: $isOn,
        hapticToggle: .constant(
            true
        ),
        showTemporarySpeed: true
    )
    .modelContainer(DataProvider.previewContainer)
    .environment(PlayerManager.getDummy())
    .environment(NavigationManager())
    .frame(width: 350)
}

/// The speed actually playing, when the stream can't play as fast as the one set.
struct SpeedCapBadge: ViewModifier {
    @Environment(PlayerManager.self) var player
    var speed: Double

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if let note = player.speedCapNote(for: speed), let cap = player.speedCap {
                Text(verbatim: SpeedHelper.label(cap))
                    .font(.system(size: 11, weight: .bold))
                    .fontWidth(.condensed)
                    .foregroundStyle(Color.automaticWhite)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1.5)
                    .background(Color.automaticBlack, in: Capsule())
                    .offset(x: 5, y: -5)
                    .allowsHitTesting(false)
                    .accessibilityLabel(note)
            }
        }
    }
}
