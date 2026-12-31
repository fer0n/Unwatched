//
//  WatchAudioPlayer+Progress.swift
//  UnwatchedWatch
//

import Foundation
import UnwatchedShared

extension WatchAudioPlayer {
    /// The position, for the phone to pick the item up where the wrist left it.
    func reportProgress() {
        persistProgress(force: true)
    }

    func saveProgress() {
        persistProgress(force: true, report: false)
    }

    /// Now and then rather than every tick: each write is saved to disk and may export to iCloud.
    func persistProgress(force: Bool = false, report: Bool = true) {
        guard let video, currentTime > 0 else { return }
        guard force || abs(currentTime - lastPersisted) >= Self.persistInterval else { return }
        lastPersisted = currentTime
        video.elapsedSeconds = currentTime

        guard force, report, currentTime != lastReported else { return }
        lastReported = currentTime
        WatchQueueClient.shared.report(.setProgress(youtubeId: video.youtubeId, seconds: currentTime))
    }

    private static let persistInterval: Double = 30
}
