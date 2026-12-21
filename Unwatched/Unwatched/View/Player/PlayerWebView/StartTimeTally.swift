//
//  StartTimeTally.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

struct StartTiming {
    let since = Date()
    var reloaded = false
}

/// Time from a page's first play to its first media, sent once a day.
enum StartTimeTally {
    /// waiting out YouTube's switch away from an unreachable server takes ~5.5s
    static let slowThreshold: TimeInterval = 4

    #if DEBUG
    private static let id = "debug.startTimeTally"
    #else
    private static let id = "startTimeTally"
    #endif

    enum Counter: String {
        case starts, slow, reloaded, deadHosts
    }

    static func noteDeadHost() {
        guard AnalyticsSettings.isEnabled else { return }
        increment([.deadHosts])
    }

    /// An earlier pause without media can't be told apart from a change of mind.
    static func record(_ timing: StartTiming, mediaArrived: Bool) {
        let elapsed = Date().timeIntervalSince(timing.since)
        guard AnalyticsSettings.isEnabled, mediaArrived || elapsed >= slowThreshold else { return }
        var counters: [Counter] = [.starts]
        if elapsed >= slowThreshold { counters.append(.slow) }
        if timing.reloaded { counters.append(.reloaded) }
        increment(counters)
        sendIfDue()
    }

    private static func increment(_ counters: [Counter]) {
        var counts = storedCounts
        for counter in counters {
            counts[counter.rawValue, default: 0] += 1
        }
        UserDefaults.standard.set(counts, forKey: id)
    }

    private static var storedCounts: [String: Int] {
        UserDefaults.standard.dictionary(forKey: id) as? [String: Int] ?? [:]
    }

    private static func sendIfDue() {
        let defaults = UserDefaults.standard
        if !defaults.hasPerformed(id) { defaults.markPerformed(id) }
        guard defaults.isDue(id, interval: .daily) else { return }
        let counts = storedCounts
        func count(_ counter: Counter) -> Int { counts[counter.rawValue, default: 0] }
        Signal.log("Player.StartTime", parameters: [
            "starts": Signal.bucket(count(.starts)),
            "slow": Signal.bucket(count(.slow)),
            "slowShare": shareBucket(count(.slow), of: count(.starts)),
            "reloaded": Signal.bucket(count(.reloaded)),
            "deadHosts": Signal.bucket(count(.deadHosts))
        ])
        defaults.removeObject(forKey: id)
        defaults.markPerformed(id)
    }

    private static func shareBucket(_ part: Int, of total: Int) -> String {
        guard total > 0, part > 0 else { return "0%" }
        switch Double(part) / Double(total) {
        case ..<0.1: return "1-9%"
        case ..<0.25: return "10-24%"
        case ..<0.5: return "25-49%"
        default: return "50%+"
        }
    }
}
