//
//  MediaTagMenu.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

/// Only the `include` tags: adding to a subtractive one would take the video out of it.
struct MediaTagMenu: View {
    @Environment(\.modelContext) private var modelContext

    @Environment(\.rowMenuTags) private var providedTags

    private var tags: [Tag] {
        providedTags ?? (try? modelContext.fetch(FetchDescriptor<Tag>(
            predicate: Tag.includeMode,
            sortBy: [SortDescriptor(\.order)]
        ))) ?? []
    }

    let videoData: VideoData

    var body: some View {
        let tags = tags
        if !tags.isEmpty {
            let video = storedVideo
            Menu {
                ForEach(tags) { tag in
                    Toggle(tag.name, systemImage: tag.displaySymbol, isOn: Binding(
                        get: { tag.contains(video) },
                        set: { _ in
                            withAnimation {
                                toggle(tag)
                            }
                        }
                    ))
                }
            } label: {
                Label("tags", systemImage: Const.tagSF)
            }
        }
    }

    private var storedVideo: Video? {
        videoData as? Video ?? VideoService.getVideo(for: videoData.youtubeId, modelContext: modelContext)
    }

    private func toggle(_ tag: Tag) {
        guard let video = VideoService.getVideoModel(from: videoData, modelContext: modelContext) else { return }
        tag.setContains(video, !tag.contains(video))
        try? modelContext.save()
    }
}
