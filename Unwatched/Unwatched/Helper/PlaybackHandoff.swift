//
//  PlaybackHandoff.swift
//  Unwatched
//

import SwiftUI
import OSLog
import Synchronization
import UnwatchedShared

@MainActor
final class PlaybackHandoff: NSObject {
    static let shared = PlaybackHandoff()
    static let activityType = "com.pentlandFirth.Unwatched.playback"

    private enum Key {
        static let youtubeId = "youtubeId"
        static let time = "time"
    }

    private struct Offer: Sendable {
        let youtubeId: String
        let link: URL?
        let time: Double
        let date: Date
        let rate: Double

        func time(at now: Date) -> Double {
            time + max(0, now.timeIntervalSince(date)) * rate
        }

        func link(at time: Double) -> URL? {
            guard let link, time.isFinite, time >= 0 else { return link }
            let separator = link.query == nil ? "?" : "&"
            return URL(string: link.absoluteString + "\(separator)\(ShareMarkers.startKey)=\(Int(time))")
        }
    }

    private static let rearmDelay: Duration = .seconds(5)

    private var activity: NSUserActivity?
    private var link: URL?
    nonisolated private let offer = Mutex<Offer?>(nil)

    func update(_ player: PlayerManager, time: Double? = nil) {
        guard let video = player.video else {
            end()
            return
        }
        let activity = currentActivity(for: video)
        let time = time ?? player.precisePosition?() ?? player.currentTime ?? video.elapsedSeconds ?? 0
        let rate = player.isPlaying ? player.playbackSpeed : 0
        offer.withLock {
            $0 = Offer(youtubeId: video.youtubeId, link: link, time: time, date: .now, rate: rate)
        }
        activity.needsSave = true
    }

    func becomeCurrent() {
        activity?.becomeCurrent()
    }

    private func currentActivity(for video: Video) -> NSUserActivity {
        if let activity, offer.withLock({ $0?.youtubeId }) == video.youtubeId {
            return activity
        }
        end()
        let activity = NSUserActivity(activityType: Self.activityType)
        activity.title = video.title
        activity.requiredUserInfoKeys = [Key.youtubeId, Key.time]
        activity.addUserInfoEntries(from: [Key.youtubeId: video.youtubeId])
        activity.delegate = self
        activity.becomeCurrent()
        self.activity = activity
        link = UrlService.getAppUrl(video).flatMap(URL.init(string:))
        Log.player.info("handoff: offering \(video.youtubeId)")
        return activity
    }

    private func end() {
        activity?.invalidate()
        activity = nil
        link = nil
        offer.withLock { $0 = nil }
    }

    private func rearm(_ youtubeId: String) {
        Task {
            try? await Task.sleep(for: Self.rearmDelay)
            guard let activity, offer.withLock({ $0?.youtubeId }) == youtubeId, PlayerManager.shared.isPlaying else {
                return
            }
            activity.needsSave = true
        }
    }

    static func `continue`(_ activity: NSUserActivity, player: PlayerManager, navManager: NavigationManager) {
        let info = activity.userInfo
        let youtubeId = info?[Key.youtubeId] as? String
        let time = info?[Key.time] as? Double
        Log.player.info("handoff: continuing \(youtubeId ?? "-") at \(time ?? -1)")

        if let youtubeId, let video = player.video, video.youtubeId == youtubeId {
            if let time {
                player.seek(to: time)
            }
            player.playVideo(video)
            navManager.handlePlay()
            Signal.playbackStarted("handoff")
            return
        }
        guard let url = activity.webpageURL.flatMap(AppLink.target) else {
            Log.player.error("handoff: no link in activity")
            return
        }
        NotificationCenter.default.post(
            name: .watchInUnwatched,
            object: nil,
            userInfo: ["youtubeUrl": url, "source": "handoff"]
        )
    }
}

extension PlaybackHandoff: NSUserActivityDelegate {
    nonisolated func userActivityWillSave(_ userActivity: NSUserActivity) {
        guard let offer = offer.withLock({ $0 }),
              userActivity.userInfo?[Key.youtubeId] as? String == offer.youtubeId else { return }
        let live: Double? = Thread.isMainThread
            ? MainActor.assumeIsolated {
                let player = PlayerManager.shared
                return player.video?.youtubeId == offer.youtubeId ? player.precisePosition?() : nil
            }
            : nil
        let time = live ?? offer.time(at: .now)
        Log.player.debug("handoff: saving \(offer.youtubeId) at \(time)")
        userActivity.addUserInfoEntries(from: [Key.time: time])
        userActivity.webpageURL = offer.link(at: time)
        if offer.rate > 0 {
            Task { @MainActor in self.rearm(offer.youtubeId) }
        }
    }

    nonisolated func userActivityWasContinued(_ userActivity: NSUserActivity) {
        let youtubeId = userActivity.userInfo?[Key.youtubeId] as? String
        Task { @MainActor in
            let player = PlayerManager.shared
            guard player.isPlaying, player.video?.youtubeId == youtubeId else { return }
            Log.player.info("handoff: continued elsewhere, pausing")
            player.pause()
        }
    }
}

struct PlaybackHandoffModifier: ViewModifier {
    @Environment(PlayerManager.self) var player
    @Environment(NavigationManager.self) var navManager
    @Environment(\.scenePhase) var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: player.video?.youtubeId, initial: true) {
                PlaybackHandoff.shared.update(player)
            }
            .onChange(of: player.isPlaying) {
                PlaybackHandoff.shared.update(player)
            }
            .onChange(of: player.playbackSpeed) {
                PlaybackHandoff.shared.update(player)
            }
            .onChange(of: scenePhase) {
                if scenePhase == .active {
                    PlaybackHandoff.shared.becomeCurrent()
                }
            }
            .onContinueUserActivity(PlaybackHandoff.activityType) { activity in
                PlaybackHandoff.continue(activity, player: player, navManager: navManager)
            }
    }
}

extension View {
    func playbackHandoff() -> some View {
        modifier(PlaybackHandoffModifier())
    }
}
