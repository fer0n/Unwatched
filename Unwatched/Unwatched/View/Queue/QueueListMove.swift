//
//  QueueListMove.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

/// A drop between a stack's header and footer joins it; anywhere else leaves it.
struct QueueListMove {
    let moving: [QueueEntry]
    /// `nil` for the top.
    let below: QueueEntry?
    let stack: QueueStack?
    let isDeck: Bool

    init?(rows: [QueueListRow], source: IndexSet, destination: Int) {
        let sourceRows = source.map { rows[$0] }
        guard !sourceRows.isEmpty, sourceRows.allSatisfy(\.isMovable) else { return nil }
        moving = sourceRows.flatMap(\.entries)
        let deckStack = sourceRows.lazy.compactMap { if case .deck(let stack, _) = $0 { stack } else { nil } }.first
        isDeck = deckStack != nil

        var remaining = rows
        remaining.remove(atOffsets: source)
        let landing = destination - source.count { $0 < destination }
        let above = landing > 0 ? remaining[landing - 1] : nil
        let after = landing < remaining.count ? remaining[landing] : nil

        var target: QueueStack?
        if let inside = above?.expandedStack, after?.expandedStack === inside, !(above?.isFooter ?? false) {
            target = inside
        }

        stack = deckStack ?? target
        if isDeck, let inside = target {
            // a stack lands below another, not inside it
            below = remaining.lastEntry(of: inside) ?? remaining.lastEntry(before: landing)
        } else {
            below = remaining.lastEntry(before: landing)
        }
    }
}

extension QueueListMove {
    /// Puts the moved entries into the stack they land in, or takes them out. Returns the stacks they left.
    func regroup() -> [QueueStack] {
        guard !isDeck else { return [] }
        var left: [QueueStack] = []
        for entry in moving {
            let previous = entry.stack
            if let stack {
                if previous !== stack {
                    entry.stack = stack
                    stack.resetGeneratedName()
                }
                if !stack.isCatchUp {
                    stack.order = .manual
                }
            } else if previous != nil {
                entry.stack = nil
            }
            if let previous, previous !== stack, !left.contains(where: { $0 === previous }) {
                left.append(previous)
            }
        }
        return left
    }
}

private extension Array where Element == QueueListRow {
    func lastEntry(before index: Int) -> QueueEntry? {
        self[..<index].reversed().lazy.compactMap(\.entries.last).first
    }

    func lastEntry(of stack: QueueStack) -> QueueEntry? {
        self.reversed().lazy.compactMap { row -> QueueEntry? in
            if case .stackMember(let entry, let rowStack) = row, rowStack === stack { entry } else { nil }
        }.first
    }
}
