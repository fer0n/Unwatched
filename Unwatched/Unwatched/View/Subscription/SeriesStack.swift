//
//  SeriesStack.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

struct SeriesStack {
    let parts: [SeriesVideoRows.Item]
    private let name: String?
    private let topIndex: Int

    init(name: String?, parts: [SeriesVideoRows.Item]) {
        self.name = name
        self.parts = parts
        topIndex = parts.firstIndex { $0.video.watchedDate == nil } ?? 0
    }

    var top: SeriesVideoRows.Item {
        parts[topIndex]
    }

    var listName: String {
        name ?? String(localized: "stack")
    }

    var summary: String {
        StackFooter.summary(
            count: StackFooter.count(parts.count, arePodcasts: parts.allSatisfy { $0.video.isPodcast }),
            durations: parts.compactMap { $0.config.videoDuration ?? $0.video.duration }
        )
    }

    var upcoming: [QueueStackDeckCard] {
        (parts[(topIndex + 1)...] + parts[..<topIndex]).prefix(2).map {
            QueueStackDeckCard(thumbnailUrl: $0.video.displayThumbnailUrl, isSquare: $0.video.isAudioOnly == true)
        }
    }
}

enum SeriesRow: Identifiable {
    case video(SeriesVideoRows.Item)
    case part(SeriesVideoRows.Item)
    case deck(SeriesStack)
    case header(SeriesStack)
    case footer(SeriesStack)

    /// A stack shares its top video's id, which makes the others slide out from under it.
    var id: String {
        switch self {
        case .video(let item), .part(let item): item.id
        case .deck(let stack): stack.top.id
        case .header(let stack): "header:\(stack.parts[stack.parts.count - 1].id)"
        case .footer(let stack): "footer:\(stack.parts[stack.parts.count - 1].id)"
        }
    }
}
