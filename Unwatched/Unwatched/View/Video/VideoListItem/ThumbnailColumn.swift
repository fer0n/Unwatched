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
            .frame(width: layout.thumbnailSize?.width)
            .frame(maxWidth: .infinity, alignment: layout.isCompact ? .leading : .center)
            .padding(.leading, layout.isCompact ? leading : 0)
    }
}

extension View {
    func alignedWithThumbnail(outsideRowPadding: Bool = false) -> some View {
        modifier(ThumbnailColumn(outsideRowPadding: outsideRowPadding))
    }
}
