//
//  WebPlayerBackend+Start.swift
//  Unwatched
//

import OSLog
import SwiftUI
import UnwatchedShared
import WebKit

extension WebPlayerBackend {
    private static let playAttempts = 4
    private static let loadingRounds = 8
    private static let roundsBeforeDirectPlay = 2
    private static let stallPollDelay: Double = 1
    /// WebKit drops a pause that is taken back right away.
    private static let nudgeDelay: Double = 0.3
    private static let keptPageDelay: Double = 0.3

    @MainActor
    private var player: PlayerManager { .shared }

    @MainActor
    func startPlayback(on webView: WKWebView) async {
        let startsByClick = player.embeddingDisabled
        var clickCanToggle = false
        let pageHasPlayed = player.unstarted ? await PlayerWebView.evaluateHasPlayed(webView) : true
        var neverPlayed = !pageHasPlayed
        if neverPlayed {
            await PlayerWebView.awaitViewport(webView)
            if startsByClick { clickCanToggle = await PlayerWebView.evaluateIsUnstartedMode(webView) }
        }
        var attempts = 0
        var waits = 0
        while true {
            guard !Task.isCancelled, stillWants(true, on: webView) else { return }
            if neverPlayed, attempts + waits >= Self.roundsBeforeDirectPlay,
               await PlayerWebView.evaluateIsPausedWithMedia(webView) {
                Log.player.info("PLAY: media is loaded but the start did nothing, playing directly")
                neverPlayed = false
                attempts = 0
                guard !Task.isCancelled, stillWants(true, on: webView) else { return }
            }
            var startTook = false
            if clickCanToggle, neverPlayed, attempts > 0 {
                startTook = await PlayerWebView.evaluateStartTook(webView)
                guard !Task.isCancelled, stillWants(true, on: webView) else { return }
            }
            if startTook {
                guard waits < Self.loadingRounds else { break }
                waits += 1
                Log.player.info("PLAY: the start took, waiting for the page")
            } else {
                let repeatsWhileLoading = neverPlayed && !startsByClick
                guard attempts <= Self.playAttempts + (repeatsWhileLoading ? Self.loadingRounds : 0) else { break }
                Log.player.info(attempts == 0 ? "PLAY" : "PLAY: not playing yet, attempt \(attempts + 1)")
                PlayerWebView.evaluateJavaScript(
                    webView,
                    attempts == 0
                        ? PlayerWebView.playScript(unstarted: neverPlayed)
                        : PlayerWebView.retryPlayScript(unstarted: neverPlayed)
                )
                attempts += 1
            }
            try? await Task.sleep(for: .seconds(Self.retryDelay))
            guard !Task.isCancelled, stillWants(true, on: webView) else { return }
            guard await PlayerWebView.evaluateIsNotPlaying(webView) else { return }
        }
        Log.player.warning("PLAY: page never started")
        player.reportPaused()
    }

    /// The retry stops the moment the user changes their mind, or the page it was aimed at is gone.
    @MainActor
    func stillWants(_ playing: Bool, on webView: WKWebView) -> Bool {
        player.isPlaying == playing && self.webView === webView && player.isLoading == nil
    }

    @MainActor
    func watchStart(_ webView: WKWebView) async {
        stalledStart.beginStart()
        if await reloadIfStalled(webView) {
            await recoverIfFrozen(webView)
        }
    }

    /// - Returns: whether media arrived
    @MainActor
    private func reloadIfStalled(_ webView: WKWebView) async -> Bool {
        while true {
            try? await Task.sleep(for: .seconds(Self.stallPollDelay))
            let isStalled = await PlayerWebView.evaluateIsStalled(webView)
            guard isStarting(webView) else { return false }
            switch stalledStart.poll(isStalled: isStalled, isOffline: NetworkCost.isOffline) {
            case .wait: continue
            case .started: return true
            case .giveUp:
                Log.player.warning("PLAY: still no media after a reload")
                handOffAirPlay(from: webView)
                return false
            case .reload:
                Log.player.warning("PLAY: no media arrived, reloading the page")
                reloadPage()
                return false
            }
        }
    }

    @MainActor
    private func recoverIfFrozen(_ webView: WKWebView) async {
        while true {
            let position = await PlayerWebView.evaluateUnbufferedPosition(webView)
            guard isStarting(webView) else { return }
            switch stalledStart.pollProgress(position: position) {
            case .wait: break
            case .done: return
            case .giveUp:
                Log.player.warning("PLAY: still frozen after a reload")
                if handOffAirPlay(from: webView) { return }
                let isPaused = await PlayerWebView.evaluateIsNotPlaying(webView)
                if isPaused, isStarting(webView) { player.reportPaused() }
                return
            case .nudge:
                Log.player.warning("PLAY: playing but frozen, pausing and playing again")
                PlayerWebView.evaluateJavaScript(webView, PlayerWebView.nudgePauseScript)
                try? await Task.sleep(for: .seconds(Self.nudgeDelay))
                guard isStarting(webView) else { return }
                PlayerWebView.evaluateJavaScript(webView, PlayerWebView.nudgePlayScript)
            case .reload:
                Log.player.warning("PLAY: still frozen, reloading the page")
                reloadPage()
                return
            }
            try? await Task.sleep(for: .seconds(Self.stallPollDelay))
        }
    }

    @MainActor
    @discardableResult
    private func handOffAirPlay(from webView: WKWebView) -> Bool {
        #if os(iOS)
        PlayerWebView.isPreparedForAirPlay(webView) && player.standInWithNativePlayer(evenIfBlocked: true)
        #else
        false
        #endif
    }

    @MainActor
    private func isStarting(_ webView: WKWebView) -> Bool {
        !Task.isCancelled && stillWants(true, on: webView) && (player.backend as AnyObject) === self
    }

    @MainActor
    private func reloadPage() {
        player.handleHotSwap()
        loadedVideoId = nil
        appliedChaptersHash = nil
        cueVideo()
    }

    /// Going back to a video can bring back its page, which doesn't load again.
    @MainActor
    func resumeKeptPage(_ webView: WKWebView) {
        guard player.videoSource != nil, !player.isPlaying, !webView.isLoading else { return }
        Log.player.info("web player: page already has the video")
        player.isLoading = nil
        PlayerWebView.evaluateJavaScript(webView, PlayerWebView.resumePageScript(player.getStartPosition()))
        setRate(player.playbackSpeed)
        setChapterMarkers(force: true)

        keptPageTask?.cancel()
        keptPageTask = Task { [weak self] in
            // a new page may be about to replace this one
            try? await Task.sleep(for: .seconds(Self.keptPageDelay))
            guard !Task.isCancelled, let self,
                  webView === self.webView, webView.window != nil, !webView.isLoading,
                  (player.backend as AnyObject) === self else { return }
            player.handleAutoStart(webView.url)
        }
    }

    /// A page that loaded or died while another player was up has to load again.
    @MainActor
    func discardPage(_ view: WKWebView) {
        guard webView === view else { return }
        loadedVideoId = nil
    }
}
