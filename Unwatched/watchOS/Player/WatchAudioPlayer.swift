//
//  WatchAudioPlayer.swift
//  UnwatchedWatch
//

import AVFoundation
import Combine
import MediaPlayer
import Observation
import SwiftData
import SwiftUI
import UnwatchedShared

/// Plays one video's audio at a time and keeps the queue position it came from.
///
/// Deliberately a plain `AVPlayer` rather than anything the phone app uses: there is no video layer
/// and no watch-history reporting here. Only a downloaded episode with its silence trimmed plays in
/// `engine` instead. What it does own is the audio session and the Now Playing entry, which is what
/// lets sound keep going once the wrist drops and the screen sleeps.
@MainActor
@Observable
final class WatchAudioPlayer {
    private(set) var video: Video?
    private(set) var isPlaying = false
    private(set) var isLoading = false
    var errorMessage: String?

    /// Seconds, mirrored from the player so views can observe them.
    var currentTime: Double = 0
    var duration: Double?

    /// Read once per item: `sortedChapterData` re-derives and re-sorts on every access.
    private(set) var chapters: [SendableChapter] = [] {
        didSet { remoteChapters = chapters.map(WatchRemoteChapter.init) }
    }
    private(set) var remoteChapters: [WatchRemoteChapter] = []

    /// How far the seek controls move in the current item. Resolved per item rather than per read:
    /// the tag lookup fetches, and the controls read this once a second while playing.
    private(set) var seekIntervals = WatchSeek.default
    @ObservationIgnored private var tagSeekSeconds: Double?

    @ObservationIgnored private(set) var player: AVPlayer?
    /// Plays instead of `player` while silence is trimmed.
    @ObservationIgnored var engine: PodcastAudioEngine?
    @ObservationIgnored var engineTickTask: Task<Void, Never>?
    @ObservationIgnored private var speedSync: AnyCancellable?
    @ObservationIgnored private var trimSilenceSync: AnyCancellable?
    /// The synced setting, mirrored because the key-value store doesn't publish to Observation.
    var trimSilence = CloudKeyValueStore.trimSilence
    /// Bumped on every speed change: neither the key-value store nor SwiftData publishes to Observation.
    var speedRevision = 0
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var interruptionSync: AnyCancellable?
    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    /// Remaining stream URLs for the current video, in preference order.
    @ObservationIgnored private var candidates: [URL] = []
    @ObservationIgnored private var startSeconds: Double = 0
    /// The tag continuous play was last set from, see `applyTagContinuousPlay`.
    @ObservationIgnored private var continuousPlayTagId: PersistentIdentifier?

    init() {
        setupRemoteCommands()
        speedSync = CloudKeyValueStore.defaultPlaybackSpeedChanges.sink { [weak self] _ in
            self?.speedChanged()
        }
        trimSilenceSync = CloudKeyValueStore.trimSilenceChanges.sink { [weak self] enabled in
            guard let self, enabled != trimSilence else { return }
            applyTrimSilence(enabled)
        }
        interruptionSync = NotificationCenter.default
            .publisher(for: AVAudioSession.interruptionNotification)
            .filter { note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                return type == AVAudioSession.InterruptionType.began.rawValue
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, isPlaying else { return }
                togglePlay()
            }
        PodcastDownloadManager.shared.onEpisodeDownloaded = { [weak self] youtubeId in
            guard let self, let video, video.youtubeId == youtubeId else { return }
            loadChapters(for: video)
        }
    }

    #if DEBUG
    /// What the underlying player is actually doing, for the simulator probe in `DebugSeed`.
    var debugState: String {
        if let engine {
            let reading = engine.reading
            return "engine rate=\(reading.rate) rendered=\(reading.rendered) episode=\(reading.episode)"
        }
        let item = player?.currentItem
        let status = switch item?.status {
        case .readyToPlay: "ready"
        case .failed: "failed"
        case .unknown: "unknown"
        default: "nil"
        }
        let waiting = player?.reasonForWaitingToPlay?.rawValue ?? "-"
        let error = item?.error?.localizedDescription ?? player?.error?.localizedDescription ?? "-"
        return "status=\(status) waiting=\(waiting) rate=\(player?.rate ?? -1) "
            + "empty=\(item?.isPlaybackBufferEmpty ?? false) likelyToKeepUp=\(item?.isPlaybackLikelyToKeepUp ?? false) "
            + "loaded=\(item?.loadedTimeRanges.first?.timeRangeValue.duration.seconds ?? -1) error=\(error)"
    }
    #endif

    // MARK: - Loading

    func play(_ video: Video) {
        guard video.persistentModelID != self.video?.persistentModelID else {
            togglePlay()
            return
        }

        loadTask?.cancel()
        teardownPlayer()

        self.video = video
        chapters = video.sortedChapterData
        loadChapters(for: video)
        tagSeekSeconds = Tag.seekSecondsTag(for: video)?.seekSeconds
        refreshSeekIntervals()
        applyTagContinuousPlay(for: video)
        lastPersisted = 0
        lastReported = 0
        // What's playing heads the download window; moving on frees the one behind it.
        PodcastDownloadManager.shared.playingYoutubeId = video.youtubeId
        PodcastDownloadManager.shared.scheduleSync(planning: video.modelContext)
        errorMessage = nil
        isLoading = true
        currentTime = video.elapsedSeconds ?? 0
        duration = video.duration

        loadTask = Task {
            do {
                let urls = try await WatchStreamResolver.streamCandidates(for: video)
                guard !Task.isCancelled else { return }
                candidates = urls
                startSeconds = video.elapsedSeconds ?? 0
                await playNextCandidate()
            } catch {
                guard !Task.isCancelled else { return }
                isLoading = false
                errorMessage = error.localizedDescription
                Log.player.error("watch playback failed: \(error)")
            }
        }
    }

    private func loadChapters(for video: Video) {
        let youtubeId = video.youtubeId
        Task {
            let found = video.isPodcast
                ? await ChapterService.fetchPodcastChapters(for: video)
                : await ChapterService.fetchAutoChapters(for: video)
            guard found,
                  let current = self.video, current.youtubeId == youtubeId else { return }
            current.chaptersDidChange()
            chapters = current.sortedChapterData
        }
    }

    /// Starts the next candidate, or reports that none of them played.
    private func playNextCandidate() async {
        guard !candidates.isEmpty else {
            isLoading = false
            isPlaying = false
            errorMessage = WatchPlaybackError.noStream.localizedDescription
            Log.player.error("watch playback: no candidate stream played")
            return
        }
        await start(url: candidates.removeFirst(), at: startSeconds)
    }

    private func start(url: URL, at seconds: Double) async {
        let starting = video
        // No route, no playback: an AVPlayer told to play without an active session simply sits
        // there, and the failure would show up as a silent, stuck progress bar.
        let isActive = await activateSession()
        guard !Task.isCancelled, video === starting else { return }
        guard isActive else {
            isLoading = false
            isPlaying = false
            return
        }

        let loaded = canTrimSilence(url: url) ? await loadEngine(url: url, at: seconds) : nil
        guard !Task.isCancelled, video === starting else { return }
        // the setting can change during the load
        if let loaded, canTrimSilence(url: url) {
            adopt(loaded)
        } else {
            makePlayer(url: url, at: seconds)
        }
        isPlaying = true
        isLoading = false
        resumePlayback()
        updateNowPlaying()
    }

    /// Carries on from the same place, on `loaded` or, without one, on a plain `AVPlayer`.
    func replacePlayer(url: URL, with loaded: PodcastAudioEngine?) {
        currentTime = playerTime ?? currentTime
        teardownPlayer()
        if let loaded {
            loaded.seek(to: currentTime)
            adopt(loaded)
        } else {
            makePlayer(url: url, at: currentTime)
        }
        if isPlaying {
            resumePlayback()
        }
        updateNowPlaying()
    }

    private func makePlayer(url: URL, at seconds: Double) {
        let item = AVPlayerItem(url: url)
        // No picture is shown, so a stream with video plays its smallest variant.
        item.preferredPeakBitRate = 1
        let player = AVPlayer(playerItem: item)
        // Without this the watch pauses playback whenever the stream stalls for a moment on a weak
        // Wi-Fi link, which on a wrist is most of the time.
        player.automaticallyWaitsToMinimizeStalling = true
        self.player = player

        if seconds > 0 {
            // The completion handler is what picks the non-async overload; awaiting the seek would
            // hold playback back until an item that is not ready yet becomes seekable.
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) { _ in }
        }

        observe(player, item: item)
        Log.player.info("watch playback started at \(Int(seconds))s: \(url.host() ?? "?")")
        // `defaultRate` rather than plain `play()`: it also applies when the system's own
        // Now Playing controls resume playback, so the speed survives a pause.
        player.defaultRate = Float(playbackSpeed)
    }

    private func observe(_ player: AVPlayer, item: AVPlayerItem) {
        // A rejected CDN URL fails the item rather than erroring the player, and it does so within
        // a second or so — soon enough to move to the next candidate without the listener noticing.
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in
                guard let self, self.player?.currentItem === item else { return }
                Log.player.info("watch playback: candidate failed (\(item.error?.localizedDescription ?? "unknown"))")
                if self.currentTime > 0 { self.startSeconds = self.currentTime }
                self.teardownPlayer()
                await self.playNextCandidate()
            }
        }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let itemDuration = self.player?.currentItem?.duration.seconds,
                   itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
                self.tick(time.seconds)
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.finish()
            }
        }
    }

    func tick(_ seconds: Double) {
        currentTime = seconds
        skipInactiveChapter()
        persistProgress()
    }

    // MARK: - Transport

    var hasPlayer: Bool {
        player != nil || engine != nil
    }

    private var playerTime: Double? {
        let seconds = engine?.currentTime ?? player?.currentTime().seconds
        return seconds.flatMap { $0.isFinite ? $0 : nil }
    }

    private func resumePlayback() {
        player?.play()
        playEngine()
    }

    func togglePlay() {
        guard hasPlayer else { return }
        if isPlaying {
            player?.pause()
            pauseEngine()
            isPlaying = false
            persistProgress(force: true)
            updateNowPlaying()
            return
        }
        // Resuming re-activates: the session is deactivated for us whenever something else takes
        // the route over, and the picker may need to come back up.
        isPlaying = true
        updateNowPlaying()
        Task {
            guard await activateSession() else {
                isPlaying = false
                updateNowPlaying()
                return
            }
            // paused again, or on to another item, while the route picker was up
            guard isPlaying else { return }
            resumePlayback()
        }
    }

    func reloadChapters() {
        chapters = video?.sortedChapterData ?? []
    }

    func seek(to seconds: Double) {
        guard hasPlayer else { return }
        let target = max(0, seconds)
        player?.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        engine?.seek(to: target, betweenWords: true)
        currentTime = target
        updateNowPlaying()
    }

    func seek(by seconds: Double) {
        seek(to: currentTime + seconds)
    }

    func stop() {
        loadTask?.cancel()
        PodcastDownloadManager.shared.playingYoutubeId = nil
        candidates = []
        teardownPlayer()
        video = nil
        chapters = []
        tagSeekSeconds = nil
        refreshSeekIntervals()
        isPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Call before removing it from the queue.
    func leaveCurrent(playNext: Bool, in context: ModelContext) {
        if playNext, let next = nextInQueue(in: context), next.youtubeId != video?.youtubeId {
            play(next)
        } else {
            stop()
        }
    }

    func refreshSeekIntervals() {
        seekIntervals = WatchSeek(seconds: tagSeekSeconds)
        applySeekIntervals()
    }

    /// The next entry of the tag the wearer is looking at, so continuous play stays in the filter.
    @MainActor
    func nextInQueue(in context: ModelContext? = nil) -> Video? {
        guard let context = context ?? video?.modelContext else { return nil }
        let tags = (try? context.fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\.order)]))) ?? []
        let name = UserDefaults.standard.string(forKey: Const.watchSelectedTagName) ?? ""
        let filter = QueueFilter(tag: tags.first { $0.name == name }, in: tags)
        let videos = ((try? context.fetch(filter.descriptor())) ?? []).compactMap(\.video)

        guard let current = video?.youtubeId else { return videos.first }
        guard let index = videos.firstIndex(where: { $0.youtubeId == current }) else {
            return videos.first
        }
        return index + 1 < videos.count ? videos[index + 1] : nil
    }

    /// Continuous play follows the tag, on the terms `PlayerManager` sets it on the phone: only
    /// where playback moves into a different tag than the one that last set it, so a manual flip
    /// stands for the rest of that tag.
    private func applyTagContinuousPlay(for video: Video) {
        guard let tag = Tag.continuousPlayTag(for: video),
              let continuousPlay = tag.continuousPlay else {
            continuousPlayTagId = nil
            return
        }
        guard tag.persistentModelID != continuousPlayTagId else { return }
        continuousPlayTagId = tag.persistentModelID
        UserDefaults.standard.set(continuousPlay, forKey: Const.continuousPlay)
    }

    /// Reaching the end doesn't mark anything watched — that stays the phone's call.
    func finish() {
        isPlaying = false
        guard UserDefaults.standard.bool(forKey: Const.continuousPlay),
              let next = nextInQueue() else { return }
        play(next)
    }

    private func teardownPlayer() {
        persistProgress(force: true)
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        statusObservation?.invalidate()
        statusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player = nil
        unloadEngine()
    }

    // MARK: - Progress

    /// The position, for the phone to pick the item up where the wrist left it.
    func reportProgress() {
        persistProgress(force: true)
    }

    /// Every few seconds rather than every tick: each write dirties the context and may export.
    private func persistProgress(force: Bool = false) {
        guard let video, currentTime > 0 else { return }
        guard force || abs(currentTime - lastPersisted) >= Self.persistInterval else { return }
        lastPersisted = currentTime
        video.elapsedSeconds = currentTime

        guard force, currentTime != lastReported else { return }
        lastReported = currentTime
        WatchQueueClient.shared.report(.setProgress(youtubeId: video.youtubeId, seconds: currentTime))
    }

    @ObservationIgnored private var lastPersisted: Double = 0
    @ObservationIgnored private var lastReported: Double = 0
    private static let persistInterval: Double = 5
}
