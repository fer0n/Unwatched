//
//  WatchQueueEditor.swift
//  UnwatchedWatch
//

import SwiftData
import SwiftUI
import UnwatchedShared

/// The snapshot store is a copy, so the phone is told too. The mirrored one syncs by itself.
@MainActor
struct WatchQueueEditor {
    let player: WatchAudioPlayer
    let navigator: WatchNavigator
    let modelContext: ModelContext

    @frozen enum Removal {
        case watched
        case cleared

        func command(for youtubeId: String) -> WatchRemoteCommand {
            switch self {
            case .watched: .markWatched(youtubeId: youtubeId)
            case .cleared: .clear(youtubeId: youtubeId)
            }
        }
    }

    private var client: WatchQueueClient {
        WatchQueueClient.shared
    }

    private var isSnapshot: Bool {
        modelContext.container === DataProvider.quickContainer
    }

    var nowPlayingYoutubeId: String? {
        navigator.controlsPhone ? client.remote?.youtubeId : player.video?.youtubeId
    }

    func remove(_ youtubeId: String, _ removal: Removal) {
        if player.video?.youtubeId == youtubeId {
            let playNext = player.isPlaying && UserDefaults.standard.bool(forKey: Const.continuousPlay)
            player.leaveCurrent(playNext: playNext, in: modelContext)
        }
        removeFromQueue(youtubeId, removal)
    }

    func playNext() {
        let current = nowPlayingYoutubeId
        guard !navigator.controlsPhone else {
            Task {
                if await client.send(.next), isSnapshot, let current {
                    clearFromStore(current)
                }
            }
            return
        }
        player.leaveCurrent(playNext: true, in: modelContext)
        if player.video != nil {
            navigator.open(.player)
        }
        if let current {
            removeFromQueue(current, .watched)
        }
    }

    func queueNext(_ youtubeId: String) {
        let playing = nowPlayingYoutubeId.flatMap(video(for:))
        if let playing, playing.queueEntry != nil {
            move(youtubeId, to: .after(youtubeId: playing.youtubeId))
        } else if let first = QueueFilter.all.videos(modelContext, limit: 1).first {
            move(youtubeId, to: .before(youtubeId: first.youtubeId))
        }
    }

    func move(_ youtubeId: String, to position: QueuePosition) {
        withAnimation {
            QueueInsertionService.moveQueueEntry(youtubeId, to: position, modelContext: modelContext)
        }
        if isSnapshot {
            client.deliver(.move(youtubeId: youtubeId, to: position))
        }
    }

    private func removeFromQueue(_ youtubeId: String, _ removal: Removal) {
        // the phone's player has to move on too, which a synced change alone doesn't do
        let playsOnPhone = navigator.controlsPhone && client.remote?.youtubeId == youtubeId
        if isSnapshot || playsOnPhone {
            client.deliver(removal.command(for: youtubeId))
        }
        if isSnapshot {
            clearFromStore(youtubeId)
        } else if !playsOnPhone {
            switch removal {
            case .watched: markWatchedInStore(youtubeId)
            case .cleared: clearFromStore(youtubeId)
            }
        }
    }

    private func markWatchedInStore(_ youtubeId: String) {
        guard let video = video(for: youtubeId) else { return }
        withAnimation {
            VideoService.setVideoWatched(video, modelContext: modelContext)
        }
    }

    private func clearFromStore(_ youtubeId: String) {
        guard let video = video(for: youtubeId) else { return }
        withAnimation {
            VideoService.clearEntries(from: video, modelContext: modelContext)
        }
    }

    private func video(for youtubeId: String) -> Video? {
        let fetch = FetchDescriptor<Video>(predicate: #Predicate { $0.youtubeId == youtubeId })
        return try? modelContext.fetch(fetch).first
    }
}
