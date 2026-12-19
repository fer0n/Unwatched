//
//  WebPlayerBackend+Wake.swift
//  Unwatched
//

#if os(macOS)
import AppKit
import OSLog
import UnwatchedShared

extension WebPlayerBackend {
    // Workaround: WebKit resumes YouTube's stale "playing" media session on wake
    @MainActor
    func blockResumeOnWake() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let backend = WebPlayerBackend.shared
                backend.unblockTask?.cancel()
                backend.setMediaSessionPlayBlocked(true)
            }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let backend = WebPlayerBackend.shared
                backend.unblockTask = Task {
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                    backend.setMediaSessionPlayBlocked(false)
                }
            }
        }
    }

    @MainActor
    private func setMediaSessionPlayBlocked(_ blocked: Bool) {
        guard let webView else { return }
        Log.player.info("setMediaSessionPlayBlocked: \(blocked)")
        PlayerWebView.evaluateJavaScript(webView, "blockMediaSessionPlay = \(blocked);")
    }
}
#endif
