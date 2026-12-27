//
//  SearchMediaRows.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

struct SearchMediaRows: View {
    let videos: [SendableVideo]
    let vm: SearchVM
    var onAppear: (SendableVideo) -> Void = { _ in }

    var body: some View {
        ForEach(videos, id: \.youtubeId) { video in
            MediaListItem(
                video,
                video.youtubeId,
                config: MediaListItemConfig(
                    hasInboxEntry: video.hasInboxEntry,
                    hasQueueEntry: video.queueEntry != nil,
                    videoDuration: video.duration,
                    watched: video.watchedDate != nil,
                    deferred: video.deferDate != nil,
                    isNew: video.isNew,
                    showAllStatus: true,
                    showContextMenu: true,
                    showDelete: false
                ),
                onChange: { _, _ in
                    vm.refreshStatus(for: video.youtubeId)
                }
            )
            .equatable()
            .mediaListItemEntry()
            .onAppear {
                onAppear(video)
            }
        }
        .myListRowBackground()
    }
}
