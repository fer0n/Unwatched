//
//  DeadMediaHostListTests.swift
//  UnwatchedUITests
//

import XCTest

final class DeadMediaHostListTests: XCTestCase {
    private let host = "rr3---sn-2oh0j5-5c.googlevideo.com"

    func testOnlyMediaServersGetIn() {
        var list = DeadMediaHostList()
        XCTAssertFalse(list.markDead("www.youtube.com"))
        XCTAssertFalse(list.markDead("evil.com/x.googlevideo.com"))
        XCTAssertFalse(list.markDead(".*\\.googlevideo\\.com"))
        XCTAssertFalse(list.markDead("googlevideo.com"))
        XCTAssertTrue(list.markDead(host))
        XCTAssertFalse(list.markDead(host), "already listed")
        XCTAssertEqual(Array(list.markedAt.keys), [host])
    }

    func testStoredJunkIsDropped() {
        let list = DeadMediaHostList(markedAt: [host: .now, "^.*$": .now])
        XCTAssertEqual(Array(list.markedAt.keys), [host])
    }

    func testAnsweringUnblocks() {
        var list = DeadMediaHostList()
        _ = list.markDead(host)
        XCTAssertTrue(list.markAlive(host))
        XCTAssertFalse(list.markAlive(host))
        XCTAssertNil(list.ruleListJSON)
    }

    func testBlocksExpireAfterADay() {
        var list = DeadMediaHostList()
        let marked = Date(timeIntervalSince1970: 1_000_000)
        _ = list.markDead(host, at: marked)
        XCTAssertFalse(list.prune(now: marked.addingTimeInterval(DeadMediaHostList.lifetime - 1)))
        XCTAssertTrue(list.prune(now: marked.addingTimeInterval(DeadMediaHostList.lifetime)))
        XCTAssertTrue(list.markedAt.isEmpty)
    }

    func testTheOldestGoesPastTheLimit() {
        var list = DeadMediaHostList()
        let start = Date(timeIntervalSince1970: 1_000_000)
        for index in 0...DeadMediaHostList.limit {
            _ = list.markDead("rr\(index)---sn-test.googlevideo.com", at: start.addingTimeInterval(Double(index)))
        }
        XCTAssertEqual(list.markedAt.count, DeadMediaHostList.limit)
        XCTAssertNil(list.markedAt["rr0---sn-test.googlevideo.com"])
    }

    func testRuleBlocksExactlyThatServer() throws {
        var list = DeadMediaHostList()
        _ = list.markDead(host)
        let json = try XCTUnwrap(list.ruleListJSON)
        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: String]]])
        XCTAssertEqual(rules.count, 1)
        XCTAssertEqual(rules[0]["action"]?["type"], "block")
        let filter = try XCTUnwrap(rules[0]["trigger"]?["url-filter"])
        XCTAssertEqual(filter, #"^https?://rr3---sn-2oh0j5-5c\.googlevideo\.com/"#)
        let regex = try NSRegularExpression(pattern: filter)
        func matches(_ url: String) -> Bool {
            regex.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
        }
        XCTAssertTrue(matches("https://\(host)/videoplayback?sabr=1"))
        XCTAssertFalse(matches("https://rr3---sn-2oh0j5-5cXgooglevideo.com/videoplayback"))
        XCTAssertFalse(matches("https://rr1---sn-2oh0j5-5q.googlevideo.com/videoplayback"))
    }
}
