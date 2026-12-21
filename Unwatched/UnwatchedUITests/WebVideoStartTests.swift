//
//  WebVideoStartTests.swift
//  UnwatchedUITests
//

import XCTest
import WebKit

@MainActor
final class WebVideoStartTests: XCTestCase {
    func testStartsThroughYouTubesPlayer() async throws {
        for script in startScripts {
            let started = try await run(script, on: "embed")
            XCTAssertEqual(started, "playVideo")
        }
    }

    func testClicksOnTheWebsite() async throws {
        for script in startScripts {
            let started = try await run(script, on: "website")
            XCTAssertEqual(started, "click")
        }
    }

    func testAnEmbedWithoutAPlayerYetDoesNotFail() async throws {
        for script in startScripts {
            let started = try await run(script, on: "embed without a player")
            XCTAssertEqual(started, "")
        }
    }

    private var startScripts: [String] {
        [PlayerWebView.unstartedPlayScript, PlayerWebView.retryPlayScript(unstarted: true)]
    }

    /// - Returns: what the script used to start the page
    private func run(_ script: String, on page: String) async throws -> String? {
        let result = try await WKWebView().evaluateJavaScript("""
            (() => {
                const used = [];
                const isNonEmbedding = \(page == "website");
                const video = { paused: false, offsetWidth: 1e6 };
                const hideOverlay = () => {};
                const document = {
                    elementFromPoint: () => ({ click: () => used.push('click') }),
                    getElementById: () => \(page == "embed without a player")
                        ? null : { playVideo: () => used.push('playVideo') }
                };
                \(script)
                return used.join();
            })()
            """)
        return result as? String
    }
}
