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

    /// "Backyard Workshop · 9 left"; `nil` when the cards behind it say enough.
    func deckLabel(members: [QueueEntry]) -> String? {
        if pendingCount > 0 {
            return "\(listName) · \(String(localized: "stackLeftCount \(members.count + pendingCount)"))"
        }
        if let name, !name.isEmpty { return name }
        if members.count == 1 { return listName }
        let sources = Self.sourceNames(of: members)
        return sources.count > 1 ? Self.joined(sources) : nil
    }
}
