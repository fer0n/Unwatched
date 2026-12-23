import SwiftData
import SwiftUI
import OSLog
import UnwatchedShared

extension VideoService {
    /// Fetches the description, channel and date a video was added without — search results carry
    /// no description, a Short's row no channel, and Watch Later or recommendations often no date.
    static func fetchMissingInfoInBg(youtubeId: String) {
        fetchMissingInfoInBg(youtubeIds: [youtubeId])
    }

    static func fetchMissingInfoInBg(youtubeIds: [String]) {
        guard !youtubeIds.isEmpty else { return }
        Task.detached {
            let repo = VideoActor()
            for youtubeId in youtubeIds {
                guard let info = await repo.fetchMissingInfo(youtubeId: youtubeId) else { continue }
                await applyToMainContext(info, youtubeId: youtubeId)
            }
        }
    }

    @MainActor
    private static func applyToMainContext(_ info: InnerTubeAPI.VideoMetadata, youtubeId: String) {
        let context = DataProvider.mainContext
        guard let video = getVideo(for: youtubeId, modelContext: context) else { return }

        video.apply(info)
        if video.subscription == nil, let channelId = info.channelId {
            associateSubscription(
                video,
                channelId: channelId,
                feedTitle: info.channelTitle,
                modelContext: context
            )
        }
        try? context.save()

        if info.description != nil, PlayerManager.shared.video?.youtubeId == youtubeId {
            PlayerManager.shared.handleChapterRefresh(forceRefresh: true)
        }
    }

    static func loadNewVideosInBg(
        subscriptionIds: [PersistentIdentifier]? = nil,
        fetchDurations: Bool,
        ignoreCache: Bool = false,
        skipWatchLater: Bool = false
    ) -> Task<NewVideosNotificationInfo, Error> {
        return Task.detached {
            Log.info("loadNewVideosInBg")
            let repo = VideoActor()
            let hasPremium = CloudKeyValueStore.hasPremium
            do {
                return try await repo.loadVideos(
                    subscriptionIds,
                    fetchDurations: hasPremium && fetchDurations,
                    ignoreCache: ignoreCache,
                    skipWatchLater: skipWatchLater
                )
            } catch {
                Log.error("\(error)")
                throw error
            }
        }
    }

    static func clearEntriesAsync(from videoId: PersistentIdentifier,
                                  except model: (any PersistentModel.Type)? = nil) -> Task<Void, Error> {
        let task = Task.detached {
            let repo = VideoActor()
            return try await repo.clearEntries(from: videoId)
        }
        return task
    }

    static func getSendableVideos(
        _ filter: Predicate<Video>?,
        _ manualFilter: (@Sendable (Video) -> Bool)?,
        _ sort: [SortDescriptor<Video>],
        _ skip: Int = 0,
        _ limit: Int? = nil
    ) async -> [SendableVideo] {
        let task = Task.detached {
            let repo = VideoActor()
            return await repo.getSendableVideos(filter, manualFilter, sort, skip, limit)
        }
        return await task.value
    }

    static func moveQueueEntry(
        from source: IndexSet,
        to destination: Int,
        updateIsNew: Bool,
        filter: QueueFilter = .all,
        modelContext: ModelContext
    ) {
        try? VideoActor
            .moveQueueEntry(
                from: source,
                to: destination,
                updateIsNew: updateIsNew,
                filter: filter,
                modelContext: modelContext
            )
    }

    static func moveVideoToInboxAsync(_ videoId: PersistentIdentifier) -> Task<Void, Error> {
        let task = Task.detached {
            let repo = VideoActor()
            return try await repo.moveVideoToInbox(videoId)
        }
        return task
    }

    static func moveVideoToInbox(_ video: Video, modelContext: ModelContext) {
        clearEntries(
            from: video,
            modelContext: modelContext
        )
        let inboxEntry = InboxEntry(video)
        modelContext.insert(inboxEntry)
    }

    static func clearAllInboxEntries(_ modelContext: ModelContext) {
        let fetch = FetchDescriptor<InboxEntry>()
        if let entries = try? modelContext.fetch(fetch) {
            deleteInboxEntries(entries, modelContext: modelContext)
            try? modelContext.save()
        }
    }

    static func clearAllQueueEntries(_ modelContext: ModelContext, _ filter: QueueFilter = .all) {
        deleteQueueEntries(filter.entries(modelContext), modelContext: modelContext)
    }

    static func deleteQueueEntries(
        _ entries: [QueueEntry],
        modelContext: ModelContext
    ) {
        for entry in entries {
            deleteQueueEntry(entry, modelContext: modelContext)
        }
    }

    static func fetchVideoDurationsQueueInbox() {
        guard CloudKeyValueStore.hasPremium else {
            Log.info("fetchUpdateDurations: no premium user")
            return
        }
        let task: Task<[VideoDurationInfo], Error> = Task.detached {
            let repo = VideoActor()
            return try await repo.fetchVideoDurationsQueueInbox()
        }
        Task { @MainActor in
            do {
                let results = try await task.value
                await forceUpdateDurations(results)
            } catch {
                Log.error("fetchUpdateDurations error: \(error)")
            }
        }
    }

    @MainActor
    static func forceUpdateDurations(_ updateInfo: [VideoDurationInfo]) async {
        Log.debug("forceUpdateDurations, \(updateInfo)")
        let context = DataProvider.mainContext
        for info in updateInfo {
            if let persistentId = info.persistentId,
               let video: Video = context.existingModel(for: persistentId) {
                if video.duration != info.duration {
                    withAnimation {
                        video.duration = info.duration
                    }
                }
                if video.noDuration != info.noDuration {
                    withAnimation {
                        video.noDuration = info.noDuration
                    }
                }
                if video.scheduledStartDate != info.scheduledStartDate {
                    video.scheduledStartDate = info.scheduledStartDate
                }
            } else {
                Log.warning("forceUpdateDurations: video not found/no persistentId")
            }
        }
        try? context.save()
    }

    static func updateDuration(_ video: Video, duration: Double) {
        if let current = video.duration, abs(current - duration) < Const.durationChangeTolerance {
            return
        }
        withAnimation {
            video.duration = duration
        }

        let modelId = video.persistentModelID
        _ = forceUpdateVideo(modelId, duration: duration)
    }

    static func updateDurationAndChapters(_ video: Video, duration: Double) {
        updateDuration(video, duration: duration)
        ChapterService.updateDuration(video, duration: duration)
    }

    static func forceUpdateVideo(
        _ videoModelId: PersistentIdentifier,
        duration: Double? = nil,
        elapsedSeconds: Double? = nil,
        isNew: Bool? = nil,
        delay: Double = 200,
        maxDelay: Double? = nil,
        ) -> Task<Void, Error> {
        Log.info("forceUpdateVideo")
        return Task { @MainActor in
            let generation = PendingVideoUpdates.stage(
                videoModelId, duration: duration, elapsedSeconds: elapsedSeconds, isNew: isNew
            )
            if delay > 0 {
                do {
                    try await Task.sleep(for: .milliseconds(delay))
                } catch {
                    return
                }
            }
            PendingVideoUpdates.commit(videoModelId, generation: generation, maxDelay: maxDelay)
        }
    }

    @MainActor
    static func commitPendingVideoUpdates() {
        PendingVideoUpdates.commitAll()
    }

    /// Writes through without waiting out the debounce window, superseding anything pending for
    /// the same video. For moments where there may be no later chance to write — backgrounding
    /// can suspend the app before a delayed write ever runs.
    @MainActor
    static func forceUpdateVideoNow(
        _ videoModelId: PersistentIdentifier,
        duration: Double? = nil,
        elapsedSeconds: Double? = nil,
        isNew: Bool? = nil
    ) {
        _ = PendingVideoUpdates.stage(
            videoModelId, duration: duration, elapsedSeconds: elapsedSeconds, isNew: isNew
        )
        PendingVideoUpdates.commit(videoModelId, generation: nil)
    }

    static func setVideoWatchedAsync(
        _ videoId: PersistentIdentifier,
        watched: Bool = true
    ) -> Task<Void, Error> {
        let task = Task.detached {
            let repo = VideoActor()
            try await repo.setVideoWatched(videoId, watched: watched)
        }
        return task
    }

    static func clearFromEverywhereAsync(_ youtubeId: String) -> Task<Void, Error> {
        return Task.detached {
            let videoId = getModelId(for: youtubeId)
            if let videoId = videoId {
                let repo = VideoActor()
                try await repo.clearEntries(from: videoId)
            } else {
                Log.info("Video not found")
            }
        }
    }

    static func getVideo(for youtubeId: String, modelContext: ModelContext? = nil) -> Video? {
        let context = modelContext ?? DataProvider.newContext()
        let fetch = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == youtubeId })
        let videos = try? context.fetch(fetch)
        return videos?.first
    }

    static func getModelId(for youtubeId: String) -> PersistentIdentifier? {
        getVideo(for: youtubeId)?.persistentModelID
    }

    static func insertQueueEntriesAsync(at index: Int = 0,
                                        youtubeId: String) {
        if let videoId = getModelId(for: youtubeId) {
            _ = insertQueueEntriesAsync(at: index, videoIds: [videoId])
        }
    }

    /// - Parameter filter: the slice `index` counts in.
    static func insertQueueEntries(at index: Int = 0,
                                   videos: [Video],
                                   filter: QueueFilter = .all,
                                   autoStacking: AutoStacking = .moveStack,
                                   modelContext: ModelContext) {
        // workaround: update queue on main thread, animations don't work on iOS 18 otherwise
        VideoActor.insertQueueEntries(
            at: index,
            videos: videos,
            filter: filter,
            autoStacking: autoStacking,
            modelContext: modelContext
        )
        try? modelContext.save()
    }

    static func queuePosition(before order: Int, excluding video: Video, _ modelContext: ModelContext) -> Int {
        QueueFilter.all.entries(modelContext).count { $0.order < order && $0.video != video }
    }

    static func insertQueueEntriesAsync(at index: Int = 0,
                                        videoIds: [PersistentIdentifier],
                                        filter: QueueFilter = .all) -> Task<(), Error> {
        let task = Task.detached {
            let repo = VideoActor()
            try await repo.insertQueueEntries(at: index, videoIds: videoIds, filter: filter)
        }
        return task
    }

    static func addToBottomQueueAsync(videoId: PersistentIdentifier) -> Task<(), Error> {
        let task = Task.detached {
            let repo = VideoActor()
            try await repo.addToBottomQueue(videoId: videoId)
        }
        return task
    }

    static func addToBottomQueue(video: Video, modelContext: ModelContext) {
        try? VideoActor.addToBottomQueue(video: video, modelContext: modelContext)
    }

    @MainActor
    static func addToStack(
        _ video: Video,
        _ target: QueueStackTarget,
        filter: QueueFilter = .all,
        modelContext: ModelContext
    ) {
        switch target {
        case .existing(let stackId):
            guard let stack: QueueStack = modelContext.existingModel(for: stackId) else { return }
            QueueStackService.add(video, to: stack, modelContext: modelContext)
        case .new(let end, let order, let autoFill):
            let stack = createStack(with: video, at: end, filter: filter, modelContext: modelContext)
            stack?.order = order
            if let stack, let autoFill,
               let source: Subscription = modelContext.existingModel(for: autoFill.sourceId) {
                stack.skipWatched = autoFill.skipWatched
                QueueStackService.startFilling(
                    stack,
                    from: source,
                    keepReady: autoFill.keepReady,
                    newestFirst: autoFill.newestFirstInManualOrder
                )
                QueueStackFiller.shared.schedule(modelContext)
            }
        }
        try? modelContext.save()
        QueueStackNamer.shared.schedule(modelContext)
    }

    @MainActor
    private static func createStack(
        with video: Video,
        at end: QueueStackTarget.QueueEnd,
        filter: QueueFilter,
        modelContext: ModelContext
    ) -> QueueStack? {
        switch end {
        case .next:
            if let entry = video.queueEntry, filter.isTopOfQueue(order: entry.order, modelContext) { break }
            insertQueueEntries(at: 1, videos: [video], filter: filter, autoStacking: .off, modelContext: modelContext)
        case .last:
            insertQueueEntries(at: -1, videos: [video], autoStacking: .off, modelContext: modelContext)
        }
        return video.queueEntry.flatMap { QueueStackService.createStack(with: [$0], modelContext: modelContext) }
    }

    @MainActor
    static func addToStackAsync(
        videoId: PersistentIdentifier,
        _ target: QueueStackTarget,
        filter: QueueFilter
    ) -> Task<(), Error> {
        Task {
            let context = DataProvider.mainContext
            guard let video: Video = context.existingModel(for: videoId) else { return }
            addToStack(video, target, filter: filter, modelContext: context)
        }
    }

    static func addForeignUrls(_ urls: [URL],
                               in videoPlacement: VideoPlacementArea?,
                               at index: Int = 1,
                               markAsNew: Bool = false
    ) -> Task<(), Error> {
        Log.info("addForeignUrls")
        let task = Task.detached {
            let repo = VideoActor()
            try await repo.addForeignUrls(
                urls,
                in: videoPlacement,
                at: index,
                markAsNew: markAsNew
            )
        }
        return task
    }

    @MainActor
    static func importFirst(_ url: URL, in placement: VideoPlacementArea?, at index: Int = 1) async throws -> Video? {
        let videoIds = try await addForeignUrlsReturningIds([url], in: placement, at: index)
        return videoIds.first.flatMap { DataProvider.mainContext.existingModel(for: $0) }
    }

    static func addForeignUrlsReturningIds(
        _ urls: [URL],
        in videoPlacement: VideoPlacementArea?,
        at index: Int = 1
    ) async throws -> [PersistentIdentifier] {
        try await Task.detached {
            try await VideoActor().addForeignUrls(urls, in: videoPlacement, at: index, markAsNew: false)
        }.value
    }

    static func getTopVideoInQueue(_ context: ModelContext, _ filter: QueueFilter = .all) -> Video? {
        if let nextVideo = filter.entries(context, limit: 1).first?.video {
            if nextVideo.isNew {
                _ = setIsNew(nextVideo.persistentModelID, false)
            }
            return nextVideo
        }
        return nil
    }

    static func toggleBookmarkFetch(_ videoId: PersistentIdentifier, _ context: ModelContext) -> (Task<(), Error>)? {
        if let video: Video = context.existingModel(for: videoId) {
            toggleBookmark(video)
            try? context.save()
        }
        return nil
    }

    static func toggleBookmark(_ video: Video) {
        video.bookmarkedDate = video.bookmarkedDate == nil ? .now : nil
    }

    static func setIsNew(_ videoId: PersistentIdentifier, _ value: Bool) -> Task<(), Error> {
        return forceUpdateVideo(videoId, isNew: value, delay: 0)
    }

    static func clearList(_ list: ClearList,
                          _ direction: ClearDirection,
                          index: Int? = nil,
                          date: Date? = nil,
                          filter: QueueFilter = .all,
                          _ modelContext: ModelContext) {
        try? VideoActor.clearList(
            list,
            direction,
            index: index,
            date: date,
            filter: filter,
            modelContext
        )
    }

    static func inboxShortsCount() -> Task<Int?, Never> {
        return Task.detached {
            let repo = VideoActor()
            return await repo.inboxShortsCount()
        }
    }

    static func clearAllYtShortsFromInbox(_ modelContext: ModelContext) {
        let fetch = FetchDescriptor<InboxEntry>(predicate: #Predicate { $0.video?.isYtShort == true })
        if let entries = try? modelContext.fetch(fetch) {
            for entry in entries {
                deleteInboxEntry(entry, modelContext: modelContext)
            }
            try? modelContext.save()
        }
    }

    static func existingVideoModel(from videoData: VideoData, modelContext: ModelContext) -> Video? {
        if let video = videoData as? Video {
            return video
        }
        return videoData.persistentId.flatMap { modelContext.existingModel(for: $0) }
    }

    static func getVideoModel(from videoData: VideoData, modelContext: ModelContext) -> Video? {
        if let model = existingVideoModel(from: videoData, modelContext: modelContext) {
            return model
        }
        if let video = videoData as? SendableVideo {
            // Transient (e.g. a search result): dedupe by youtubeId, otherwise
            // materialise it into the store on demand so queue/play/swipe actions work.
            let model: Video
            if let existing = getVideo(for: video.youtubeId, modelContext: modelContext) {
                model = existing
            } else {
                model = video.createVideo()
                modelContext.insert(model)
                if let show = video.subscription, show.isPodcast {
                    associatePodcast(model, show: show, modelContext: modelContext)
                } else if !associatePlaylist(
                    model,
                    playlistId: video.subscription?.youtubePlaylistId,
                    modelContext: modelContext
                ) {
                    associateSubscription(
                        model,
                        channelId: video.youtubeChannelId,
                        feedTitle: video.feedTitle ?? video.subscription?.title,
                        modelContext: modelContext
                    )
                }
                try? modelContext.save()
            }
            if !model.isPodcast,
               model.videoDescription?.isEmpty ?? true || model.subscription == nil || model.publishedDate == nil {
                fetchMissingInfoInBg(youtubeId: model.youtubeId)
            }
            return model
        }
        return nil
    }

    /// The podcast equivalent of `associateSubscription`: shows are matched on their feed URL.
    private static func associatePodcast(
        _ video: Video,
        show: SendableSubscription,
        modelContext: ModelContext
    ) {
        guard let feedUrl = show.link else { return }
        let fetch = FetchDescriptor<Subscription>(predicate: #Predicate { $0.isPodcast == true })
        if let existing = (try? modelContext.fetch(fetch))?.first(where: { $0.link == feedUrl }) {
            existing.videos?.append(video)
            return
        }
        let sub = show.createSubscription()
        sub.isArchived = true
        modelContext.insert(sub)
        sub.videos?.append(video)
    }

    private static func associatePlaylist(
        _ video: Video,
        playlistId: String?,
        modelContext: ModelContext
    ) -> Bool {
        guard let playlistId else { return false }
        var fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
            $0.youtubePlaylistId == playlistId
        })
        fetch.fetchLimit = 1
        guard let existing = try? modelContext.fetch(fetch).first else { return false }
        existing.videos?.append(video)
        return true
    }

    /// Links a (just-materialised) video to its channel's subscription, creating an
    /// archived subscription when the user isn't subscribed — mirrors the foreign-video
    /// flow in `VideoActor.addSubscriptionsForForeignVideos` so the channel shows up in
    /// the queue/player.
    private static func associateSubscription(
        _ video: Video,
        channelId: String?,
        feedTitle: String?,
        modelContext: ModelContext
    ) {
        guard let channelId, !channelId.isEmpty else { return }
        var fetch = FetchDescriptor<Subscription>(predicate: #Predicate {
            $0.youtubePlaylistId == nil && $0.youtubeChannelId == channelId
        })
        fetch.fetchLimit = 1
        // Append to `subscription.videos` (the @Relationship-owning side) rather than
        // setting the bare inverse `video.subscription` — matches VideoActor's foreign-video
        // flow and reliably persists the link (setting only the inverse can be dropped).
        if let existing = try? modelContext.fetch(fetch).first {
            existing.videos?.append(video)
            video.youtubeChannelId = existing.youtubeChannelId
            return
        }
        let link = try? UrlService.getFeedUrlFromChannelId(channelId)
        let sub = Subscription(
            link: link,
            title: feedTitle ?? "",
            isArchived: true,
            youtubeChannelId: channelId
        )
        modelContext.insert(sub)
        sub.videos?.append(video)
    }

    @MainActor
    @discardableResult
    static func deferVideo(_ videoId: PersistentIdentifier, deferDate: Date) -> Bool {
        Log.info("deferVideo: \(deferDate)")
        let context = DataProvider.mainContext
        let video: Video? = context.existingModel(for: videoId)
        guard let video else {
            return false
        }
        video.deferDate = deferDate
        video.isNew = false
        clearEntries(from: video, modelContext: context)
        try? context.save()

        scheduleDeferedVideoNotification(video, deferDate: deferDate)
        return true
    }

    @MainActor
    static func scheduleDeferedVideoNotification(_ video: Video, deferDate: Date) {
        #if os(iOS) || os(visionOS)
        var info = NotificationInfo(
            "🕑 " + (video.subscription?.title ?? ""),
            video.title,
            video: video.toExport,
            placement: .queue,
            enableActions: true
        )
        let imageUrl = video.thumbnailUrl
        Task {
            let userInfo = NotificationManager.getUserInfo(
                tab: .queue,
                notificationInfo: info,
                addEntriesOnReceive: true,
                )
            if let imageUrl {
                info.video?.thumbnailData = try? await ImageService.loadImageData(url: imageUrl)
            }
            NotificationManager.sendNotification(info, userInfo: userInfo, triggerDate: deferDate)
        }
        #endif
    }

    @MainActor
    static func cancelDeferVideo(_ video: Video) {
        video.deferDate = nil
        try? video.modelContext?.save()
        #if os(iOS) || os(visionOS)
        Task {
            await NotificationManager.cancelNotifications(forVideos: [video.youtubeId])
        }
        #endif
    }

    static func consumeDeferredVideos(_ clearedYouTubeId: String? = nil) {
        Task.detached {
            let repo = VideoActor()
            await repo.consumeDeferredVideos(clearedYouTubeId)
        }
    }

    @MainActor
    static func updateVideoData(_ videoId: PersistentIdentifier?, videoData: FetchVideoData) -> Video? {
        guard let videoId else {
            Log.error("updateVideoData: video is nil")
            return nil
        }
        let context = DataProvider.mainContext
        guard let video: Video = context.existingModel(for: videoId) else {
            return nil
        }
        if let thumbnailUrl = videoData.thumbnailUrl,
           video.thumbnailUrl?.absoluteString.isEmpty != false {
            video.thumbnailUrl = URL(string: thumbnailUrl)
        }
        if let title = videoData.title,
           video.title.isEmpty != false {
            video.title = title
        }
        if let channelId = videoData.channelId, video.subscription == nil {
            var subscription = SubscriptionService.getRegularChannel(channelId)
            if subscription == nil {
                let newSubscription = Subscription(
                    link: try? UrlService.getFeedUrlFromChannelId(channelId),
                    title: videoData.channelTitle ?? "",
                    isArchived: true,
                    youtubeChannelId: channelId
                )
                context.insert(newSubscription)
                subscription = newSubscription
            }
            guard let subscription else {
                Log.error("updateVideoData: subscription is nil")
                return nil
            }
            if subscription.videos != nil {
                subscription.videos?.append(video)
            } else {
                subscription.videos = [video]
            }
            if subscription.modelContext == context {
                Log.info("updateVideoData: subscription exists in same context")
                video.subscription = subscription
            }
            video.youtubeChannelId = videoData.channelId
        }
        try? context.save()
        return video
    }

    @MainActor
    static func clearNewStatus(for list: NavigationTab) {
        Log.info("clearNewStatus for \(list)")
        var descriptor: FetchDescriptor<Video>?
        switch list {
        case .inbox:
            descriptor = FetchDescriptor<Video>(
                predicate: #Predicate<Video> { $0.isNew && $0.inboxEntry != nil }
            )
        case .queue:
            descriptor = FetchDescriptor<Video>(
                predicate: #Predicate<Video> { $0.isNew && $0.queueEntry != nil }
            )
        default:
            Log.error("clearNewStatus: Unsupported list type")
            return
        }
        guard let descriptor else {
            Log.error("clearNewStatus: Fetch descriptor is nil")
            return
        }
        let context = DataProvider.mainContext
        do {
            let videos = try context.fetch(descriptor)
            for video in videos {
                video.isNew = false
            }
            try context.save()
        } catch {
            Log.error("clearNewStatus: Failed to fetch videos - \(error)")
        }
    }
}

/// Debounce buffer for `forceUpdateVideo`. Every call used to spawn its own task and its own
/// `context.save()`, so a burst — seeking, above all — turned into a burst of overlapping writes
/// and, with a CloudKit-mirrored store behind them, of exported record versions. Instead the
/// values are folded into one pending update per video and written once when the burst settles.
@MainActor
private enum PendingVideoUpdates {
    private struct Update {
        var duration: Double?
        var elapsedSeconds: Double?
        var isNew: Bool?
        var generation = 0
        let stagedAt = Date.now
    }

    private static var pending = [PersistentIdentifier: Update]()
    private static var lastGeneration = 0

    /// Folds new values into the pending update, returning the generation that owns it.
    static func stage(
        _ videoModelId: PersistentIdentifier,
        duration: Double?,
        elapsedSeconds: Double?,
        isNew: Bool?
    ) -> Int {
        var update = pending[videoModelId] ?? Update()
        if let duration { update.duration = duration }
        if let elapsedSeconds { update.elapsedSeconds = elapsedSeconds }
        if let isNew { update.isNew = isNew }
        lastGeneration += 1
        update.generation = lastGeneration
        pending[videoModelId] = update
        return update.generation
    }

    /// - Parameter generation: the caller's claim on the pending update; a newer `stage` will have
    ///   superseded it, in which case that caller writes instead. `nil` takes over unconditionally.
    static func commit(_ videoModelId: PersistentIdentifier, generation: Int?, maxDelay: Double? = nil) {
        if let generation, let update = pending[videoModelId], update.generation != generation {
            guard let maxDelay, Date.now.timeIntervalSince(update.stagedAt) * 1000 >= maxDelay else {
                return
            }
        }
        guard let update = pending.removeValue(forKey: videoModelId) else {
            return
        }

        let context = DataProvider.mainContext
        guard let model: Video = context.existingModel(for: videoModelId) else {
            Log.warning("forceUpdateVideo: video not found")
            return
        }
        withAnimation {
            if let duration = update.duration {
                model.duration = duration
            }
            if let elapsedSeconds = update.elapsedSeconds {
                model.elapsedSeconds = elapsedSeconds
            }
            if let isNew = update.isNew {
                model.isNew = isNew
            }
        }
        try? context.save()
    }

    static func commitAll() {
        for videoModelId in Array(pending.keys) {
            commit(videoModelId, generation: nil)
        }
    }
}
