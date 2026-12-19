//
//  WatchPlayerView.swift
//  UnwatchedWatch
//

import SwiftData
import SwiftUI
import UnwatchedShared

/// What is playing, on whichever player the wearer pointed the pages at.
struct WatchPlayerView: View {
    @Environment(WatchAudioPlayer.self) private var player
    @Environment(WatchNavigator.self) private var navigator
    @Query(sort: \Tag.order) private var tags: [Tag]
    @AppStorage(Const.watchSelectedTagName) private var selectedTagName = ""
    @State private var volume = WatchVolume()
    /// What playing would start: the queue's first entry, while nothing is playing yet.
    @State private var upNext: Video?
    @State private var client = WatchQueueClient.shared
    @State private var showChapters = false
    @State private var isExpanded = false
    @Namespace private var namespace

    private var controlsPhone: Bool {
        navigator.controlsPhone
    }

    private var display: WatchPlayerDisplay {
        controlsPhone
            ? WatchPlayerDisplay(phone: client.remote)
            : WatchPlayerDisplay(local: player, upNext: upNext)
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
            content(display)
        }
        .tint(nil)
        // The crown belongs to the volume control, so nothing here ever sees it turn; the bar
        // comes and goes with the volume itself instead.
        .digitalCrownAccessory {
            VolumeAccessory(
                volume: volume.volume,
                isVisible: volume.isAdjusting,
                crownOrientation: volume.crownOrientation
            )
        }
        // Always mounted, parked off the edge when idle: mounted along with the change it would
        // arrive at its resting position with no state left to move from.
        .digitalCrownAccessory(.visible)
        .onChange(of: controlsPhone, initial: true) {
            if controlsPhone {
                volume.stopLocal()
            } else {
                volume.startLocal()
            }
        }
        .onChange(of: client.remoteVolume) { _, reading in
            guard controlsPhone, let reading else { return }
            volume.update(reading.value)
        }
        .background {
            UpNextResolver(
                filter: QueueFilter(tag: tags.first { $0.name == selectedTagName }, in: tags),
                video: $upNext
            )
        }
    }

    private func content(_ display: WatchPlayerDisplay) -> some View {
        VStack(spacing: 0) {
            if isExpanded && display.title != nil {
                expandedArtwork(display)
            } else {
                header(display)
                    .layoutPriority(1)
                gap
                WatchChapterRow(display: display, perform: perform) {
                    showChapters = true
                }
                gap
                WatchProgressBar(timeline: display.timeline, chapters: display.chapters)
            }
            gap
            bottom(display)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Into the bottom inset: the band is the paged `TabView`'s own inset for its page dots,
        // which a child cannot `ignoresSafeArea`. Short of the full inset to keep the dots clear.
        .padding(.bottom, -10)
        .sheet(isPresented: $showChapters) {
            WatchChapterList()
        }
        .overlay(alignment: .bottom) {
            VolumeControl(
                isActive: navigator.tab == .player,
                origin: controlsPhone ? .companion : .local
            )
        }
    }

    private var gap: some View {
        Spacer(minLength: 3)
    }

    private func header(_ display: WatchPlayerDisplay) -> some View {
        HStack(spacing: 7) {
            artworkButton(display, cornerRadius: 6)
                .frame(minHeight: 28, maxHeight: 36)

            VStack(alignment: .leading, spacing: 0) {
                if display.chapterTitle != nil {
                    Text(display.title ?? "")
                        .font(.system(size: 13, weight: .medium))
                        .tracking(-0.3)
                }
                Text(display.channelTitle ?? "")
                    .font(.system(size: display.chapterTitle != nil ? 11 : 13))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func expandedArtwork(_ display: WatchPlayerDisplay) -> some View {
        artworkButton(display, cornerRadius: 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func artworkButton(_ display: WatchPlayerDisplay, cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        return Button {
            withAnimation(.snappy) { isExpanded.toggle() }
        } label: {
            ArtworkFill(urls: display.artworkUrls, isSquare: display.isSquare)
                .aspectRatio(display.isSquare ? 1 : Const.defaultVideoAspectRatio, contentMode: .fit)
                .clipShape(shape)
                .artworkBorder(shape)
                .contentShape(shape)
                .matchedGeometryEffect(id: "artwork", in: namespace)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(display.title != nil)
        .accessibilityLabel(Text(isExpanded ? "watchCollapseArtwork" : "watchExpandArtwork"))
    }

    @ViewBuilder
    private func bottom(_ display: WatchPlayerDisplay) -> some View {
        if let error = display.errorMessage {
            Text(error)
                .font(.caption2)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
        } else {
            WatchPlayerControls(display: display, perform: perform)
        }
    }

    private func perform(_ action: WatchPlayerAction) {
        guard !controlsPhone else {
            Task { await client.send(action.remoteCommand) }
            return
        }
        switch action {
        case .togglePlay:
            if let upNext, player.video == nil {
                player.play(upNext)
            } else {
                player.togglePlay()
            }
        case .seek(let seconds):
            player.seek(by: seconds)
        case .previousChapter:
            player.goToPreviousChapter()
        case .nextChapter:
            player.goToNextChapter()
        }
    }
}

/// Reads the queue's first entry for the player to offer before anything is playing. A view of its
/// own because `@Query` takes its descriptor at init, and the tag filter is only known here.
private struct UpNextResolver: View {
    @Query private var entries: [QueueEntry]
    @Binding var video: Video?

    init(filter: QueueFilter, video: Binding<Video?>) {
        _entries = Query(filter.descriptor(limit: 1))
        _video = video
    }

    var body: some View {
        Color.clear
            .onChange(of: entries.first?.video?.persistentModelID, initial: true) {
                video = entries.first?.video
            }
    }
}
