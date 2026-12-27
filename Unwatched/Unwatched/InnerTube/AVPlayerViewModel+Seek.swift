//
//  AVPlayerViewModel+Seek.swift
//  Unwatched
//

import AVFoundation
import UnwatchedShared

extension AVPlayerViewModel {

    /// Dips the volume around the jump: cutting a waveform off is heard as a pop.
    @MainActor
    func seekFaded(to time: Double) {
        let wasFading = seekFadeTask != nil
        seekFadeTask?.cancel()
        seekFadeTask = nil
        guard canFadeSeek, let item = avPlayer.currentItem else {
            if wasFading { avPlayer.volume = 1 }
            jump(to: time)
            return
        }
        seekFadeTask = Task { @MainActor [weak self] in
            await self?.fadeVolume(to: 0)
            // a newer seek carries on from the volume this one got to
            guard let self, !Task.isCancelled else { return }
            defer { if !Task.isCancelled { seekFadeTask = nil } }
            guard avPlayer.currentItem === item, seekAnchor.time == time else {
                avPlayer.volume = 1
                // an item still to be repositioned holds its own pin
                if pendingSeekToTime == nil, seekAnchor.time == time { seekAnchor.time = nil }
                return
            }
            jump(to: time)
            await waitUntilAudible(item, after: time)
            await fadeVolume(to: 1)
        }
    }

    /// Over AirPlay the volume may be the receiver's.
    @MainActor
    private var canFadeSeek: Bool {
        avPlayer.timeControlStatus == .playing && !isAirPlaying && podcastSwitch == nil
    }

    /// Gives up after a while, as a seek can go unanswered.
    @MainActor
    private func waitUntilAudible(_ item: AVPlayerItem, after time: Double) async {
        _ = await Poll.until(timeout: 5, step: 0.01) {
            guard avPlayer.currentItem === item else { return .abort }
            guard seekAnchor.time != time else { return .retry }
            return switch avPlayer.timeControlStatus {
            case .playing: .done
            case .paused: .abort
            default: .retry
            }
        }
    }

    @MainActor
    private func fadeVolume(to target: Float) async {
        let start = avPlayer.volume
        let steps = SeekSplice.fadeSteps
        guard start != target else { return }
        for step in 1...steps {
            guard !Task.isCancelled else { return }
            avPlayer.volume = start + (target - start) * Float(step) / Float(steps)
            try? await Task.sleep(for: .seconds(SeekSplice.fade / Double(steps)))
        }
    }

    @MainActor
    private func jump(to time: Double) {
        let anchor = seekAnchor
        avPlayer.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                      toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            // also when unfinished: an anchor still pointing here was superseded by nothing
            if anchor.time == time { anchor.time = nil }
            guard finished else { return }
            Task { @MainActor [weak self] in self?.restoreSpeedAfterLiveSeek() }
        }
    }
}
