//
//  WatchSpeedView.swift
//  UnwatchedWatch
//

import SwiftData
import SwiftUI
import UnwatchedShared

struct WatchSpeedView: View {
    @Environment(WatchAudioPlayer.self) private var player
    @Environment(WatchNavigator.self) private var navigator
    @Environment(\.modelContext) private var modelContext
    @State private var client = WatchQueueClient.shared
    @AppStorage(Const.continuousPlay) private var continuousPlay = false
    @State private var downloads = PodcastDownloadManager.shared
    @State private var tapped = false

    private var controlsPhone: Bool {
        navigator.controlsPhone
    }

    var body: some View {
        // Not a `List`: it has no row spacing on watchOS, so its rows' gaps couldn't be made even.
        ScrollView {
            VStack(spacing: Self.sectionSpacing) {
                card {
                    nextRow
                    removeRow("watchMarkWatched", Const.checkmarkSF, .watched)
                    removeRow("watchClear", Const.clearNoFillSF, .cleared)
                }

                card {
                    speedRow
                    channelRow
                    if let speedLockTagName {
                        tagRow(speedLockTagName)
                    }
                }

                VStack(spacing: Self.cardSpacing) {
                    if controlsPhone || CloudKeyValueStore.hasPremium {
                        card { trimSilenceRow }
                    }
                    card { continuousPlayRow }
                }
            }
        }
        .sensoryFeedback(.impact, trigger: tapped)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: Self.rowSpacing, content: content)
            .padding(Self.cardInset)
            .background(
                WatchTile.fill(isOn: false),
                in: .rect(cornerRadius: WatchTile.radius + Self.cardInset)
            )
    }

    // MARK: - Speed

    private var currentSpeed: Double {
        controlsPhone ? client.remoteSpeed : player.playbackSpeed
    }

    private var speeds: [Double] {
        SpeedHelper.selectable(including: currentSpeed)
    }

    /// A stepper rather than a picked-from list: 15 speeds are a long scroll on a watch.
    private var speedRow: some View {
        HStack(spacing: 0) {
            stepButton("minus", faster: false)
                .disabled(currentSpeed <= (speeds.first ?? 1))

            Text(SpeedHelper.label(currentSpeed))
                .fontWeight(.bold)
                .fontWidth(.compressed)
                .monospacedDigit()
                .frame(maxWidth: .infinity)

            stepButton("plus", faster: true)
                .disabled(currentSpeed >= (speeds.last ?? 1))
        }
        .font(.body)
        .padding(.horizontal, Self.tilePadding)
        .frame(height: WatchTile.height)
    }

    private func stepButton(_ symbol: String, faster: Bool) -> some View {
        Button {
            tapped.toggle()
            step(faster: faster)
        } label: {
            Image(systemName: symbol)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func step(faster: Bool) {
        let current = currentSpeed
        let next = faster
            ? speeds.first(where: { $0 > current })
            : speeds.last(where: { $0 < current })
        // A stored value can sit outside the stepped range; snap into it.
        setSpeed(next ?? (faster ? speeds.last : speeds.first) ?? 1)
    }

    private func setSpeed(_ value: Double) {
        if controlsPhone {
            client.setRemoteSpeed(value)
        } else {
            player.setPlaybackSpeed(value)
        }
    }

    // MARK: - Channel override

    private var hasCustomSpeed: Bool {
        controlsPhone
            ? client.remote?.hasCustomSpeed == true
            : player.video?.settingsSubscription?.customSpeedSetting != nil
    }

    private var canSetCustomSpeed: Bool {
        controlsPhone
            ? client.remote?.canSetCustomSpeed == true
            : player.video?.subscription != nil
    }

    private var channelRow: some View {
        let isOn = hasCustomSpeed
        return row(
            isOn ? Const.channelSpeedLockFillSF : Const.channelSpeedLockSF,
            title: Text("watchCustomSpeed"),
            isOn: isOn
        ) {
            setCustomSpeed(!isOn)
        }
        .disabled(!canSetCustomSpeed)
    }

    // MARK: - Tag override

    private var speedLockTagName: String? {
        controlsPhone
            ? client.remote?.speedLockTagName
            : player.video.flatMap(Tag.speedLockTag(for:))?.name
    }

    private var hasTagSpeed: Bool {
        controlsPhone
            ? client.remote?.hasTagSpeed == true
            : player.video.flatMap(Tag.playbackSpeedTag(for:)) != nil
    }

    private func tagRow(_ tagName: String) -> some View {
        let isOn = hasTagSpeed
        return row(
            isOn ? Const.tagSpeedLockFillSF : Const.tagSpeedLockSF,
            title: Text(verbatim: "\(String(localized: "watchTagSpeed")): \(tagName)"),
            isOn: isOn
        ) {
            setTagSpeed(!isOn)
        }
        .disabled(hasCustomSpeed)
    }

    private func setTagSpeed(_ enabled: Bool) {
        if controlsPhone {
            Task { await client.send(.setTagSpeed(enabled)) }
        } else {
            player.setTagSpeedEnabled(enabled)
        }
    }

    private func setCustomSpeed(_ enabled: Bool) {
        if controlsPhone {
            Task { await client.send(.setCustomSpeed(enabled)) }
        } else {
            player.setCustomSpeedEnabled(enabled)
        }
    }

    // MARK: - Playback

    private var nextRow: some View {
        row(Const.nextVideoSF, title: Text("watchNext"), action: editor.playNext)
    }

    private var editor: WatchQueueEditor {
        WatchQueueEditor(player: player, navigator: navigator, modelContext: modelContext)
    }

    private func removeRow(
        _ title: LocalizedStringKey,
        _ symbol: String,
        _ removal: WatchQueueEditor.Removal
    ) -> some View {
        let current = editor.nowPlayingYoutubeId
        return row(symbol, title: Text(title)) {
            guard let current else { return }
            editor.remove(current, removal)
        }
        .disabled(current == nil)
    }

    private var trimSilenceRow: some View {
        let isOn = controlsPhone ? client.remote?.trimSilence == true : player.trimSilence
        return row(Const.podcastSF, title: Text("watchTrimSilence"), isOn: isOn) {
            if controlsPhone {
                Task { await client.send(.setTrimSilence(!isOn)) }
            } else {
                player.setTrimSilence(!isOn)
            }
        }
        .disabled(!canTrimSilence)
    }

    /// Only a downloaded file can be trimmed.
    private var canTrimSilence: Bool {
        controlsPhone
            ? client.remote?.canTrimSilence == true
            : player.video.map { downloads.downloadedIds.contains($0.youtubeId) } ?? false
    }

    private var continuousPlayRow: some View {
        row(Const.continuousPlaySF, title: Text("watchContinuousPlay"), isOn: isContinuousPlayOn) {
            setContinuousPlay(!isContinuousPlayOn)
        }
    }

    private func row(
        _ symbol: String,
        title: Text,
        isOn: Bool? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            tapped.toggle()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .frame(width: Self.symbolWidth)
                    .accessibilityHidden(true)
                title
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.tilePadding)
            .watchTile(isOn: isOn == true)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn == nil ? [] : .isToggle)
        .accessibilityAddTraits(isOn == true ? .isSelected : [])
    }

    private var isContinuousPlayOn: Bool {
        controlsPhone ? client.remote?.continuousPlay == true : continuousPlay
    }

    private func setContinuousPlay(_ enabled: Bool) {
        if controlsPhone {
            Task { await client.send(.setContinuousPlay(enabled)) }
        } else {
            continuousPlay = enabled
        }
    }

    private static let tilePadding: CGFloat = 10
    private static let cardInset: CGFloat = 4
    private static let symbolWidth: CGFloat = 24
    private static let sectionSpacing: CGFloat = 12
    private static let cardSpacing: CGFloat = 2
    private static let rowSpacing: CGFloat = 4
}
