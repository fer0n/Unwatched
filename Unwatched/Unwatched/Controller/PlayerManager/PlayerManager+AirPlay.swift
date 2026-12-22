//
//  PlayerManager+AirPlay.swift
//  Unwatched
//

#if os(iOS)
import UnwatchedShared

extension PlayerManager {
    @MainActor private static var airPlayReloadTask: Task<Void, Never>?

    @MainActor
    func reloadWebPlayerIfRouteChanged() {
        guard Self.airPlayReloadTask == nil else { return }
        // iOS pauses the page once AirPlay connects
        let wasPlaying = isPlaying
        Self.airPlayReloadTask = Task { @MainActor in
            defer { Self.airPlayReloadTask = nil }
            // connecting briefly drops the route
            try? await Task.sleep(for: .seconds(1))
            let isAirPlaying = AirPlayRoute.isActive
            guard !BackgroundMonitor.inBackground,
                  video != nil,
                  !PlayerSwitchManager.shared.nativeIsCurrent,
                  let webView = WebPlayerBackend.shared.webView,
                  PlayerWebView.isPreparedForAirPlay(webView) != isAirPlaying else { return }
            Log.player.info("AirPlay: reloading the web player, AirPlay: \(isAirPlaying)")
            hotReloadPlayer()
            if wasPlaying && isAirPlaying {
                previousIsPlaying = true
            }
        }
    }
}
#endif
