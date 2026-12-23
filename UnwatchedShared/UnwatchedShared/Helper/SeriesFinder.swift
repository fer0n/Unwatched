//
//  SeriesFinder.swift
//  UnwatchedShared
//

import Foundation

/// Keeps what it parsed, so a list can ask again as it grows.
public final class SeriesFinder {
    public struct Release: Equatable {
        let id: String
        let title: String
        let date: Date?

        public init(id: String, title: String, date: Date?) {
            self.id = id
            self.title = title
            self.date = date
        }
    }

    public struct Series: Equatable, Sendable {
        public let name: String?
        public let ids: [String]
    }

    private struct Match {
        let index: Int
        let run: Range<Int>
        let distance: TimeInterval
    }

    private static let day: TimeInterval = 24 * 60 * 60
    static let maxGap = 60 * day
    private static let maxGapByNumber = 15 * day
    private static let maxSharing = 40

    private var parsed = [String: SeriesTitle]()
    private var last: (releases: [Release], series: [Series]) = ([], [])

    private var releases = [Release]()
    private var titles = [SeriesTitle]()
    private var byPart = [Int: [Int]]()
    private var bySegment = [String: Set<Int>]()
    private var isTaken = [Bool]()
    private var labels = [String: Bool]()

    public init() {}

    public func series(in releases: [Release]) -> [Series] {
        guard releases != last.releases else { return last.series }
        load(releases)

        let starts = titles.indices
            .map { index in
                let part = titles[index].part
                return (index: index, part: part ?? 1, lacksNumber: part == nil ? 1 : 0, date: date(index))
            }
            .sorted { ($0.part, $0.lacksNumber, $0.date) < ($1.part, $1.lacksNumber, $1.date) }
            .map(\.index)
        var result = [Series]()
        for find in [namedSeries, numberedSeries] {
            for start in starts where !isTaken[start] {
                guard let (name, parts) = find(start) else { continue }
                for part in parts { isTaken[part] = true }
                result.append(Series(name: name, ids: parts.map { releases[$0].id }))
            }
        }
        last = (releases, result)
        return result
    }

    private func load(_ releases: [Release]) {
        self.releases = releases
        titles = releases.map { release in
            if let title = parsed[release.title] { return title }
            let title = SeriesTitle(release.title)
            parsed[release.title] = title
            return title
        }
        isTaken = Array(repeating: false, count: releases.count)
        byPart = [:]
        bySegment = [:]
        labels = [:]
        for (index, title) in titles.enumerated() {
            if let part = title.part {
                byPart[part, default: []].append(index)
            }
            for segment in title.segments {
                bySegment[segment, default: []].insert(index)
            }
        }
    }

    private func date(_ index: Int) -> Date {
        releases[index].date ?? .distantPast
    }

    // MARK: - By name

    private func namedSeries(from start: Int) -> (String?, [Int])? {
        let title = titles[start]
        var number = (title.part ?? 1) + 1
        guard let second = nextPart(number, after: [start]),
              !isLabel(second.run, of: title) else { return nil }
        var parts = [start, second.index]
        number += 1
        while let next = nextPart(number, after: parts, sharing: second.run) {
            parts.append(next.index)
            number += 1
        }
        return (title.name(second.run), parts)
    }

    private func nextPart(_ number: Int, after parts: [Int], sharing run: Range<Int>? = nil) -> Match? {
        let start = titles[parts[0]]
        guard let previousDate = releases[parts[parts.count - 1]].date else { return nil }
        var best: Match?
        for index in byPart[number] ?? [] where !isTaken[index] {
            guard let date = releases[index].date else { continue }
            let distance = abs(date.timeIntervalSince(previousDate))
            guard distance < Self.maxGap,
                  let shared = run ?? start.sharedRun(with: [titles[index]]),
                  titles[index].contains(start.words[shared]),
                  // a first part that doesn't say so has nothing but the series' name
                  start.part != nil || shared.count == start.words.count else { continue }
            if let best, (best.run.count, -best.distance) >= (shared.count, -distance) { continue }
            best = Match(index: index, run: shared, distance: distance)
        }
        return best
    }

    /// "Encore" or "Weekly" is on far more titles than a series has parts, or on most of them.
    private func isLabel(_ run: Range<Int>, of title: SeriesTitle) -> Bool {
        let words = title.words[run]
        let key = words.map(\.key).joined(separator: " ")
        if let known = labels[key] { return known }
        let related = title.segments.reduce(into: Set<Int>()) { $0.formUnion(bySegment[$1] ?? []) }
        let sharing = related.filter { titles[$0].contains(words) }
        let lastPart = sharing.compactMap { titles[$0].part }.max() ?? 0
        let isLabel = sharing.count > min(Self.maxSharing, 3 * lastPart + 3)
            || (titles.count >= 10 && sharing.count * 2 > titles.count)
        labels[key] = isLabel
        return isLabel
    }

    // MARK: - By number

    /// "Murder in Belfast (Part 1)" and "The Hunger Strikes (Part 2)": stops where it's ambiguous.
    private func numberedSeries(from start: Int) -> (String?, [Int])? {
        guard titles[start].explicitPartStyle != nil, var number = titles[start].part,
              !isNamed(start) else { return nil }
        var parts = [start]
        while let next = nextPartByNumber(number + 1, after: parts[parts.count - 1]) {
            parts.append(next)
            number += 1
        }
        return parts.count > 1 ? (nil, parts) : nil
    }

    private func nextPartByNumber(_ number: Int, after previous: Int) -> Int? {
        guard let date = releases[previous].date else { return nil }
        let title = titles[previous]
        func near(_ part: Int) -> [(index: Int, date: Date)] {
            (byPart[part] ?? []).compactMap { index in
                guard titles[index].explicitPartStyle == title.explicitPartStyle, let other = releases[index].date,
                      abs(other.timeIntervalSince(date)) < Self.maxGapByNumber else { return nil }
                return (index, other)
            }
        }
        let earlier = near(number - 1).map(\.date)
        let matches = near(number)
            .filter { !isTaken[$0.index] && $0.date > date.addingTimeInterval(-Self.day) }
            .sorted { $0.date < $1.date }
        guard let match = matches.first,
              titles[match.index].partTotal == title.partTotal,
              !isNamed(match.index),
              // another "Part 1" in between is more likely what "Part 2" follows
              !earlier.contains(where: { $0 > date && $0 <= match.date }) else { return nil }
        // a second "Part 2" needs a "Part 1" of its own, or either could be the next one
        if matches.count > 1, !earlier.contains(where: { $0 > match.date && $0 <= matches[1].date }) {
            return nil
        }
        return match.index
    }

    private func isNamed(_ index: Int) -> Bool {
        let title = titles[index]
        return title.segments.contains { segment in
            (bySegment[segment] ?? []).contains {
                titles[$0].part != title.part && title.sharedRun(with: [titles[$0]]) != nil
            }
        }
    }
}

extension SeriesFinder.Release {
    public init(_ video: some VideoData) {
        self.init(id: video.youtubeId, title: video.title, date: video.publishedDate)
    }
}
