//
//  CarriedTime.swift
//  UnwatchedWatch
//

import SwiftUI
import UnwatchedShared

/// Redraws its content as the timeline moves, and only its content: ticking the player page
/// itself re-evaluates all of it.
struct CarriedTime<Content: View>: View {
    let timeline: WatchTimeline
    /// How long until what `content` draws would look different.
    let step: (Date) -> TimeInterval
    @ViewBuilder let content: (Date) -> Content

    /// Always On redraws about once a minute, so carrying the position there is all cost.
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        let isCarrying = timeline.isMoving && !isLuminanceReduced
        // Always the same view: a separate one while still would reset the content's scroll position.
        TimelineView(CarriedSchedule(step: isCarrying ? step : nil)) { context in
            content(isCarrying ? context.date : .now)
        }
    }
}

private struct CarriedSchedule: TimelineSchedule {
    /// `nil` for a single entry.
    let step: ((Date) -> TimeInterval)?

    func entries(from startDate: Date, mode: Mode) -> AnyIterator<Date> {
        guard let step else { return AnyIterator(CollectionOfOne(startDate).makeIterator()) }
        var next = startDate
        return AnyIterator {
            defer { next = next.addingTimeInterval(max(Self.minimum, step(next))) }
            return next
        }
    }

    private static let minimum: TimeInterval = 0.5
}
