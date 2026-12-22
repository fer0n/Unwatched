//
//  WebAirPlayTests.swift
//  UnwatchedUITests
//

import AVFAudio
import XCTest
import WebKit

@MainActor
final class WebAirPlayTests: XCTestCase {
    func testThePageHasNoMediaSourceForAirPlay() async throws {
        let webView = WKWebView()
        PlayerWebView.prepareForAirPlay(webView)

        let available = try await mediaSources(in: webView)

        XCTAssertEqual(available, "undefined undefined")
        XCTAssertTrue(PlayerWebView.isPreparedForAirPlay(webView))
    }

    func testAPageIsNotPreparedWithoutAirPlay() {
        XCTAssertFalse(PlayerWebView.isPreparedForAirPlay(PlayerWebView.buildWebView()))
    }

    func testTheSessionSharesTheWebPlayersRoute() {
        XCTAssertTrue(PlayerAudioSession.configure())
        XCTAssertEqual(AVAudioSession.sharedInstance().routeSharingPolicy, .longFormAudio)
        XCTAssertEqual(AVAudioSession.sharedInstance().mode, .spokenAudio)
    }

    func testADubbedStreamPlaysTheOriginalLanguage() async throws {
        let original = try await pickLanguage(dubbedManifest, prefersOriginal: true)
        let standard = try await pickLanguage(dubbedManifest, prefersOriginal: false)
        let slow = try await pickLanguage(dubbedManifest, bandwidth: 3_000_000, prefersOriginal: true)

        XCTAssertEqual(original, "https://a.test/xtags%3Dacont%3Doriginal:lang%3Den-US/1080")
        XCTAssertEqual(standard, "https://a.test/default/1080")
        XCTAssertEqual(slow, "https://a.test/xtags%3Dacont%3Doriginal:lang%3Den-US/480")
    }

    func testAStreamInOneLanguageIsLeftAlone() async throws {
        let manifest = """
            #EXTM3U
            #EXT-X-STREAM-INF:BANDWIDTH=4720535,RESOLUTION=1920x1080
            https://a.test/default/1080
            """
        let picked = try await pickLanguage(manifest, prefersOriginal: true)
        let failed = try await pickLanguage("", prefersOriginal: true)

        XCTAssertNil(picked)
        XCTAssertNil(failed)
    }

    private let dubbedManifest = """
        #EXTM3U
        #EXT-X-STREAM-INF:BANDWIDTH=4720616,RESOLUTION=1920x1080,YT-EXT-AUDIO-CONTENT-ID="ru.10"
        https://a.test/xtags%3Dacont%3Ddubbed-auto:lang%3Dru/1080
        #EXT-X-STREAM-INF:BANDWIDTH=1354573,RESOLUTION=854x480,YT-EXT-AUDIO-CONTENT-ID="en-US.4"
        https://a.test/xtags%3Dacont%3Doriginal:lang%3Den-US/480
        #EXT-X-STREAM-INF:BANDWIDTH=4720535,RESOLUTION=1920x1080,YT-EXT-AUDIO-CONTENT-ID="en-US.4"
        https://a.test/xtags%3Dacont%3Doriginal:lang%3Den-US/1080
        #EXT-X-STREAM-INF:BANDWIDTH=4720535,RESOLUTION=1920x1080
        https://a.test/default/1080
        """

    private func pickLanguage(
        _ manifest: String, bandwidth: Int = 23_119_000, prefersOriginal: Bool
    ) async throws -> String? {
        let result = try await WKWebView().callAsyncJavaScript(
            PlayerWebView.pickLanguageScript + "\nreturn pickLanguage(manifest, bandwidth, prefersOriginal);",
            arguments: ["manifest": manifest, "bandwidth": bandwidth, "prefersOriginal": prefersOriginal],
            contentWorld: .page
        )
        return result as? String
    }

    func testAnHLSStreamWithoutMediaIsStalled() async throws {
        let hls = "https://manifest.googlevideo.com/index.m3u8"
        let stuck = try await isStalled(readyState: 1, time: 0, source: hls)
        let playing = try await isStalled(readyState: 4, time: 12, source: hls)
        let seeking = try await isStalled(readyState: 1, time: 12, source: hls)
        let regular = try await isStalled(readyState: 1, time: 0, source: "blob:https://www.youtube.com/1")

        XCTAssertTrue(stuck)
        XCTAssertFalse(playing)
        XCTAssertFalse(seeking)
        XCTAssertFalse(regular)
    }

    private func isStalled(readyState: Int, time: Double, source: String) async throws -> Bool {
        let webView = WKWebView()
        try await webView.evaluateJavaScript("""
            document.querySelector = () => ({
                paused: false, readyState: \(readyState), currentTime: \(time), currentSrc: "\(source)"
            });
            undefined;
            """)
        return await PlayerWebView.evaluateIsStalled(webView)
    }

    private func mediaSources(in webView: WKWebView) async throws -> String? {
        webView.loadHTMLString("<p id='loaded'></p>", baseURL: URL(string: "https://www.youtube.com"))
        // until then scripts run in the blank page before it
        for _ in 0..<50 {
            let loaded = try await webView.evaluateJavaScript("!!document.getElementById('loaded')") as? Bool
            if loaded == true { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        return try await webView.evaluateJavaScript(
            "typeof window.ManagedMediaSource + ' ' + typeof window.MediaSource"
        ) as? String
    }
}
