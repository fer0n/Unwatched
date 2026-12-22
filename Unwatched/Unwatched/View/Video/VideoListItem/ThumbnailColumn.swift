//
//  ThumbnailColumn.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

/// Centres a stack row's content on the thumbnails above and below it.
private struct ThumbnailColumn: ViewModifier {
    @AppStorage(Const.videoListFormat) private var videoListFormat: VideoListFormat = .compact
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let outsideRowPadding: Bool
    let isExtending: Bool

    /// The thumbnail's own inset, plus `videoListItemEntry()`'s padding when drawn outside it.
    private var leading: CGFloat {
        #if os(iOS) || os(visionOS)
        outsideRowPadding ? 10 : 5
        #else
        5
        #endif
    }

    func body(content: Content) -> some View {
        let layout = VideoListItemLayout(format: videoListFormat, dynamicTypeSize: dynamicTypeSize)
        content
            .frame(
                minWidth: layout.thumbnailSize?.width,
                maxWidth: isExtending ? nil : layout.thumbnailSize?.width
            )
            .frame(maxWidth: .infinity, alignment: layout.isCompact ? .leading : .center)
            .padding(.leading, layout.isCompact ? leading : 0)
    }
}

extension View {
    /// - Parameter isExtending: lets what's wider than the thumbnail continue to the right of it.
    func alignedWithThumbnail(outsideRowPadding: Bool = false, isExtending: Bool = false) -> some View {
        modifier(ThumbnailColumn(outsideRowPadding: outsideRowPadding, isExtending: isExtending))
    }
}
