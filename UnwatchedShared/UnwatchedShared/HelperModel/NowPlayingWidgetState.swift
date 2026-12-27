//
//  NowPlayingWidgetState.swift
//  UnwatchedShared
//

import SwiftUI

public struct NowPlayingWidgetState: Codable, Sendable, Equatable {
    public struct Chapter: Codable, Sendable, Equatable {
        public var title: String?
        public var startTime: Double
        public var isActive: Bool

        public init(title: String?, startTime: Double, isActive: Bool) {
            self.title = title
            self.startTime = startTime
            self.isActive = isActive
        }
    }

    public struct QueueItem: Codable, Sendable, Equatable, Identifiable {
        /// The `youtubeId`.
        public var id: String
        public var title: String
        public var channelTitle: String?
        public var remaining: Double?
        public var hasSquareArtwork: Bool
        public var playOpensApp: Bool
        public var artworkUrl: URL?

        public init(
            id: String,
            title: String,
            channelTitle: String? = nil,
            remaining: Double? = nil,
            hasSquareArtwork: Bool = false,
            playOpensApp: Bool = false,
            artworkUrl: URL? = nil
        ) {
            self.id = id
            self.title = title
            self.channelTitle = channelTitle
            self.remaining = remaining
            self.hasSquareArtwork = hasSquareArtwork
            self.playOpensApp = playOpensApp
            self.artworkUrl = artworkUrl
        }
    }

    public static let maxQueueItems = 4

    public var title: String
    public var channelTitle: String?
    public var isPlaying: Bool
    public var position: Double
    public var positionDate: Date
    public var speed: Double
    public var duration: Double?
    public var chapters: [Chapter]
    public var seekSeconds: Double
    public var seekButtonsShowNumber: Bool
    public var hasSquareArtwork: Bool
    /// Needs the web player, which can't start without a screen.
    public var playOpensApp: Bool
    public var artworkUrl: URL?
    public var theme: Int
    public var channelColor: ChannelColor?
    /// What plays next. Optional so an older state still decodes.
    public var queue: [QueueItem]?

    public init(
        title: String,
        channelTitle: String? = nil,
        isPlaying: Bool = false,
        position: Double = 0,
        positionDate: Date = .now,
        speed: Double = 1,
        duration: Double? = nil,
        chapters: [Chapter] = [],
        seekSeconds: Double = Const.seekSeconds,
        seekButtonsShowNumber: Bool = Const.seekButtonsShowNumberDefault,
        hasSquareArtwork: Bool = false,
        playOpensApp: Bool = false,
        artworkUrl: URL? = nil,
        theme: Int = ThemeColor.defaultTheme.rawValue,
        channelColor: ChannelColor? = nil,
        queue: [QueueItem]? = nil
    ) {
        self.title = title
        self.channelTitle = channelTitle
        self.isPlaying = isPlaying
        self.position = position
        self.positionDate = positionDate
        self.speed = speed
        self.duration = duration
        self.chapters = chapters
        self.seekSeconds = seekSeconds
        self.seekButtonsShowNumber = seekButtonsShowNumber
        self.hasSquareArtwork = hasSquareArtwork
        self.playOpensApp = playOpensApp
        self.artworkUrl = artworkUrl
        self.theme = theme
        self.channelColor = channelColor
        self.queue = queue
    }

    // MARK: - Colors

    public struct ChannelColor: Codable, Equatable, Sendable {
        /// Guards against showing another channel's color.
        public let source: String
        public let lightHex: String?
        public let darkHex: String?

        public init(source: String, light: Color?, dark: Color?) {
            self.source = source
            lightHex = light?.toHex()
            darkHex = dark?.toHex()
        }

        public func color(in colorScheme: ColorScheme) -> Color? {
            (colorScheme == .dark ? darkHex : lightHex).flatMap { Color(hex: $0) }
        }
    }

    public var themeColor: ThemeColor {
        ThemeColor(rawValue: theme) ?? .defaultTheme
    }

    // MARK: - Timeline

    /// Dates round, so an entry can land just before its boundary.
    private static let tolerance = 0.01

    public func position(at date: Date) -> Double {
        guard isPlaying else { return position }
        let carried = max(0, position + date.timeIntervalSince(positionDate) * speed)
        return min(duration ?? .infinity, carried)
    }

    public func isPlaying(at date: Date) -> Bool {
        guard isPlaying else { return false }
        guard let duration else { return true }
        return position(at: date) + Self.tolerance < duration
    }

    public func chapterIndex(at position: Double) -> Int? {
        chapters.lastIndex { $0.startTime <= position + Self.tolerance }
    }

    public func endTime(ofChapterAt index: Int) -> Double? {
        index + 1 < chapters.count ? chapters[index + 1].startTime : duration
    }

    public func remaining(at position: Double) -> Double? {
        let end = chapterIndex(at: position).flatMap(endTime(ofChapterAt:)) ?? duration
        return end.map { max(0, $0 - position) }
    }

    /// Every entry delays the update after a tap, hence the limit.
    public func refreshDates(from now: Date, limit: Int = 40) -> [Date] {
        guard isPlaying(at: now), speed > 0, let duration else { return [now] }
        let start = position(at: now)
        let step = min(60 * speed, max(15 * speed, (duration - start) / Double(limit)))
        let ticks = Array(stride(from: start + step, to: duration, by: step).prefix(limit))
        let horizon = ticks.last ?? duration
        let chapterStarts = chapters.map(\.startTime).filter { $0 > start && $0 <= horizon }
        let end = ticks.count < limit ? [duration] : []
        let positions = Set(ticks + chapterStarts + end).sorted()
        return [now] + positions.map { now.addingTimeInterval(($0 - start) / speed) }
    }

    // MARK: - Change detection

    public func isEquivalent(to other: NowPlayingWidgetState, at date: Date = .now) -> Bool {
        var aligned = other
        aligned.position = position
        aligned.positionDate = positionDate
        return aligned == self && abs(position(at: date) - other.position(at: date)) < 2
    }
}
