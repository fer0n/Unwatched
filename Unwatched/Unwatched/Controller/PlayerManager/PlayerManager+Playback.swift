//
//  PlayerManager+Playback.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import OSLog
import UnwatchedShared

enum VideoEndAction {
    case restart, stop, continuousPlay, finish
}

extension PlayerManager {
    /// The engine that owns playback, which is whichever player is on screen.
    @MainActor
    var backend: any PlayerBackend {
        #if DEBUG
        if let backendOverride {
            return backendOverride
        }
        #endif
        #if os(visionOS)
        if plays3D {
            return SpatialPlayerBackend.shared
        }
        #endif
        return PlayerSwitchManager.shared.activeType.playsNatively
            ? AVPlayerViewModel.shared
            : WebPlayerBackend.shared
    }
}

// PlayerManager+Playback
extension PlayerManager {

    static let videoTransitionFade: Double = 0.4
    private static let videoTransitionTimeout: Double = 5

    /// Fades to black, swaps in the next video, stays covered until it plays.
    /// Callers switch videos via `setNextVideo`, which is what triggers this.
    @MainActor
    func fadeToNextVideo(_ swap: @escaping @MainActor () -> Void) {
        transitionTask?.cancel()
        transitionCovered = true
        transitionPendingSwap = true
        transitionTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.videoTransitionFade))
            guard !Task.isCancelled else { return }
            swap()
            self?.transitionPendingSwap = false
            // fallback for a video that never gets going
            try? await Task.sleep(for: .seconds(Self.videoTransitionTimeout))
            guard !Task.isCancelled else { return }
            self?.endVideoTransition()
        }
    }

    @MainActor
    func endVideoTransition() {
        // the outgoing video reporting in doesn't end a transition that's still waiting to swap
        guard !transitionPendingSwap else { return }
        transitionTask?.cancel()
        transitionTask = nil
        if transitionCovered { transitionCovered = false }
    }

    @MainActor
    func handleAutoStart(_ url: URL?) {
        Log.player.info("handleAutoStart")
        if let url, let videoId = UrlService.getYoutubeIdFromUrl(url: url) {
            guard video?.youtubeId == videoId else {
                Log.player.warning("outdated video \(videoId) != \(video?.youtubeId ?? "nil"), stopping")
                return
            }
        }
        guard let source = videoSource else {
            Log.player.info("no source, stopping")
            endVideoTransition()
            return
        }
        Log.player.info("source: \(String(describing: source))")
        var starting = false
        switch source {
        case .continuousPlay:
            let continuousPlay = UserDefaults.standard.bool(forKey: Const.continuousPlay)
            if continuousPlay {
                play()
                starting = true
            }
        case .nextUp, .restore:
            break
        case .userInteraction:
            play()
            starting = true
        case .playWhenReady:
            play()
            starting = true
        case .hotSwap, .errorSwap:
            if previousIsPlaying {
                play()
                starting = true
            }
        @unknown default:
            break
        }
        if !starting {
            // loaded, but nothing will start it: uncovering can't wait for playback here
            endVideoTransition()
        }
        videoSource = nil
    }

    /// - Parameter immediate: skip the debounce and write through. The model is updated right away
    ///   either way; only the save is normally deferred, which is no use when the app is about to
    ///   be suspended.
    @MainActor
    func updateElapsedTime(_ time: Double? = nil, videoId: String? = nil, immediate: Bool = false) {
        if videoId != nil && videoId != video?.youtubeId {
            // avoid updating the wrong video
            Log.player.info("updateElapsedTime: wrong video to update")
            return
        }
        Log.player.info("updateElapsedTime")

        if let time, currentTime != time {
            currentTime = time
        }
        guard let time = currentTime,
              let modelId = video?.persistentModelID else {
            Log.player.info("updateElapsedTime: nothing to update")
            return
        }
        if isPlaying {
            publishPosition(time, throttled: !immediate)
        }
        // An unchanged value can still be waiting on a debounced save, so `immediate` writes anyway
        guard video?.elapsedSeconds != time || immediate else {
            Log.player.info("updateElapsedTime: no change")
            return
        }

        video?.elapsedSeconds = time
        PlaybackPositionBackup.record(time, youtubeId: video?.youtubeId, force: true)
        if immediate {
            VideoService.forceUpdateVideoNow(modelId, elapsedSeconds: time)
        } else {
            _ = VideoService.forceUpdateVideo(
                modelId,
                elapsedSeconds: time,
                delay: Const.elapsedTimeSaveDebounceSeconds * 1000,
                maxDelay: Const.elapsedTimeSaveMaxDelaySeconds * 1000
            )
        }
    }

    @MainActor
    func handlePlayingTick(_ time: Double) {
        monitorChapters(time: time)
        trackSpeedUsage()
        PlaybackPositionBackup.record(time, youtubeId: video?.youtubeId)
    }

    @MainActor
    var chapterEndTime: Double? {
        currentEndTime.flatMap { $0 > 0 ? $0 : nil } ?? video?.duration
    }

    @MainActor
    var currentRemaining: Double? {
        if let end = chapterEndTime,
           let current = currentTime {
            return max(end - current, 0)
        }
        return nil
    }

    @MainActor
    var currentRemainingText: String? {
        currentRemaining?.formatTimeMinimal
    }

    @MainActor
    func playVideo(_ video: Video) {
        self.videoSource = .userInteraction
        if self.video?.youtubeId != video.youtubeId {
            setNextVideo(video, .userInteraction)
        } else {
            Log.player.info("playVideo: video already playing")
            play()
        }
    }

    @MainActor
    func play() {
        startedPlaying()
        backend.play()
    }

    @MainActor
    func pause(file: String = #fileID, line: Int = #line) {
        stoppedPlaying("pause", file: file, line: line)
        cancelPendingAutoStart()
        backend.pause()
    }

    /// A page still loading can't be paused, and its pending auto-start would undo the tap once it finishes.
    @MainActor
    private func cancelPendingAutoStart() {
        guard isLoading != nil else { return }
        switch videoSource {
        case .userInteraction, .playWhenReady, .continuousPlay:
            videoSource = nil
        case .hotSwap, .errorSwap:
            previousIsPlaying = false
        case .nextUp, .restore, .none:
            break
        @unknown default:
            break
        }
    }

    /// The engine reporting that it started on its own — the page's own controls, an interruption ending,
    /// `AVPlayer`'s rate changing.
    @MainActor
    func reportPlaying() {
        startedPlaying()
    }

    @MainActor
    func reportPaused(file: String = #fileID, line: Int = #line) {
        stoppedPlaying("reportPaused", file: file, line: line)
    }

    @MainActor
    private func startedPlaying() {
        if self.isLoading != nil {
            self.videoSource = .playWhenReady
        }
        if !self.isPlaying {
            self.isPlaying = true
            noteLocalInteraction()
        }
        #if os(iOS)
        if let video {
            MediaSuggestionService.donate(video)
        }
        #endif
        clearVideoEnded()
        handleRotateOnPlay()
        handlePreciseChapterChangePlay()
    }

    @MainActor
    private func stoppedPlaying(_ action: String, file: String, line: Int) {
        if self.isPlaying {
            Log.player.info("isPlaying → false: \(action) from \(file):\(line)")
            self.isPlaying = false
            publishPosition()
        }
        clearVideoEnded()
        changeChapterTask?.cancel()
    }

    /// Restarts, pauses or plays the current video
    @MainActor
    func handlePlayButton() {
        if videoEnded {
            restartVideo()
        } else if isPlaying {
            pause()
        } else {
            play()
        }
    }

    @MainActor
    func restartVideo() {
        seek(to: 0)
        play()
    }

    @MainActor
    func seekForward(_ seconds: Double? = nil) -> Bool {
        seek(backward: false, seconds ?? userSeekSeconds)
    }

    @MainActor
    func seekBackward(_ seconds: Double? = nil) -> Bool {
        seek(backward: true, seconds ?? userSeekSeconds)
    }

    @MainActor
    var userSeekSeconds: Double {
        video.flatMap(Tag.seekSecondsTag(for:))?.seekSeconds ?? Self.defaultSeekSeconds
    }

    static var defaultSeekSeconds: Double {
        UserDefaults.standard.value(forKey: Const.doubleTapSeekDuration) as? Double ?? Const.seekSeconds
    }

    @MainActor
    var arrowKeySeekSeconds: Double {
        video.flatMap(Tag.seekSecondsTag(for:))?.seekSeconds ?? Self.defaultArrowKeySeekSeconds
    }

    static var defaultArrowKeySeekSeconds: Double {
        hasCustomSeekSeconds ? defaultSeekSeconds : Const.arrowKeySeekSeconds
    }

    private static var hasCustomSeekSeconds: Bool {
        UserDefaults.standard.object(forKey: Const.doubleTapSeekDuration) != nil
    }

    @MainActor
    func seek(backward: Bool, _ seconds: Double) -> Bool {
        if video != nil {
            let offset = backward ? -seconds : seconds
            let base = currentTime ?? 0
            let target = max(0, chapterAwareSeekTarget(from: base, offset: offset))
            backend.seek(to: target)
            if backward {
                backend.showCaptionsTemporarily(seconds)
            }
            updateElapsedTime(target, videoId: video?.youtubeId)
            clearVideoEnded()
            handleLocalSeek(target)
            return true
        }
        return false
    }

    @MainActor
    func seek(to time: CGFloat) {
        var target = time
        if let duration = video?.duration, time >= duration {
            target = duration - Const.seekToEndBuffer
        }
        backend.seek(to: target)
        clearVideoEnded()
        updateElapsedTime(target, videoId: video?.youtubeId)
        handleLocalSeek(target)
    }

    @MainActor
    var playbackSpeed: Double {
        get {
            temporaryPlaybackSpeed ?? unmodifiedPlaybackSpeed
        }
        set {
            setPlaybackSpeed(newValue)
        }
    }

    /// Set when `speed` is faster than the stream can play.
    @MainActor
    func speedCapNote(for speed: Double) -> String? {
        guard let speedCap, speed > speedCap else { return nil }
        return String(localized: "speedCappedNote \(SpeedHelper.label(speedCap))")
    }

    @MainActor
    var debouncedPlaybackSpeed: Double {
        get {
            _debouncedPlaybackSpeed ?? playbackSpeed
        }
        set {
            setPlaybackSpeed(newValue)
        }
    }

    @MainActor
    func setPlaybackSpeedDebounced(_ value: Double) {
        if temporaryPlaybackSpeed != nil {
            return
        }
        _debouncedPlaybackSpeed = value
        playbackSpeedTask?.cancel()
        playbackSpeedTask = Task {
            do {
                try await Task.sleep(for: .milliseconds(400))
                setPlaybackSpeed(value)
                _debouncedPlaybackSpeed = nil
            } catch { }
        }
    }

    @MainActor
    var unmodifiedPlaybackSpeed: Double {
        video?.customPlaybackSpeed ?? defaultPlaybackSpeed
    }

    @MainActor
    var temporarySlowDownThreshold: Bool {
        unmodifiedPlaybackSpeed >= Const.temporarySpeedSwap
    }

    @MainActor
    func signalMediaType() {
        guard videoSource != .restore, let video else { return }
        Signal.interaction("Player.Media", video.isPodcast ? "podcast" : "video")
    }

    @MainActor
    func setTemporaryPlaybackSpeed() {
        if temporarySlowDownThreshold {
            temporaryPlaybackSpeed = 1
        } else {
            temporaryPlaybackSpeed = tempSpeedUpValue
        }
        Signal.interaction("Player.setTemporarySpeed")
    }

    @MainActor
    func temporarySpeedUp() {
        temporaryPlaybackSpeed = tempSpeedUpValue
    }

    @MainActor
    func temporarySlowDown() {
        if unmodifiedPlaybackSpeed <= 1 {
            temporaryPlaybackSpeed = tempSlowDownValue
        } else {
            temporaryPlaybackSpeed = 1
        }
    }

    @MainActor
    func debouncedSpeedUp() {
        if let nextSpeed = SpeedHelper.getNextSpeed(after: debouncedPlaybackSpeed) {
            setPlaybackSpeedDebounced(nextSpeed)
        }
    }

    @MainActor
    func debouncedSlowDown() {
        if let nextSpeed = SpeedHelper.getPreviousSpeed(before: debouncedPlaybackSpeed) {
            setPlaybackSpeedDebounced(nextSpeed)
        }
    }

    var tempSpeedUpValue: Double {
        UserDefaults.standard.value(forKey: Const.temporarySpeedUp) as? Double ?? Const.speedMax
    }

    var tempSlowDownValue: Double {
        UserDefaults.standard.value(forKey: Const.temporarySlowDown) as? Double ?? Const.speedMin
    }

    @MainActor
    func tempSpeedChange(faster: Bool = false) -> Bool {
        if faster {
            if temporaryPlaybackSpeed == tempSpeedUpValue {
                temporaryPlaybackSpeed = nil
                return false
            } else {
                temporarySpeedUp()
                return true
            }
        } else {
            if [1, tempSlowDownValue].contains(temporaryPlaybackSpeed) {
                temporaryPlaybackSpeed = nil
                return false
            } else {
                temporarySlowDown()
                return true
            }
        }
    }

    @MainActor
    func resetTemporaryPlaybackSpeed() {
        temporaryPlaybackSpeed = nil
    }

    @MainActor
    var temporarySpeedToggleShortcut: PlayerShortcut {
        if let temporaryPlaybackSpeed {
            temporaryPlaybackSpeed == tempSpeedUpValue ? .temporarySpeedUp : .temporarySlowDown
        } else {
            temporarySlowDownThreshold ? .temporarySlowDown : .temporarySpeedUp
        }
    }

    @MainActor
    func toggleTemporaryPlaybackSpeed() {
        if temporaryPlaybackSpeed == nil {
            setTemporaryPlaybackSpeed()
        } else {
            resetTemporaryPlaybackSpeed()
        }
    }

    /// Toggle Picture-in-Picture. Logs on enter only, so `Player.PIP` counts deliberate
    /// user PIP starts for both the web and native players (auto-PIP on backgrounding is
    /// intentionally excluded — this answers "who uses the PIP button").
    @MainActor
    func togglePip() {
        guard pipEnabled || hasPipSurface else { return }
        setPip(!pipEnabled)
        if pipEnabled {
            Signal.interaction("Player.PIP")
        }
    }

    /// An audio episode has no picture to put in a picture, so the native player builds no layer to start PiP from
    /// (see `AVPlayerView.videoPlayerView`) and `PipButton` hides itself.
    @MainActor
    var hasPipSurface: Bool {
        !isAudioOnly && !plays3D
    }

    /// Where the player currently is, for analytics context. Shared by `Player.setPlaybackSpeed`
    /// and `Player.NextVideo` so the "portrait vs. landscape fullscreen vs. embedded" split
    /// stays comparable across surfaces.
    @MainActor
    var fullscreenContext: String {
        SheetPositionReader.shared.landscapeFullscreen
            ? "landscape"
            : (tallFullscreenActive ? "portrait" : "off")
    }

    @MainActor
    private func setPlaybackSpeed(_ value: Double) {
        if temporaryPlaybackSpeed != nil {
            return
        }
        Signal.interaction("Player.setPlaybackSpeed", parameters: ["fullscreen": fullscreenContext])
        if video?.updateCustomPlaybackSpeed(value) != true {
            defaultPlaybackSpeed = value
        }
        applyPlaybackSpeed()
    }

    @MainActor
    func setCustomSpeedEnabled(_ enabled: Bool) {
        video?.settingsSubscription?.customSpeedSetting = enabled ? unmodifiedPlaybackSpeed : nil
        applyPlaybackSpeed()
    }

    /// Whether the speed follows the channel or a tag instead of the default.
    @MainActor
    var hasSpeedLock: Bool {
        video?.customPlaybackSpeed != nil
    }

    @MainActor
    var canSetSpeedLock: Bool {
        guard let video else { return false }
        return video.subscription != nil || Tag.speedLockTag(for: video) != nil
    }

    /// The single lock beside the speed: locks to the channel, and unlocks whichever lock is in effect.
    @MainActor
    func setSpeedLockEnabled(_ enabled: Bool) {
        let hasChannelLock = video?.settingsSubscription?.customSpeedSetting != nil
        if enabled ? video?.subscription != nil : hasChannelLock {
            setCustomSpeedEnabled(enabled)
        } else {
            setTagSpeedEnabled(enabled)
        }
    }

    @MainActor
    func setTagSpeedEnabled(_ enabled: Bool) {
        guard let video, let tag = Tag.speedLockTag(for: video) else { return }
        tag.playbackSpeed = enabled ? unmodifiedPlaybackSpeed : nil
        applyPlaybackSpeed()
    }

    /// Pushes the effective speed to the engine.
    @MainActor
    func applyPlaybackSpeed() {
        backend.setRate(playbackSpeed)
    }

    @MainActor
    private func handleRotateOnPlay() {
        #if os(iOS)
        let isShort = video?.isYtShort ?? false
        Task {
            if !isShort && UserDefaults.standard.bool(forKey: Const.rotateOnPlay) {
                OrientationManager.changeOrientation(to: .landscapeRight)
            }
        }
        #endif
    }

    @MainActor
    func clearVideoEnded() {
        if videoEnded {
            setVideoEnded(false)
        }
    }

    @MainActor
    var videoIsCloseToEnd: Bool {
        guard let duration = video?.duration,
              let time = currentTime else {
            return false
        }
        let remainingTime = duration - time
        // live streams may have an incorrect duration, remaining time shouldn't be too far off
        return remainingTime <= Const.secondsConsideredCloseToEnd && remainingTime > -10
    }

    @MainActor
    func setVideoEnded(_ value: Bool) {
        Log.player.info("setVideoEnded \(value)")
        if value != videoEnded {
            withAnimation {
                videoEnded = value
            }
        }
    }

    @MainActor
    func setPip(_ value: Bool) {
        guard !value || hasPipSurface else { return }
        if pipEnabled != value {
            pipEnabled = value
        }
        backend.setPip(value)
    }

    /// The user picking an audio track.
    @MainActor
    func setAudioLanguage(_ code: String) {
        reportAudioLanguage(code)
        backend.setAudioLanguage(code)
    }

    @MainActor
    func reportAudioLanguage(_ code: String) {
        if selectedAudioLanguage != code {
            selectedAudioLanguage = code
        }
    }

    /// The user picking a variant, 0 for automatic.
    @MainActor
    func setVideoQuality(_ height: Int) {
        reportVideoQuality(height)
        backend.setVideoQuality(height)
    }

    @MainActor
    func reportVideoQuality(_ height: Int) {
        if selectedVideoQuality != height {
            selectedVideoQuality = height
        }
    }

    /// Writes the setting and has the engine act on it.
    @MainActor
    func setTrimSilence(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: Const.trimSilence)
        // before the reset below: the engine banks what it was still holding
        backend.applyTrimSilence()
        if enabled {
            UserDefaults.standard.set(0.0, forKey: Const.trimSilenceSecondsSaved)
            UserDefaults.standard.set(0.0, forKey: Const.trimSilenceSecondsPlayed)
        }
    }

    /// The player reporting that PiP started or ended without being asked — the system PiP button, or the PiP window
    /// being closed.
    @MainActor
    func reportPip(_ value: Bool) {
        if pipEnabled != value {
            pipEnabled = value
        }
    }

    @MainActor
    func onSleepTimerEnded(_ fadeOutSeconds: Double?) {
        var seconds = currentTime ?? 0
        pause()
        if let fadeOutSeconds = fadeOutSeconds, fadeOutSeconds > seconds {
            seconds -= fadeOutSeconds
        }
        updateElapsedTime(seconds)
    }

    @MainActor
    func secondsUntilSleepTimerEnd(_ end: SleepTimerEnd) -> Int? {
        guard let currentTime else { return nil }
        let endTime = switch end {
        case .chapter: chapterEndTime
        case .video: video?.duration
        }
        guard let endTime else { return nil }
        return Int(((endTime - currentTime) / playbackSpeed).rounded(.up))
    }

    @MainActor
    func handleSleepTimerChapterEnd(from previous: Double?, to time: Double, end: Double) {
        guard let sleepTimer, sleepTimer.endMode == .chapter,
              currentChapter?.isActive == true,
              let previous, previous < end, end <= time,
              time - previous <= Const.elapsedTimeMonitorSeconds * Const.speedMax else { return }
        Log.player.info("sleep timer: end of chapter")
        pause()
        sleepTimer.stopTimer()
    }

    @MainActor
    func videoEndAction() -> VideoEndAction {
        let sleepTimerEnded = sleepTimer?.endMode != nil
        if sleepTimerEnded {
            Log.player.info("sleep timer: end of video")
            sleepTimer?.stopTimer()
        }
        if isRepeating {
            return sleepTimerEnded ? .stop : .restart
        }
        if !sleepTimerEnded && UserDefaults.standard.bool(forKey: Const.continuousPlay) {
            return .continuousPlay
        }
        return .finish
    }

    @MainActor
    func finishVideo() {
        if Const.markWatchedOnEnded.bool ?? true {
            markVideoWatched(showMenu: false)
        } else {
            stopAtVideoEnd()
        }
    }

    @MainActor
    func stopAtVideoEnd() {
        pause()
        setVideoEnded(true)
    }

    @MainActor
    func setAirplayHD(_ value: Bool) {
        Log.player.info("setAirplayHD: \(value)")
        guard airplayHD != value else { return }
        airplayHD = value
        if airplayHDApplies {
            hotReloadPlayer()
        }
    }

    /// The native player AirPlays video by itself; AirPlay HD only changes the web view's user agent.
    @MainActor var airplayHDApplies: Bool {
        !PlayerSwitchManager.shared.nativeIsCurrent
    }

    @MainActor
    func handlePotentialUpdate() {
        guard !isPlaying else {
            return
        }
        let context = DataProvider.mainContext
        loadTopmostVideoFromQueue(modelContext: context)
    }
}

@MainActor
extension PlayerManager {
    /// Audio-only: a square cover, or a 16:9 thumbnail (even for a Short).
    var surfaceAspectRatio: Double {
        if usesArtworkLayout {
            1
        } else if isAudioOnly {
            Const.defaultVideoAspectRatio
        } else {
            videoAspectRatio
        }
    }

    var miniPlayerWidth: CGFloat {
        PlayerView.miniPlayerHeight * surfaceAspectRatio
    }

    /// Whether the current artwork is the episode's own rather than the subscription's: either the episode's
    /// thumbnail or the current chapter's own image.
    var hasEpisodeArtwork: Bool {
        usesArtworkLayout && (video?.thumbnailUrl != nil || currentChapter?.imageUrl != nil)
    }

    /// What the player surface and the lock screen show, in the order they're tried: the current chapter's own image
    /// where the episode gives its chapters one, then the episode's artwork.
    /// YouTube: maxres first (no letterbox), the original as fallback.
    var displayArtworkUrls: [URL] {
        let thumbnail = video?.displayThumbnailUrl
        let maxres = video?.isPodcast == false ? UrlService.getImageUrl(thumbnail, .max) : nil
        return [currentChapter?.imageUrl, maxres == thumbnail ? nil : maxres, thumbnail].compactMap { $0 }
    }
}
