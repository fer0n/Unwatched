//
//  StalledStartWatch.swift
//  Unwatched
//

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
        return .reload
    }
}
