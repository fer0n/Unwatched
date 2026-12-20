//
//  QueueListRow.swift
//  Unwatched
//

import SwiftData
import UnwatchedShared

enum QueueListRow: Identifiable {
    case entry(QueueEntry)
    case deck(QueueStack, members: [QueueEntry])
    case stackHeader(QueueStack, run: PersistentIdentifier)
    case stackMember(QueueEntry, QueueStack)
    case stackFooter(QueueStack, members: [QueueEntry], run: PersistentIdentifier)

    enum ID: Hashable {
        case entry(PersistentIdentifier)
        case header(PersistentIdentifier)
        case footer(PersistentIdentifier)
    }

    /// A deck shares its top entry's id; header and footer go by stack (by top entry for a split
    /// stack's second run), so a drag changes no ids beyond List's own move, or UIKit throws.
    var id: ID {
        switch self {
        case .entry(let entry), .stackMember(let entry, _):
            .entry(entry.persistentModelID)
        case .deck(_, let members):
            .entry(members[0].persistentModelID)
        case .stackHeader(_, let run):
            .header(run)
        case .stackFooter(_, _, let run):
            .footer(run)
        }
    }

    var entries: [QueueEntry] {
        switch self {
        case .entry(let entry), .stackMember(let entry, _): [entry]
        case .deck(_, let members): members
        case .stackHeader, .stackFooter: []
        }
    }

    var isStackMember: Bool {
        if case .stackMember = self { true } else { false }
    }

    var deckStack: QueueStack? {
        if case .deck(let stack, _) = self { stack } else { nil }
    }

    var expandedStack: QueueStack? {
        switch self {
        case .stackHeader(let stack, _), .stackMember(_, let stack), .stackFooter(let stack, _, _): stack
        case .entry, .deck: nil
        }
    }

    var isFooter: Bool {
        if case .stackFooter = self { true } else { false }
    }

    var isMovable: Bool {
        switch self {
        case .entry, .deck, .stackMember: true
        case .stackHeader, .stackFooter: false
        }
    }

    static func build(_ queue: [QueueEntry], expanded: Set<PersistentIdentifier>) -> [QueueListRow] {
        var rows = [QueueListRow]()
        rows.reserveCapacity(queue.count + expanded.count * 2)
        var seenStacks = Set<PersistentIdentifier>()
        var index = 0
        while index < queue.count {
            let entry = queue[index]
            guard let stack = entry.stack else {
                rows.append(.entry(entry))
                index += 1
                continue
            }
            var end = index + 1
            while end < queue.count, queue[end].stack === stack {
                end += 1
            }
            let members = Array(queue[index..<end])
            let stackId = stack.persistentModelID
            let run = seenStacks.insert(stackId).inserted ? stackId : members[0].persistentModelID
            if expanded.contains(stackId) {
                rows.append(.stackHeader(stack, run: run))
                rows.append(contentsOf: members.map { .stackMember($0, stack) })
                rows.append(.stackFooter(stack, members: members, run: run))
            } else {
                rows.append(.deck(stack, members: members))
            }
            index = end
        }
        return rows
    }
}
