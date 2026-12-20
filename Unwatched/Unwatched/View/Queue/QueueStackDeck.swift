//
//  QueueStackDeck.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct VideoListItemDeck: Equatable {
    let label: String?
    let hiddenCount: Int
    var upcoming: [URL?] = []
}

/// The next videos' thumbnails peeking out above a collapsed stack's.
struct QueueStackDeckCards: View {
    let upcoming: [URL?]
    let size: CGSize?

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack(alignment: .top) {
            if upcoming.count > 1 {
                card(upcoming[1], dimming: 0.5)
                    .padding(.horizontal, 16)
                    .offset(y: -12)
            }
            if let first = upcoming.first {
                card(first, dimming: 0.3)
                    .padding(.horizontal, 8)
                    .offset(y: -6)
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func card(_ url: URL?, dimming: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: Const.videoCornerRadius)
        return shape
            .fill(.secondary)
            .overlay {
                if let url {
                    CachedImageView(urls: urls(url), maxPixelSize: maxPixelSize) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        Color.clear
                    }
                }
            }
            .overlay(Color.black.opacity(dimming))
            .clipShape(shape)
    }

    /// As the row's own thumbnail asks for them, to share its cache entry.
    private func urls(_ url: URL) -> [URL?] {
        [ThumbnailUrlService.getImageUrl(url, size == nil ? .large : .small), ThumbnailUrlService.getImageUrl(url, .medium)]
    }

    private var maxPixelSize: CGFloat {
        guard let size else { return Const.maxDecodedImagePixelSize }
        return min(ceil(max(size.width, size.height) * displayScale), Const.maxDecodedImagePixelSize)
    }
}

extension QueueListRow {
    var deck: VideoListItemDeck? {
        guard case .deck(let stack, let members) = self else { return nil }
        return VideoListItemDeck(
            label: stack.deckLabel(members: members),
            hiddenCount: members.count - 1 + stack.pendingCount,
            upcoming: members.dropFirst().prefix(2).map { $0.video?.displayThumbnailUrl }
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
