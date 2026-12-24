//
//  NowPlayingWidget.swift
//  UnwatchedWidget
//

#if os(iOS)
import SwiftUI
import UIKit
import UnwatchedShared
import WidgetKit

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: NowPlayingWidgetStore.kind,
            intent: NowPlayingWidgetConfiguration.self,
            provider: NowPlayingProvider()
        ) { entry in
            NowPlayingWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    NowPlayingWidgetBackground(entry: entry)
                }
                .widgetURL(entry.content == .locked ? NowPlayingWidgetStore.premiumUrl : nil)
        }
        .configurationDisplayName("nowPlaying")
        .description("nowPlayingWidgetDescription")
        .supportedFamilies([.systemSmall])
        .contentMarginsDisabled()
    }
}

struct NowPlayingEntry: TimelineEntry {
    enum Content {
        case player, locked, skeleton
    }

    let date: Date
    let state: NowPlayingWidgetState?
    var content: Content = .player
    var artwork: UIImage?
    var sideButtons: NowPlayingSideButtons = .chapters
    var color: NowPlayingWidgetColor = .system
    var colorCode: String?
    var colorStyle: NowPlayingWidgetColorStyle = .background

    func color(in colorScheme: ColorScheme) -> Color? {
        color.color(for: state, code: colorCode, in: colorScheme)
    }

    static var locked: NowPlayingEntry {
        NowPlayingEntry(date: .now, state: nil, content: .locked)
    }

    static var skeleton: NowPlayingEntry {
        NowPlayingEntry(date: .now, state: nil, content: .skeleton)
    }

    static var sample: NowPlayingEntry {
        NowPlayingEntry(
            date: .now,
            state: NowPlayingWidgetState(
                title: "Crossing the Alps on Foot",
                channelTitle: "Trail Diaries",
                isPlaying: true,
                position: 760,
                duration: 1680,
                chapters: [
                    .init(title: "Setting Off", startTime: 0, isActive: true),
                    .init(title: "The First Pass", startTime: 240, isActive: true),
                    .init(title: "The Storm on Day Four", startTime: 600, isActive: true),
                    .init(title: "Shelter", startTime: 1080, isActive: true),
                    .init(title: "The Descent", startTime: 1320, isActive: true)
                ]
            )
        )
    }
}

struct NowPlayingProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        .skeleton
    }

    func snapshot(for configuration: NowPlayingWidgetConfiguration, in context: Context) async -> NowPlayingEntry {
        let state = NowPlayingWidgetStore.load()
        if context.isPreview, state == nil {
            return .sample
        }
        guard CloudKeyValueStore.hasMirroredPremium else { return .locked }
        return entry(at: .now, state: state, artwork: artwork(for: state), configuration: configuration)
    }

    func timeline(
        for configuration: NowPlayingWidgetConfiguration,
        in context: Context
    ) async -> Timeline<NowPlayingEntry> {
        guard CloudKeyValueStore.hasMirroredPremium else {
            return Timeline(entries: [.locked], policy: .never)
        }
        let now = Date.now
        let state = NowPlayingWidgetStore.load()
        Log.player.info("now playing widget: timeline, isPlaying: \(state?.isPlaying ?? false)")
        let artwork = artwork(for: state)
        let entries = (state?.refreshDates(from: now) ?? [now]).map {
            entry(at: $0, state: state, artwork: artwork, configuration: configuration)
        }
        let playsOn = entries.last.map { state?.isPlaying(at: $0.date) ?? false } ?? false
        return Timeline(entries: entries, policy: playsOn && entries.count > 1 ? .atEnd : .never)
    }

    private func entry(
        at date: Date,
        state: NowPlayingWidgetState?,
        artwork: UIImage?,
        configuration: NowPlayingWidgetConfiguration
    ) -> NowPlayingEntry {
        NowPlayingEntry(
            date: date,
            state: state,
            artwork: artwork,
            sideButtons: configuration.sideButtons,
            color: configuration.color,
            colorCode: configuration.colorCode,
            colorStyle: configuration.colorStyle
        )
    }

    private func artwork(for state: NowPlayingWidgetState?) -> UIImage? {
        NowPlayingWidgetStore.artwork(for: state?.artworkUrl).flatMap(UIImage.init(data:))
    }
}
#endif
