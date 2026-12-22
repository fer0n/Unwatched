//
//  WebPlayerScriptTests.swift
//  UnwatchedUITests
//

import WebKit
import XCTest

@MainActor
final class WebPlayerScriptTests: XCTestCase {
    private final class Recorder: NSObject, WKScriptMessageHandler {
        var messages: [String] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            if let body = message.body as? String {
                messages.append(body)
            }
        }
    }

    private let recorder = Recorder()
    private var webView: WKWebView!

    private func loadPage(blockOverlay: Bool = false) async throws {
        let config = WKWebViewConfiguration()
        config.userContentController.add(recorder, name: "iosListener")
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 450), configuration: config)
        webView.loadHTMLString("<body><video></video></body>", baseURL: nil)
        while webView.isLoading {
            try await Task.sleep(for: .milliseconds(10))
        }
        let options = PlayerWebView.InitScriptOptions(
            playbackSpeed: 1.5,
            startAt: 0,
            requiresFetchingVideoData: false,
            autoCaptionsOnSeekBack: false,
            isNonEmbedding: true,
            hijackFullscreenButton: false,
            blockResumeOnWake: false,
            fullscreenTitle: "",
            enableLogging: false,
            originalAudio: false,
            playbackId: "",
            seekSeconds: 10,
            migrateCaptionsOff: false,
            uiMode: .init(blockOverlay: blockOverlay, minimalPlayerUI: false, clickTogglesPlay: false)
        )
        try await run(PlayerWebView.initScript(options))
        try await run("""
        class FakeTouch extends Event {
            constructor(type, { touches, changedTouches }) {
                super(type, { bubbles: true, cancelable: true });
                Object.assign(this, { touches, changedTouches });
            }
        }
        const point = (x, y) => ({ clientX: x, clientY: y });
        const center = point(innerWidth / 2, innerHeight / 2);
        const left = point(20, 20);
        const right = point(innerWidth - 20, 20);
        const fire = (type, touches, changedTouches = touches) =>
            document.querySelector('video').dispatchEvent(new FakeTouch(type, { touches, changedTouches }));
        """)
        try await settle()
        recorder.messages.removeAll()
    }

    private func run(_ script: String) async throws {
        _ = try await webView.evaluateJavaScript(script + "\nundefined;")
    }

    private func settle(_ milliseconds: Int = 150) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }

    private func messages(_ topics: String...) -> [String] {
        recorder.messages.filter { message in topics.contains { message.hasPrefix($0) } }
    }

    private func gestureMessages() -> [String] {
        messages("longTouch", "swipe", "centerTouch")
    }

    func testOwnRateChangesAreNotReported() async throws {
        for blockOverlay in [false, true] {
            try await loadPage(blockOverlay: blockOverlay)
            try await run(PlayerWebView.setPlaybackRateScript(1))
            try await settle()
            try await run(PlayerWebView.setPlaybackRateScript(1.5))
            try await settle()
            XCTAssertEqual(messages("playbackRate"), [])
        }
    }

    func testRateChangedInYouTubeMenuIsReported() async throws {
        try await loadPage()
        try await run("video.playbackRate = 1.25;")
        try await settle()
        XCTAssertEqual(messages("playbackRate"), ["playbackRate;1.25"])
    }

    func testLongPress() async throws {
        try await loadPage()
        try await run("fire('touchstart', [left]);")
        try await settle(500)
        try await run("fire('touchend', [], [left]);")
        try await settle()
        XCTAssertEqual(gestureMessages().map { $0.prefix(12) }, ["longTouch;le", "longTouchEnd"])
    }

    func testSecondFingerEndsLongPressOnce() async throws {
        try await loadPage()
        try await run("fire('touchstart', [left]);")
        try await settle(500)
        try await run("""
        fire('touchstart', [left, right], [right]);
        fire('touchend', [left], [right]);
        fire('touchend', [], [left]);
        """)
        try await settle(500)
        XCTAssertEqual(gestureMessages().map { $0.prefix(12) }, ["longTouch;le", "longTouchEnd"])
    }

    func testPinchStartingInCenterDoesNotTogglePlay() async throws {
        for end in ["touchend", "touchcancel"] {
            try await loadPage()
            try await run("""
            fire('touchstart', [center]);
            fire('touchstart', [center, right], [right]);
            fire('\(end)', [center], [right]);
            fire('\(end)', [], [center]);
            """)
            try await settle(500)
            XCTAssertEqual(gestureMessages(), [], end)
        }
    }

    func testPinchIsNotPassedOnAsTap() async throws {
        try await loadPage()
        try await run("""
        var passedOn = 0;
        document.querySelector('video').addEventListener('touchstart', () => passedOn++);
        fire('touchstart', [left, right]);
        fire('touchend', [left], [right]);
        fire('touchend', [], [left]);
        """)
        try await settle()
        let passedOn = try await webView.evaluateJavaScript("passedOn") as? Int
        XCTAssertEqual(passedOn, 0)
    }

    func testPinchAfterMovingFirstFingerIsNoSwipe() async throws {
        try await loadPage()
        try await run("""
        fire('touchstart', [left]);
        fire('touchmove', [point(20, 60)]);
        fire('touchstart', [point(20, 60), right], [right]);
        fire('touchend', [point(20, 200)], [right]);
        fire('touchend', [], [point(20, 200)]);
        """)
        try await settle(500)
        XCTAssertEqual(gestureMessages(), [])
    }

    func testSwipeRightAfterPinch() async throws {
        try await loadPage()
        try await run("""
        fire('touchstart', [left, right]);
        fire('touchend', [], [left, right]);
        fire('touchstart', [left]);
        fire('touchmove', [point(200, 20)]);
        fire('touchend', [], [point(200, 20)]);
        """)
        try await settle()
        XCTAssertEqual(gestureMessages(), ["swipe;right"])
    }
}
