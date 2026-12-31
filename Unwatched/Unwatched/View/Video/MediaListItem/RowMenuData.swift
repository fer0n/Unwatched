//
//  RowMenuData.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

extension EnvironmentValues {
    @Entry var rowMenuTags: [Tag]?
    @Entry var rowMenuStacks: [QueueStack]?
    @Entry var rowQueueEntry: RowQueueEntry?
}

/// Holds no model: reading one after its deletion was saved traps.
struct RowQueueEntry: Equatable {
    let id: PersistentIdentifier
    let isStacked: Bool

    init(_ entry: QueueEntry) {
        id = entry.persistentModelID
        isStacked = entry.stack != nil
    }
}

struct RowMenuDataModifier: ViewModifier {
    @Query(filter: Tag.includeMode, sort: \Tag.order) private var tags: [Tag]
    @Query private var stacks: [QueueStack]

    func body(content: Content) -> some View {
        content
            .environment(\.rowMenuTags, tags.filter { !$0.isDeleted })
            .environment(\.rowMenuStacks, stacks)
    }
}

extension View {
    func provideRowMenuData() -> some View {
        modifier(RowMenuDataModifier())
    }
}
