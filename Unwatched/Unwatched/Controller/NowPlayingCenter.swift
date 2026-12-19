//
//  NowPlayingCenter.swift
//  Unwatched
//

import MediaPlayer
import OSLog
import UnwatchedShared

/// A player as the system sees it: what it shows of the video and where the commands it sends land.
@MainActor
protocol NowPlayingSource: AnyObject {
    /// The elapsed time the system is given when the caller has none at hand.
    var nowPlayingElapsed: Double { get }
    /// Where a skip from outside the app starts from.
    var nowPlayingPlayhead: Double { get }
    /// The rate the video plays at while it plays.
    var nowPlayingSpeed: Double { get }
    /// A seek from outside the app (lock screen, Control Center), in the timeline the system is given.
    func remoteSeek(to time: Double)
}

/// What the system shows of the playing video (Control Center, lock screen, CarPlay, a watch) and
/// the commands it sends back (headphones, Siri, media keys), for whichever player plays it: the
/// native player and, on visionOS, the 3D one.
@MainActor
final class NowPlayingCenter {
    static let shared = NowPlayingCenter()

    private weak var source: (any NowPlayingSource)?
    private var commandsSetUp = false
    private var artworkImage: PlatformImage?
    /// What `artworkImage` was loaded for, so a chapter change only refetches on a real change.
    private var fetchedArtworkUrls: [URL] = []

    var isCarPlayActive = false {
        didSet {
            if let source {
                update(for: source)
            }
        }
    }

    private var player: PlayerManager { PlayerManager.shared }

    private init() {}

    /// `source` plays the current video from now on: the commands go to it and the info is its.
    /// Call it with the audio session configured: a non-playback session gets both ignored.
    func activate(_ source: any NowPlayingSource) {
        self.source = source
        setUpCommandsIfNeeded()
        artworkImage = nil
        fetchedArtworkUrls = []
        if player.video != nil {
            update(for: source)
            fetchArtwork()
        }
    }

    /// Only the active source clears it: on a switch, the incoming player may have activated before
    /// the outgoing one lets go.
    func deactivate(_ source: any NowPlayingSource) {
        guard self.source === source else { return }
        self.source = nil
        tearDownCommands()
    }

    // MARK: - Remote Commands

    private func setUpCommandsIfNeeded() {
        guard !commandsSetUp else { return }
        commandsSetUp = true

        let thePlayer = player
        let center = MPRemoteCommandCenter.shared()

        func addPlaybackTarget(_ command: MPRemoteCommand, _ name: String, _ action: @escaping @MainActor () -> Void) {
            command.isEnabled = true
            command.addTarget { _ in
                Task { @MainActor in
                    Log.player.info("[NowPlaying] remote \(name), isPlaying: \(thePlayer.isPlaying)")
                    action()
                }
                return .success
            }
        }
        addPlaybackTarget(center.playCommand, "play") { thePlayer.play() }
        addPlaybackTarget(center.pauseCommand, "pause") { thePlayer.pause() }
        addPlaybackTarget(center.togglePlayPauseCommand, "toggle") {
            thePlayer.isPlaying ? thePlayer.pause() : thePlayer.play()
        }

        let rateCommand = center.changePlaybackRateCommand
        rateCommand.isEnabled = true
        rateCommand.supportedPlaybackRates = SpeedHelper.remoteSelectable.map { NSNumber(value: $0) }
        rateCommand.addTarget { event in
            guard let rate = (event as? MPChangePlaybackRateCommandEvent)?.playbackRate else {
                return .commandFailed
            }
            Task { @MainActor in thePlayer.playbackSpeed = SpeedHelper.nearestSpeed(to: Double(rate)) ?? Double(rate) }
            return .success
        }

        setUpSeekCommands(center)
    }

    /// Skips and seeks land in the active source, which knows its own timeline.
    private func setUpSeekCommands(_ center: MPRemoteCommandCenter) {
        let thePlayer = player

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: thePlayer.userSeekSeconds)]
        center.skipForwardCommand.addTarget { event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? thePlayer.userSeekSeconds
            Task { @MainActor in NowPlayingCenter.shared.skip(by: interval) }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: thePlayer.userSeekSeconds)]
        center.skipBackwardCommand.addTarget { event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? thePlayer.userSeekSeconds
            Task { @MainActor in NowPlayingCenter.shared.skip(by: -interval) }
            return .success
        }

        // Headphone inline remotes and AirPods send next/previous track, not skip.
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { _ in
            Task { @MainActor in NowPlayingCenter.shared.skip(by: thePlayer.userSeekSeconds) }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { _ in
            Task { @MainActor in NowPlayingCenter.shared.skip(by: -thePlayer.userSeekSeconds) }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { event in
            guard let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else {
                return .commandFailed
            }
            Task { @MainActor in NowPlayingCenter.shared.source?.remoteSeek(to: position) }
            return .success
        }
    }

    /// A skip covers the same ground from outside the app as it does in it, in the source's timeline.
    private func skip(by interval: Double) {
        guard let source else { return }
        source.remoteSeek(to: max(0, source.nowPlayingPlayhead + interval))
    }

    private func tearDownCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.skipForwardCommand.removeTarget(nil)
        center.skipBackwardCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.removeTarget(nil)
        center.changePlaybackRateCommand.removeTarget(nil)
        commandsSetUp = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Now Playing Info

    /// Only the active source's: a player that's no longer current mustn't write over the one
    /// that is.
    func update(for source: any NowPlayingSource, elapsed elapsedOverride: Double? = nil) {
        guard self.source === source else { return }
        guard let video = player.video else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        let raw = elapsedOverride ?? source.nowPlayingElapsed
        let elapsed = (raw.isNaN || raw.isInfinite) ? 0.0 : raw
        let speed = source.nowPlayingSpeed
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: video.title,
            MPNowPlayingInfoPropertyPlaybackRate: player.isPlaying ? speed : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue
        ]

        if let duration = video.duration, duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        // CarPlay's album/artist button sits on the album line
        if isCarPlayActive {
            info[MPMediaItemPropertyAlbumTitle] = Self.chapterSubtitle(player) ?? video.sourceName
        } else if let chapter = Self.chapterSubtitle(player) {
            info[MPMediaItemPropertyArtist] = chapter
            info[MPMediaItemPropertyAlbumTitle] = video.sourceName
        } else {
            info[MPMediaItemPropertyArtist] = video.sourceName
        }
        if let artwork = artworkImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: artwork.size) { _ in artwork }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private static func chapterSubtitle(_ player: PlayerManager) -> String? {
        guard let current = player.currentChapter else {
            return nil
        }
        let active = player.video?.orderedChapterData.filter(\.isActive) ?? []
        let position = active.firstIndex { $0.startTime == current.startTime }
            .map { "\($0 + 1)/\(active.count)" }
        return [position, current.titleText].compactMap { $0 }.joined(separator: " · ")
    }

    func handleChapterChanged(for source: any NowPlayingSource) {
        guard self.source === source else { return }
        update(for: source)
        fetchArtwork()
    }

    /// The lock screen shows what the player shows, chapter artwork included, so this re-runs whenever
    /// `PlayerManager.displayArtworkUrl` changes rather than once per video.
    private func fetchArtwork() {
        let urls = player.displayArtworkUrls.compactMap { $0 }
        guard urls != fetchedArtworkUrls else { return }
        fetchedArtworkUrls = urls
        guard !urls.isEmpty else {
            artworkImage = nil
            if let source { update(for: source) }
            return
        }
        // Prefer maxresdefault (1280×720, 16:9) to avoid the black letterbox bars that appear in hqdefault (480×360,
        // 4:3).
        var seen = Set<URL>()
        let candidates = urls
            .flatMap { [UrlService.getImageUrl($0, .max), $0] }
            .compactMap { $0 }
            .filter { seen.insert($0).inserted }
        Task {
            for url in candidates {
                guard let data = await ImageService.imageData(for: url),
                      let image = PlatformImage(data: data) else { continue }
                guard player.displayArtworkUrls.compactMap({ $0 }) == urls else { return }
                artworkImage = image
                if let source { update(for: source) }
                return
            }
        }
    }

    /// Updates only the elapsed time in the existing now playing info dict.
    /// Used from remote command handlers (non-isolated) to avoid a full rebuild.
    nonisolated static func patchElapsedTime(_ elapsed: Double) {
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
