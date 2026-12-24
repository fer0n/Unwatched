//
//  PremiumFeature.swift
//  Unwatched
//

import UnwatchedShared

enum PremiumFeatureLarge: String, CaseIterable {
    case supportDevelopment,
         unlockEverything

    var description: String {
        switch self {
        case .unlockEverything:
            return String(localized: "unlockEverythingDesc")
        case .supportDevelopment:
            return String(localized: "supportDevelopmentDesc")
        }
    }

    var title: String {
        switch self {
        case .unlockEverything:
            return String(localized: "unlockEverythingTitle")
        case .supportDevelopment:
            return String(localized: "supportDevelopmentTitle")
        }
    }

    var icon: String {
        switch self {
        case .unlockEverything:
            return "lock.open"
        case .supportDevelopment:
            return "heart"
        }
    }
}

enum PremiumFeature: String, CaseIterable {
    case customTheme,
         statistics,
         tags,
         stacks,
         generateChaptersFromTranscript,
         trimSilence,
         customTemporaryPlaybackSpeed,
         videoTitleFilter,
         liveStreamFilter,
         seeVideoDuration,
         generateTranscript,
         chapterFilter,
         skipIntroOutro,
         nowPlayingWidget

    @MainActor
    static var available: [PremiumFeature] {
        allCases.filter { $0 != .nowPlayingWidget || Device.isIphone }
    }

    var title: String {
        switch self {
        case .customTemporaryPlaybackSpeed:
            return String(localized: "customTemporaryPlaybackSpeedTitle")
        case .trimSilence:
            return String(localized: "trimSilence")
        case .tags:
            return String(localized: "tags")
        case .stacks:
            return String(localized: "stacksPremiumTitle")
        case .videoTitleFilter:
            return String(localized: "videoTitleFilter")
        case .liveStreamFilter:
            return String(localized: "liveStreamFilterTitle")
        case .chapterFilter:
            return String(localized: "chapterFilterTitle")
        case .skipIntroOutro:
            return String(localized: "skipIntroOutroTitle")
        case .seeVideoDuration:
            return String(localized: "seeVideoDurationTitle")
        case .generateChaptersFromTranscript:
            return String(localized: "generateChaptersFromTranscript")
        case .generateTranscript:
            return String(localized: "generateTranscriptTitle")
        case .customTheme:
            return String(localized: "customTheme")
        case .statistics:
            return String(localized: "statisticsTitle")
        case .nowPlayingWidget:
            return String(localized: "nowPlayingWidgetTitle")
        }
    }

    var icon: String {
        switch self {
        case .customTemporaryPlaybackSpeed:
            return "gauge.with.needle"
        case .trimSilence:
            return "waveform"
        case .tags:
            return Const.tagSF
        case .stacks:
            return Const.queueStackSF
        case .videoTitleFilter:
            return Const.filterSF
        case .liveStreamFilter:
            return "dot.radiowaves.left.and.right"
        case .chapterFilter:
            return "chevron.forward.circle.fill"
        case .skipIntroOutro:
            return "forward.end.circle.fill"
        case .seeVideoDuration:
            return "clock.fill"
        case .generateChaptersFromTranscript:
            return "sparkles.2"
        case .generateTranscript:
            return "text.quote"
        case .customTheme:
            return "paintbrush.fill"
        case .statistics:
            return "chart.pie.fill"
        case .nowPlayingWidget:
            return "widget.small"
        }
    }
}
