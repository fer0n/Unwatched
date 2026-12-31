//
//  WatchAudioPlayer+Queue.swift
//  UnwatchedWatch
//

import SwiftData
import SwiftUI
import UnwatchedShared

extension WatchAudioPlayer {
    /// Call before removing it from the queue.
    func leaveCurrent(playNext: Bool, in context: ModelContext) {
        if playNext, let next = nextInQueue(in: context), next.youtubeId != video?.youtubeId {
            play(next)
        } else {
            stop()
        }
    }

    /// The next entry of the tag the wearer is looking at, so continuous play stays in the filter.
    @MainActor
    func nextInQueue(in context: ModelContext? = nil) -> Video? {
        guard let context = context ?? video?.modelContext else { return nil }
        let tags = (try? context.fetch(FetchDescriptor<Tag>(sortBy: [SortDescriptor(\.order)]))) ?? []
        let name = UserDefaults.standard.string(forKey: Const.watchSelectedTagName) ?? ""
        let filter = QueueFilter(tag: tags.first { $0.name == name }, in: tags)
        let videos = ((try? context.fetch(filter.descriptor())) ?? []).compactMap(\.video)

        guard let current = video?.youtubeId else { return videos.first }
        guard let index = videos.firstIndex(where: { $0.youtubeId == current }) else {
            return videos.first
        }
        return index + 1 < videos.count ? videos[index + 1] : nil
    }

    /// Continuous play follows the tag, on the terms `PlayerManager` sets it on the phone: only
    /// where playback moves into a different tag than the one that last set it, so a manual flip
    /// stands for the rest of that tag.
    func applyTagContinuousPlay(for video: Video) {
        guard let tag = Tag.continuousPlayTag(for: video),
              let continuousPlay = tag.continuousPlay else {
            continuousPlayTagId = nil
            return
        }
        guard tag.persistentModelID != continuousPlayTagId else { return }
        continuousPlayTagId = tag.persistentModelID
        UserDefaults.standard.set(continuousPlay, forKey: Const.continuousPlay)
    }
}
