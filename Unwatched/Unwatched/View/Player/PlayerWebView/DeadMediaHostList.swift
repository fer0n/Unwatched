//
//  DeadMediaHostList.swift
//  Unwatched
//

import Foundation

struct DeadMediaHostList: Equatable {
    static let lifetime: TimeInterval = 60 * 60 * 24
    static let limit = 20

    private(set) var markedAt: [String: Date]

    init(markedAt: [String: Date] = [:]) {
        self.markedAt = markedAt.filter { Self.isValid($0.key) }
    }

    /// Only a plain googlevideo.com host name gets in: it ends up in a rule's regex.
    static func isValid(_ host: String) -> Bool {
        host.range(of: #"^[a-z0-9-]+\.googlevideo\.com$"#, options: .regularExpression) != nil
    }

    /// - Returns: whether the list changed.
    mutating func markDead(_ host: String, at date: Date = .now) -> Bool {
        guard Self.isValid(host), markedAt[host] == nil else { return false }
        markedAt[host] = date
        while markedAt.count > Self.limit, let oldest = markedAt.min(by: { $0.value < $1.value }) {
            markedAt[oldest.key] = nil
        }
        return true
    }

    mutating func markAlive(_ host: String) -> Bool {
        markedAt.removeValue(forKey: host) != nil
    }

    mutating func prune(now: Date = .now) -> Bool {
        let before = markedAt.count
        markedAt = markedAt.filter { now.timeIntervalSince($0.value) < Self.lifetime }
        return markedAt.count != before
    }

    var expiries: [(host: String, expiresAt: Date)] {
        markedAt
            .map { (host: $0.key, expiresAt: $0.value.addingTimeInterval(Self.lifetime)) }
            .sorted { $0.expiresAt > $1.expiresAt }
    }

    /// Content rules blocking every listed server, or nil for an empty list.
    var ruleListJSON: String? {
        guard !markedAt.isEmpty else { return nil }
        let rules = markedAt.keys.sorted().map { host in
            [
                "trigger": ["url-filter": "^https?://" + host.replacingOccurrences(of: ".", with: "\\.") + "/"],
                "action": ["type": "block"]
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
