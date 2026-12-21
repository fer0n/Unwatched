//
//  DeadMediaHosts.swift
//  Unwatched
//

import WebKit
import OSLog
import UnwatchedShared

/// Blocks unreachable media servers for a day, so YouTube moves on at once instead of after ~5.4s.
@MainActor @Observable
final class DeadMediaHosts {
    static let shared = DeadMediaHosts()

    private static let defaultsKey = "deadMediaHosts"
    private static let ruleListId = "deadMediaHosts"

    static var isEnabled: Bool { Const.blockDeadMediaHosts.bool ?? false }

    /// Reports a server unanswered for 3s once another one answers in its place.
    static let watchScript = """
        (function() {
            const originalFetch = window.fetch;
            if (!originalFetch) { return; }
            const unansweredAfter = 3000;
            const waiting = new Set();
            const reported = new Set();
            const report = (topic, host) => {
                try { window.webkit.messageHandlers.iosListener.postMessage(topic + ";" + host); } catch (e) {}
            };
            const mediaHost = (input) => {
                try {
                    const url = new URL(input instanceof Request ? input.url : String(input), location.href);
                    if (url.hostname.endsWith('.googlevideo.com') && url.pathname === '/videoplayback') {
                        return url.hostname;
                    }
                } catch (e) {}
                return null;
            };
            window.fetch = function(input) {
                const result = originalFetch.apply(this, arguments);
                const host = mediaHost(input);
                if (!host) { return result; }
                const request = { host, since: Date.now() };
                waiting.add(request);
                result.then(() => {
                    waiting.delete(request);
                    if (reported.delete(host)) { report("mediaHostAlive", host); }
                    const now = Date.now();
                    for (const other of waiting) {
                        if (other.host === host) {
                            waiting.delete(other);
                            continue;
                        }
                        if (now - other.since < unansweredAfter) { continue; }
                        if (!reported.has(other.host)) {
                            reported.add(other.host);
                            report("mediaHostDead", other.host);
                        }
                        waiting.delete(other);
                    }
                }, () => {
                    // given up on without an answer: still counts until another server answers
                    if (Date.now() - request.since < unansweredAfter) { waiting.delete(request); }
                });
                return result;
            };
        })();
        """

    private(set) var list: DeadMediaHostList
    @ObservationIgnored private var ruleList: WKContentRuleList?
    @ObservationIgnored private var compileTask: Task<Void, Never>?
    @ObservationIgnored private let webViews = NSHashTable<WKWebView>.weakObjects()

    private init() {
        let stored = UserDefaults.standard.dictionary(forKey: Self.defaultsKey) as? [String: Date] ?? [:]
        list = DeadMediaHostList(markedAt: stored)
        update()
    }

    func attach(to webView: WKWebView) {
        if list.prune() { update() }
        webViews.add(webView)
        if let ruleList {
            webView.configuration.userContentController.add(ruleList)
        }
    }

    private enum Report: String {
        case dead = "mediaHostDead"
        case alive = "mediaHostAlive"
    }

    /// - Returns: whether the message was a media server report.
    func handleMessage(_ topic: String, _ payload: String?) -> Bool {
        guard let report = Report(rawValue: topic) else { return false }
        guard Self.isEnabled, let host = payload else { return true }
        switch report {
        case .dead:
            guard list.markDead(host) else { return true }
            Log.player.notice("media server didn't answer, blocking it for a day: \(host)")
            StartTimeTally.noteDeadHost()
        case .alive:
            guard list.markAlive(host) else { return true }
            Log.player.notice("blocked media server answered after all, unblocking it: \(host)")
        }
        update()
        return true
    }

    func clear() {
        list = DeadMediaHostList()
        update()
    }

    func update() {
        _ = list.prune()
        UserDefaults.standard.set(list.markedAt, forKey: Self.defaultsKey)
        compileTask?.cancel()
        guard Self.isEnabled, let json = list.ruleListJSON else {
            install(nil)
            return
        }
        compileTask = Task { [weak self] in
            do {
                let compiled = try await WKContentRuleListStore.default()
                    .compileContentRuleList(forIdentifier: Self.ruleListId, encodedContentRuleList: json)
                guard !Task.isCancelled else { return }
                self?.install(compiled)
            } catch {
                Log.player.error("media server block list didn't compile: \(error)")
            }
        }
    }

    private func install(_ newList: WKContentRuleList?) {
        for webView in webViews.allObjects {
            let controller = webView.configuration.userContentController
            if let ruleList {
                controller.remove(ruleList)
            }
            if let newList {
                controller.add(newList)
            }
        }
        ruleList = newList
    }
}
