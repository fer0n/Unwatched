//
//  StalledStartWatch.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

struct StalledStartWatch {
    enum Outcome {
        case wait
        case started
        case reload
        case giveUp
    }

    static let pollsBeforeReload = 8

    private var polls = 0
    private var didReload = false
    private var timing: StartTiming?
    /// survives the reload's own pause
    private var reloadingTiming: StartTiming?
    var recordTiming: (StartTiming, _ mediaArrived: Bool) -> Void = StartTimeTally.record

    mutating func beginStart() {
        polls = 0
    }

    mutating func poll(isStalled: Bool, isOffline: Bool) -> Outcome {
        guard isStalled else { return .started }
        if !isOffline {
            polls += 1
        }
        guard polls >= Self.pollsBeforeReload else { return .wait }
        guard !didReload else { return .giveUp }
        didReload = true
        reloadingTiming = timing
        reloadingTiming?.reloaded = true
        timing = nil
        return .reload
    }

    mutating func beginTiming() {
        guard timing == nil else { return }
        timing = reloadingTiming ?? StartTiming()
        reloadingTiming = nil
    }

    mutating func endTiming(mediaArrived: Bool) {
        guard let timing else { return }
        self.timing = nil
        recordTiming(timing, mediaArrived)
    }
}
