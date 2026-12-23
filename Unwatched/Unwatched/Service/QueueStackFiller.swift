//
//  QueueStackFiller.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

/// Tops auto-filling stacks back up from their show's channel pages or podcast feed.
@MainActor final class QueueStackFiller {
    static let shared = QueueStackFiller()

    /// A later fill carries on; the subscription cache keeps what was paged.
    private static let maxLoadsPerFill = 40
    /// For ones queued or watched already.
    private static let spareCandidates = 5

    private var isRunning = false
    private var runAgain = false
    private var scheduled: Task<Void, Never>?

    /// Debounced; cancelling only ever hits the wait, never a fill that's paging.
    func schedule(_ modelContext: ModelContext) {
        scheduled?.cancel()
        scheduled = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            Task { await self.fillAll(modelContext) }
        }
    }

    func fillAll(_ modelContext: ModelContext) async {
        guard !isRunning else {
            runAgain = true
            return
        }
        isRunning = true
        defer { isRunning = false }
        repeat {
            runAgain = false
            let fetch = FetchDescriptor<QueueStack>(predicate: #Predicate { $0.keepReady != nil })
            let stacks = ((try? modelContext.fetch(fetch)) ?? []).filter { stack in
                QueueStackFill.needed(stack) > 0 && !(stack.fillsNewestFirst && stack.remainingCount == 0)
            }
            for stack in stacks where !stack.isGone {
                await fill(stack, modelContext: modelContext)
            }
        } while runAgain
    }

    /// - Returns: how many videos went in, `nil` when the show couldn't be loaded.
    @discardableResult
    func fill(_ stack: QueueStack, modelContext: ModelContext) async -> Int? {
        guard let subscription = stack.subscription, QueueStackFill.needed(stack) > 0 else { return 0 }
        guard let (catalogue, complete) = await catalogue(of: subscription, for: stack) else {
            return nil
        }
        guard !stack.isGone, QueueStackFill.needed(stack) > 0 else { return 0 }
        let plan = QueueStackFill.plan(
            catalogue.map(\.candidate),
            for: stack,
            excluding: excludedIds(for: stack, in: catalogue.map(\.candidate.youtubeId), modelContext: modelContext)
        )
        let byId = Dictionary(catalogue.map { ($0.candidate.youtubeId, $0.video) }, uniquingKeysWith: { first, _ in first })
        let videos = plan.picked.compactMap { candidate in
            byId[candidate.youtubeId].flatMap { VideoService.getVideoModel(from: $0, modelContext: modelContext) }
        }
        withAnimation {
            QueueStackFill.apply(
                videos,
                remaining: plan.remaining,
                complete: complete,
                to: stack,
                modelContext: modelContext
            )
            try? modelContext.save()
        }
        Log.info("QueueStackFiller: \(videos.count) into \(stack.displayName), \(plan.remaining) left")
        return videos.count
    }

    func excludedIds(
        for stack: QueueStack,
        in ids: [String],
        modelContext: ModelContext
    ) -> Set<String> {
        let queued = ((try? modelContext.fetch(FetchDescriptor<QueueEntry>())) ?? []).compactMap(\.video?.youtubeId)
        var excluded = Set(queued)
        let fetch = FetchDescriptor<Video>(predicate: #Predicate {
            $0.watchedDate != nil && ids.contains($0.youtubeId)
        })
        let watched = (try? modelContext.fetch(fetch)) ?? []
        let watchedSince = stack.skipWatched ? .distantPast : stack.createdDate ?? .distantFuture
        excluded.formUnion(watched.filter { ($0.watchedDate ?? .distantPast) >= watchedSince }.map(\.youtubeId))
        return excluded
    }

    // MARK: - Catalogue

    struct CatalogueVideo {
        let candidate: QueueStackFillCandidate
        let video: any VideoData
    }

    /// Oldest first; `nil` when the walk can't tell where it goes next.
    private func catalogue(
        of subscription: Subscription,
        for stack: QueueStack
    ) async -> (videos: [CatalogueVideo], complete: Bool)? {
        let stored = (subscription.videos ?? []).filter { $0.publishedDate != nil }
        let videos: [any VideoData]
        var complete = true
        if subscription.isPodcast {
            guard let episodes = await podcastEpisodes(of: subscription) else { return nil }
            let storedIds = Set(stored.map(\.youtubeId))
            let fetched: [any VideoData] = episodes.filter { !storedIds.contains($0.youtubeId) }
            videos = ((stored as [any VideoData]) + fetched)
                .sorted { ($0.publishedDate ?? .distantPast) < ($1.publishedDate ?? .distantPast) }
        } else if let source = SubscriptionVideoListVM.Source(subscription), !source.keepsListOrder {
            guard let listed = await channelVideos(source, title: subscription.title, for: stack) else {
                return nil
            }
            videos = Array(listed.videos.reversed())
            complete = listed.complete
        } else {
            videos = stored.sorted { ($0.publishedDate ?? .distantPast) < ($1.publishedDate ?? .distantPast) }
        }
        guard !videos.isEmpty else { return nil }
        return (videos.map { CatalogueVideo(candidate: QueueStackFillCandidate($0), video: $0) }, complete)
    }

    private func podcastEpisodes(of subscription: Subscription) async -> [SendableVideo]? {
        guard let feedUrl = subscription.link else { return nil }
        let show = subscription.toExport
        do {
            _ = try await VideoCrawler.backfillPodcastEpisodes(feedUrl: feedUrl)
        } catch {
            Log.podcasts.error("QueueStackFiller backfill: \(error)")
            return nil
        }
        return await Task.detached {
            PodcastEpisodeCache.episodes(feedUrl: feedUrl, show: show)
        }.value
    }

    /// Newest first, paged back to where the walk carries on; `nil` if that's beyond one fill.
    private func channelVideos(
        _ source: SubscriptionVideoListVM.Source,
        title: String,
        for stack: QueueStack
    ) async -> (videos: [SendableVideo], complete: Bool)? {
        let loader = SubscriptionVideoListVM(source: source, title: title)
        let backwards = stack.fillsNewestFirst
        let markers = QueueStackFill.markers(of: stack)
        let needed = QueueStackFill.needed(stack)
        let startDate = stack.fillCursorDate

        var isChannel: Bool { if case .channel = source { true } else { false } }

        func reachesStart() -> Bool {
            let videos = loader.remoteVideos
            if let cursorId = stack.fillCursorId {
                return videos.contains { $0.youtubeId == cursorId }
                    || isChannel && QueueStackFill.isPastCursor(videos.compactMap(\.publishedDate).min(), of: stack)
            }
            if backwards || videos.contains(where: { markers.contains($0.youtubeId) }) { return true }
            guard let start = startDate, let oldest = videos.compactMap(\.publishedDate).min() else {
                return false
            }
            return oldest < start
        }

        func hasEnough() -> Bool {
            guard reachesStart() else { return false }
            if !backwards { return true }
            let candidates = loader.remoteVideos.reversed().map(QueueStackFillCandidate.init)
            return QueueStackFill.ahead(in: Array(candidates), of: stack).count > needed + Self.spareCandidates
        }

        var loads = 0
        while !stack.isGone, !hasEnough(), loader.canLoadMore, loads < Self.maxLoadsPerFill {
            await loader.loadMore(excluding: [])
            loads += 1
            if loader.loadFailed { return nil }
        }
        let complete = !loader.canLoadMore
        if stack.isGone || (!complete && !reachesStart()) {
            Log.info("QueueStackFiller: \(title) not paged back to the start yet")
            return nil
        }
        return (loader.remoteVideos, complete)
    }
}
