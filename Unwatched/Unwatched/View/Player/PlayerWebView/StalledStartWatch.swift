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

    enum Progress {
        case wait
        case done
        case nudge
        case reload
        case giveUp
    }

    static let pollsBeforeReload = 8
    static let frozenPollsBeforeAction = 3
    static let maxProgressPolls = 60
    /// More than playback covers between two polls is a seek.
    private static let playbackStep = 0.05..<5.0

    private var polls = 0
    private var didReload = false
    private var didNudge = false
    private var progressPolls = 0
    private var stillPolls = 0
    private var lastPosition: Double?
    private var timing: StartTiming?
    /// survives the reload's own pause
    private var reloadingTiming: StartTiming?
    var recordTiming: (StartTiming, _ mediaArrived: Bool) -> Void = StartTimeTally.record

    mutating func beginStart() {
        polls = 0
        didNudge = false
        progressPolls = 0
        stillPolls = 0
        lastPosition = nil
    }

    /// - Parameter position: nil while buffering
    mutating func pollProgress(position: Double?) -> Progress {
        progressPolls += 1
        guard progressPolls <= Self.maxProgressPolls else { return .done }
        guard let position else {
            stillPolls = 0
            return .wait
        }
        defer { lastPosition = position }
        guard let lastPosition else { return .wait }
        let step = position - lastPosition
        guard !Self.playbackStep.contains(step) else { return .done }
        guard abs(step) < Self.playbackStep.lowerBound else {
            stillPolls = 0
            return .wait
        }
        stillPolls += 1
        guard stillPolls >= Self.frozenPollsBeforeAction else { return .wait }
        stillPolls = 0
        guard didNudge else {
            didNudge = true
            return .nudge
        }
        guard !didReload else { return .giveUp }
        didReload = true
        return .reload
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
