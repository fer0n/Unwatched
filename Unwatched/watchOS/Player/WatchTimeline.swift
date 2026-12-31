//
//  WatchTimeline.swift
//  UnwatchedWatch
//

import Foundation
import UnwatchedShared

/// A position and the moment it was read, for views to carry forward on their own: following every
/// second of playback instead would redraw the whole page each time.
struct WatchTimeline: Equatable {
    var position: Double = 0
    var date = Date.now
    /// Seconds played per second, 0 while nothing moves.
    var rate: Double = 0
    var duration: Double?
    var end: Double?

    var isMoving: Bool {
        rate > 0
    }

    func elapsed(at date: Date) -> Double {
        guard isMoving else { return position }
        let carried = max(0, position + date.timeIntervalSince(self.date) * rate)
        return duration.map { min($0, carried) } ?? carried
    }

    func fraction(at date: Date) -> Double {
        guard let duration, duration > 0 else { return 0 }
        return min(1, max(0, elapsed(at: date) / duration))
    }

    func remaining(at date: Date) -> Double? {
        end.map { max(0, $0 - elapsed(at: date)) }
    }

    func secondsPerPixel(ofLength pixels: Double) -> TimeInterval {
        guard let duration, duration > 0, isMoving, pixels > 0 else { return 1 }
        return duration / pixels / rate
    }

    /// How long until the time left reads differently. It is drawn in a single unit rounded to the
    /// nearest, so it changes on the half unit below it — once a minute for most of an item.
    func secondsUntilRemainingChanges(at date: Date) -> TimeInterval {
        guard isMoving, let remaining = remaining(at: date) else { return 1 }
        let unit: Double = remaining >= 3600 ? 3600 : (remaining >= 60 ? 60 : 1)
        // The unit's own floor is a boundary too: below it the next unit down takes over.
        let target = max(unit == 1 ? 0 : unit, ((remaining / unit).rounded() - 0.5) * unit)
        return max(0, remaining - target) / rate
    }

    /// `starts` have to be sorted.
    func secondsUntilNext(of starts: [Double], at date: Date) -> TimeInterval {
        let elapsed = elapsed(at: date)
        guard isMoving, let next = starts.first(where: { $0 > elapsed }) else { return Self.idleStep }
        return (next - elapsed) / rate
    }

    private static let idleStep: TimeInterval = 3600
}

extension WatchTimeline {
    init(phone state: WatchRemoteState) {
        self.init(
            position: state.position,
            date: state.positionDate,
            rate: state.isPlaying ? state.speed : 0,
            duration: state.duration,
            end: state.chapterEndTime ?? state.duration
        )
    }
}
