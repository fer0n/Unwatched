//
//  WatchAudioPlayer+TrimSilence.swift
//  UnwatchedWatch
//

import Foundation
import UnwatchedShared

extension WatchAudioPlayer {
    /// A stream can't be trimmed: the pauses are found by decoding ahead of the playhead.
    func canTrimSilence(url: URL) -> Bool {
        url.isFileURL && trimSilence && CloudKeyValueStore.hasPremium
    }

    func setTrimSilence(_ enabled: Bool) {
        CloudKeyValueStore.trimSilence = enabled
        applyTrimSilence(enabled)
    }

    func applyTrimSilence(_ enabled: Bool) {
        trimSilence = enabled
        guard hasPlayer, let video, let url = PodcastDownloadStore.playbackUrl(for: video),
              canTrimSilence(url: url) != (engine != nil) else { return }
        if engine != nil {
            replacePlayer(url: url, with: nil)
            return
        }
        loadTask?.cancel()
        loadTask = Task {
            guard let loaded = await loadEngine(url: url, at: currentTime),
                  !Task.isCancelled, player != nil, canTrimSilence(url: url) else { return }
            replacePlayer(url: url, with: loaded)
        }
    }

    /// Nil when the file won't decode, which leaves it to `player`.
    func loadEngine(url: URL, at seconds: Double) async -> PodcastAudioEngine? {
        let engine = PodcastAudioEngine()
        do {
            try await engine.load(url: url, startAt: seconds)
            return engine
        } catch {
            Log.player.warning("watch playback: can't trim silence (\(error.localizedDescription))")
            return nil
        }
    }

    func adopt(_ loaded: PodcastAudioEngine) {
        engine = loaded
        duration = loaded.duration
        loaded.onEnded = { [weak self, weak loaded] in
            Task { @MainActor in
                // also called for a seek to the end while paused
                guard let self, let loaded, self.engine === loaded,
                      self.isPlaying, !loaded.isPlaying else { return }
                self.currentTime = loaded.currentTime
                self.finish()
            }
        }
    }

    func playEngine() {
        guard let engine else { return }
        if engine.currentTime >= engine.duration - Self.endTolerance {
            // it only reports its end once
            engine.seek(to: 0)
            currentTime = 0
        }
        engine.play(rate: playbackSpeed)
        isAdvancing = true
        engineTickTask?.cancel()
        engineTickTask = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, let engine = self.engine, isPlaying else { return }
                tick(engine.currentTime)
                ticks += 1
                // The system carries the position forward from the rate, which skipped silence outruns.
                if ticks.isMultiple(of: Self.nowPlayingRefreshTicks) {
                    updateNowPlaying()
                }
            }
        }
    }

    func pauseEngine() {
        engineTickTask?.cancel()
        engineTickTask = nil
        guard let engine else { return }
        engine.pause()
        isAdvancing = false
        currentTime = engine.currentTime
    }

    func unloadEngine() {
        engineTickTask?.cancel()
        engineTickTask = nil
        engine?.unload()
        engine = nil
    }

    private static let nowPlayingRefreshTicks = 10
    private static let endTolerance = 0.1
}
