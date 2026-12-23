//
//  ChannelStacks.swift
//  UnwatchedShared
//

import Foundation
import SwiftData

/// An auto-stacked channel's stacks: one for each series that's queued, and one for its other videos.
struct ChannelStacks {
    private let subscription: Subscription
    private let modelContext: ModelContext
    private var names = [String]()
    private var seriesByVideo = [String: Int]()

    /// Links stacks of a series that were made by hand. An auto-filling stack already walks through the
    /// channel's videos, so there are no series then.
    init(of subscription: Subscription, in queue: [QueueEntry], modelContext: ModelContext) {
        self.subscription = subscription
        self.modelContext = modelContext
        guard !linked.contains(where: \.isAutoFilling) else { return }

        let queued = queue.filter { $0.video?.subscription === subscription }
        loadSeries(around: queued.compactMap(\.video))
        var seen = Set<ObjectIdentifier>()
        for stack in queued.compactMap(\.stack) where seen.insert(ObjectIdentifier(stack)).inserted {
            if let series = onlySeries(in: stack) {
                claim(stack, for: series)
            }
        }
    }

    private var linked: [QueueStack] {
        QueueStackService.channelStacks(of: subscription)
    }

    /// Also looks at videos that aren't queued: watched parts still tell that it's a series.
    private mutating func loadSeries(around queued: [Video]) {
        var seen = Set<String>()
        let videos = (queued + storedVideos(near: queued.compactMap(\.publishedDate)))
            .filter { seen.insert($0.youtubeId).inserted }
            .sorted { ($0.publishedDate ?? .distantPast) > ($1.publishedDate ?? .distantPast) }
        let titles = Dictionary(videos.map { ($0.youtubeId, $0.title) }) { first, _ in first }
        for series in SeriesFinder().series(in: videos.map { SeriesFinder.Release($0) }) {
            for id in series.ids { seriesByVideo[id] = names.count }
            names.append(series.name ?? titles[series.ids[0]] ?? "")
        }
    }

    private func storedVideos(near dates: [Date]) -> [Video] {
        let channelId = subscription.persistentModelID
        let distantPast = Date.distantPast
        var ranges = [ClosedRange<Date>]()
        for date in dates.sorted() {
            let start = date.addingTimeInterval(-SeriesFinder.maxGap)
            let end = date.addingTimeInterval(SeriesFinder.maxGap)
            if let last = ranges.last, last.upperBound >= start {
                ranges[ranges.count - 1] = last.lowerBound...end
            } else {
                ranges.append(start...end)
            }
        }
        return ranges.flatMap { range in
            let (start, end) = (range.lowerBound, range.upperBound)
            let fetch = FetchDescriptor<Video>(predicate: #Predicate { video in
                video.subscription?.persistentModelID == channelId
                    && (video.publishedDate ?? distantPast) >= start
                    && (video.publishedDate ?? distantPast) <= end
            })
            return (try? modelContext.fetch(fetch)) ?? []
        }
    }

    // MARK: - Finding

    func series(of entry: QueueEntry) -> Int? {
        entry.video.flatMap { seriesByVideo[$0.youtubeId] }
    }

    private func onlySeries(in stack: QueueStack) -> Int? {
        let members = QueueStackService.members(of: stack)
        guard let series = members.first.flatMap(series(of:)),
              members.allSatisfy({ self.series(of: $0) == series }) else { return nil }
        return series
    }

    /// Other videos may have been dropped into it, so it also goes by name, or by most of its videos
    /// when it has another name.
    private func isStack(_ stack: QueueStack, of series: Int) -> Bool {
        let members = QueueStackService.members(of: stack)
        let parts = members.count { self.series(of: $0) == series }
        guard parts > 0 else { return false }
        return parts == members.count || stack.name == names[series]
            || (stack.name != nil && parts * 2 > members.count)
    }

    private func isSeriesStack(_ stack: QueueStack) -> Bool {
        seriesParts(in: stack).contains { isStack(stack, of: $0) }
    }

    private func seriesParts(in stack: QueueStack) -> Set<Int> {
        Set(QueueStackService.members(of: stack).compactMap(series(of:)))
    }

    /// - Parameter series: `nil` for the channel's other videos.
    func stack(for series: Int?) -> QueueStack? {
        if let series {
            return QueueStackService.topmost(linked.filter { isStack($0, of: series) })
        }
        let others = linked.filter { !isSeriesStack($0) }
        return QueueStackService.topmost(others.filter { $0.name == nil })
            ?? QueueStackService.topmost(others.filter(\.hasFixedName))
    }

    // MARK: - Making

    func newStack(for series: Int?) -> QueueStack {
        let stack = QueueStack(order: series == nil ? .manual : .oldestFirst)
        modelContext.insert(stack)
        claim(stack, for: series)
        return stack
    }

    func claim(_ stack: QueueStack, for series: Int?) {
        if stack.subscription !== subscription {
            stack.subscription = subscription
        }
        if let name = series.map({ names[$0] }), !stack.hasFixedName, stack.name != name {
            stack.name = name
        }
    }

    /// Moves parts of series without a stack out of the channel's one, next to it.
    func splitOffSeries(_ wanted: [Int]? = nil, in queue: [QueueEntry]) {
        guard let source = stack(for: nil) else { return }
        let found = seriesParts(in: source)
        for series in (wanted.map(found.intersection) ?? found).sorted() where stack(for: series) == nil {
            split(series, from: source, in: queue)
        }
        if let left = onlySeries(in: source) {
            claim(source, for: left)
        }
    }

    private func split(_ series: Int, from source: QueueStack, in queue: [QueueEntry]) {
        let queue = queue.sorted { $0.order < $1.order }
        let members = QueueStackService.members(of: source)
        let parts = members.filter { self.series(of: $0) == series }
        let rest = members.filter { self.series(of: $0) != series }
        guard !parts.isEmpty, let top = rest.first, let bottom = rest.last else { return }

        let playing = queue.first
        let holdsPlaying = parts.first === playing
        let position = top === playing
            ? QueueStackService.position(of: bottom, in: queue, excluding: parts) + 1
            : QueueStackService.position(of: top, in: queue, excluding: parts)
        QueueStackService.place(
            holdsPlaying ? parts : QueueStackService.sortedByDate(parts, .oldestFirst),
            at: position,
            in: queue,
            modelContext: modelContext
        )
        let stack = newStack(for: series)
        if holdsPlaying {
            stack.order = .manual
        }
        for part in parts { part.stack = stack }
    }
}
