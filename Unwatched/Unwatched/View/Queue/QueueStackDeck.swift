//
//  QueueStackDeck.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct VideoListItemDeck: Equatable {
    let label: String?
    let hiddenCount: Int
    var upcoming: [QueueStackDeckCard] = []
}

extension QueueListRow {
    var deck: VideoListItemDeck? {
        guard case .deck(let stack, let members) = self else { return nil }
        let run = QueueStackRun(entries: members)
        return VideoListItemDeck(
            label: stack.deckLabel(members: members),
            hiddenCount: run.hiddenCount,
            upcoming: run.upcoming
        )
    }
}

extension QueueStack {
    var listName: String {
        displayName.isEmpty ? String(localized: "stack") : displayName
    }

    /// "Woodworking · 9 left"; `nil` when the cards behind it say enough. Leaves out a lone channel's
    /// name, as the row already shows it.
    func deckLabel(members: [QueueEntry]) -> String? {
        let sources = Self.sourceNames(of: members)
        let ownName = if let name, !name.isEmpty { name } else { sources.count > 1 ? Self.joined(sources) : nil }
        if pendingCount > 0 {
            let left = String(localized: "stackLeftCount \(members.count + pendingCount)")
            return [ownName, left].compactMap { $0 }.joined(separator: " · ")
        }
        return ownName ?? (members.count == 1 ? String(localized: "stack") : nil)
    }
}
