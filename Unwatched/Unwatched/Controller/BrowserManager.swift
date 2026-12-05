//
//  BrowserManager.swift
//  Unwatched
//

import SwiftUI
import WebKit
import UnwatchedShared

@Observable class BrowserManager {
    @MainActor static var shared = BrowserManager()

    var info: SubscriptionInfo?
    var currentUrl: URL?

    @MainActor
    func loadUrl(_ url: URL?) {
        if UrlService.isEqual(currentUrl, url, ignoreHost: true) {
            Log.browser.info("loadUrl: same url, not reloading")
            return
        }
        currentUrl = url
        if let webView, let url {
            let request = URLRequest(url: url)
            webView.load(request)
        }
    }

    var currentBrowerUrl: BrowserUrl? {
        if let currentUrl {
            .url(currentUrl.absoluteString)
        } else {
            nil
        }
    }

    var desktopUserName: String?
    var firstPageLoaded = false
    var isMobileVersion = true
    var isVideoUrl = false

    var hasCheckedInfo = false
    var youtubeLoginLost = false

    @MainActor
    @ObservationIgnored var webView: WKWebView?

    /// Counted, not a bool: a hand-off between browser views makes the new one before dismantling the old.
    @MainActor
    @ObservationIgnored private var attachCount = 0

    @MainActor
    @ObservationIgnored private var releaseTask: Task<Void, Never>?

    @MainActor
    func webViewAttached() {
        attachCount += 1
        releaseTask?.cancel()
        releaseTask = nil
    }

    @MainActor
    func webViewDetached() {
        attachCount = max(0, attachCount - 1)
        #if os(iOS)
        if attachCount == 0 { WebTextEditing.endEditing() }
        #endif
    }

    /// Delayed so jumping straight back into the browser keeps the loaded page. A pending release is
    /// left alone rather than pushed back, so skipping through videos still gets there.
    @MainActor
    func releaseWebViewSoon() {
        guard releaseTask == nil else { return }
        releaseTask = Task {
            try? await Task.sleep(for: .seconds(20))
            releaseTask = nil
            guard !Task.isCancelled else { return }
            releaseWebView()
        }
    }

    /// Drops the cached web view so WebKit can tear down its content process. The login lives in the
    /// shared cookie store and `currentUrl` restores the page, so only history/scroll are lost.
    @MainActor
    func releaseWebView() {
        guard attachCount == 0, let webView else { return }
        Log.browser.info("releaseWebView")
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: "iosListener")
        #if os(macOS)
        controller.removeScriptMessageHandler(forName: "contextMenuListener")
        #endif
        self.webView = nil
        firstPageLoaded = false
    }

    var channelTextRepresentation: String? {
        if info?.playlistId != nil {
            return "Playlist\(info?.title != nil ? " (\(info?.title ?? ""))" : "")"
        }
        if let name = info?.title ?? info?.userName {
            return name
        }
        if hasCheckedInfo {
            return info?.channelId ?? info?.rssFeed
        }
        return nil
    }

    /// Reports which Google cookies the web view's store actually holds. Names only, no values.
    @MainActor
    func logYoutubeCookies(_ context: String) async {
        let cookies = await withCheckedContinuation { (continuation: CheckedContinuation<[HTTPCookie], Never>) in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        let names = cookies
            .filter { $0.isGoogleDomain || $0.isYoutubeCdnDomain }
            .map { "\($0.name)@\($0.domain)" }
            .sorted()
        Log.browser.info("youtube cookies (\(context)): \(names.joined(separator: " "))")
    }

    @MainActor
    func isLoggedIntoYoutube() async -> Bool {
        let cookies = await withCheckedContinuation { (continuation: CheckedContinuation<[HTTPCookie], Never>) in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { continuation.resume(returning: $0) }
        }
        return cookies.contains { $0.name == "LOGIN_INFO" && $0.domain.contains("youtube.com") }
    }

    @MainActor
    func checkYoutubeLogin(afterBrowsing: Bool = false) async {
        let isLoggedIn = await isLoggedIntoYoutube()
        if isLoggedIn {
            UserDefaults.standard.set(true, forKey: Const.wasLoggedIntoYoutube)
        } else if afterBrowsing && !youtubeLoginLost {
            // logged out in the browser on purpose
            UserDefaults.standard.set(false, forKey: Const.wasLoggedIntoYoutube)
        }
        youtubeLoginLost = !isLoggedIn && UserDefaults.standard.bool(forKey: Const.wasLoggedIntoYoutube)
    }

    @MainActor
    func dismissYoutubeLoginLost() {
        UserDefaults.standard.set(false, forKey: Const.wasLoggedIntoYoutube)
        youtubeLoginLost = false
    }

    func setFoundInfo(_ info: SubscriptionInfo) {
        self.info = info
    }

    func clearInfo() {
        self.info = nil
        self.desktopUserName = nil
        self.hasCheckedInfo = false
    }

    @MainActor
    func reload() {
        guard let webView else { return }
        if webView.url == nil, let currentUrl {
            webView.load(URLRequest(url: currentUrl))
        } else {
            webView.reload()
        }
    }

    @MainActor
    func reloadIfShowing(youtubeId: String) {
        guard let webView, let url = webView.url,
              UrlService.getYoutubeIdFromUrl(url: url) == youtubeId else { return }
        webView.reload()
    }

    @MainActor
    func stopPlayback() {
        guard let webView else {
            return
        }
        webView.pauseAllMediaPlayback()
    }

    @MainActor
    func getCurrentTime() async -> Double? {
        guard let webView else {
            return nil
        }

        return await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(getCurrentTimeScript()) { (result, error) in
                var currentTimeResult: Double?
                if let error {
                    Log.browser.error("JavaScript evaluation error: \(error)")
                } else if let currentTime = result as? Double {
                    Log.browser.info("Current time: \(currentTime)")
                    currentTimeResult = currentTime
                } else {
                    Log.browser.warning("Could not get current time from video")
                }
                continuation.resume(returning: currentTimeResult)
            }
        }
    }

    func getCurrentTimeScript() -> String {
        """
        (function() {
            const video = document.querySelector('video');
            if (video) {
                return video.currentTime;
            } else {
                return null;
            }
        })();
        """
    }
}
