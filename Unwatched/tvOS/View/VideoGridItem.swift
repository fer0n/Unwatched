//
//  VideoListItem.swift
//  UnwatchedTV
//

import SwiftUI
import UnwatchedShared
import SwiftData

struct VideoGridItem: View {
    @Environment(\.isFocused) var isFocused
    @Environment(\.modelContext) var modelContext

    var video: VideoData
    let width: Double
    var hiddenCount = 0
    var upcoming = [QueueStackDeckCard]()

    var body: some View {
        let size = CGSize(width: width, height: width / Const.defaultVideoAspectRatio)
        VStack(alignment: .leading) {
            VideoListItemThumbnail(
                video,
                config: VideoListItemConfig(),
                size: size,
                largeThumbnail: true,
                cornerRadius: 35,
                barHeight: 8,
                hiddenCount: hiddenCount
            )
            // no extra height, keeps grid rows aligned
            .background {
                QueueStackDeckCards(
                    upcoming: upcoming,
                    size: size,
                    imageSize: .large,
                    cornerRadius: 35,
                    peekHeight: 10,
                    sideInset: 18
                )
            }

            Text(video.title)
                .lineLimit(2)
                .font(.caption)
                .padding(.horizontal, 10)
                .foregroundStyle(.primary)
                .opacity(isFocused ? 1 : 0.3)

            Spacer()
        }
        .frame(width: width)
    }
}

struct ThumbnailPlaceholder: View {
    var width: Double

    init(_ width: Double) {
        self.width = width
    }

    var body: some View {
        Rectangle()
            .fill(Color.black)
            .background(.thinMaterial)
            .frame(
                width: width,
                height: width / (16/9)
            )
    }
}

#Preview {
    VideoGridItem(video: Video.getDummy(), width: 400)
        .environment(ImageCacheManager())
}
