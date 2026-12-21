//
//  PlayerWebViewCoordinator.swift
//  Unwatched
//

import SwiftUI
import WebKit
import OSLog
import UnwatchedShared

class PlayerWebViewCoordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    let parent: PlayerWebView
    /// Whether this coordinator's web view has left the hierarchy.
    private(set) var retired = false
    var zoomWorkaroundActive = false
    var updateTimeCounter: Int = 0
    var statsTimeCounter: Int = 0

    init(_ parent: PlayerWebView) {
        self.parent = parent
    }

    @MainActor
    var isLive: Bool {
        !retired && !PlayerSwitchManager.shared.activeType.playsNatively
    }

    @MainActor
    func retire() {
        retired = true
        // the page can no longer send the matching release
        parent.autoHideVM.setKeepVisible(false, "overlay")
        parent.autoHideVM.setKeepVisible(false, "longTouch")
    }

    @MainActor
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Log.player.info("webViewWebContentProcessDidTerminate")
        guard isLive else {
            parent.backend.discardPage(webView)
            return
        }
        parent.player.isLoading = Date()
        parent.loadWebContent(webView)
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        if message.name == "iosListener", let messageBody = message.body as? String {
            let body = messageBody.split(separator: ";", maxSplits: 1)
            guard let topic = body[safe: 0] else {
                return
            }
            let payload = body[safe: 1]
            let payloadString = payload.map { String($0) }
            if topic != "currentTime" {
                Log.player.info(">\(messageBody)")
            }
            handleJsMessages(String(topic), payloadString)
        }
    }

    @MainActor
    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation,
        withError error: any Error
    ) {
        guard isLive, (error as? URLError)?.code != .cancelled else { return }
        Log.player.error("player page failed to load: \(error)")
        let remainingVideoId = webView.url.flatMap { UrlService.getYoutubeIdFromUrl(url: $0) }
        guard let remainingVideoId, remainingVideoId == parent.player.video?.youtubeId else { return }
        parent.player.isLoading = nil
        parent.player.handleAutoStart(webView.url)
    }

    @MainActor func webView(_ webView: WKWebView, didFinish navigation: WKNavigation) {
        guard isLive else {
            Log.player.info("didFinish: page is no longer the player")
            parent.backend.discardPage(webView)
            return
        }
        // everything below is for this page, so it has to be the one commands reach
        parent.backend.takeOver(webView)
        let uiMode = parent.uiMode
        parent.backend.appliedUIMode = uiMode
        let options = PlayerWebView.initScriptOptions(
            startAt: parent.player.getStartPosition(),
            uiMode: uiMode,
            player: parent.player
        )
        let script = PlayerWebView.initScript(options)
        Log.player.info("InitScriptOptions: \(options)")
        parent.evaluateJavaScript(webView, script)
        withAnimation {
            parent.player.unstarted = true
        }
        parent.player.isLoading = nil
        parent.player.handleAutoStart(webView.url)
        // the switch's own play may have been spent on the web view this page took over from
        parent.backend.ensurePlaying()
    }
}

#if os(iOS) || os(visionOS)
extension PlayerWebViewCoordinator: UIScrollViewDelegate {
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        if scale <= 1 && !zoomWorkaroundActive {
            guard let webView = parent.backend.webView else {
                Log.player.error("scrollViewDidEndZooming: no webView")
                return
            }

            // workaround: zoom is now messed up, requires continuously resetting it
            let script = """
                let previousWidth = window.innerWidth;
                window.addEventListener('resize', (e) => {
                    const change = Math.abs(window.innerWidth - previousWidth);
                    sendMessage("resize change", change);
                    if (change > 100 || change === 0) {
                        // only send if the width changed significantly
                        // (ignore mini player resize, only orientation change which is sometimes 0)
                        sendMessage("resize");
                    }
                    previousWidth = window.innerWidth;
                });
            """
            parent.evaluateJavaScript(webView, script)
            zoomWorkaroundActive = true
        }
    }
}
#endif
