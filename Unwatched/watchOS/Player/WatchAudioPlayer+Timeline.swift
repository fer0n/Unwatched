//
//  WatchAudioPlayer+Timeline.swift
//  UnwatchedWatch
//

import Foundation

extension WatchAudioPlayer {
    /// For views to carry forward, see `reading`.
    var timeline: WatchTimeline {
        var timeline = reading
        timeline.duration = duration
        timeline.end = currentEndTime
        return timeline
    }

    func updateReadingRate() {
        updateReading(rate: isPlaying && isAdvancing ? playbackSpeed : 0)
    }

    /// Runs every second, so `playbackSpeed` stays out of it: that can look up tags.
    func updateReading(rate: Double? = nil) {
        let rate = rate ?? reading.rate
        let now = Date.now
        guard rate != reading.rate
                || abs(reading.elapsed(at: now) - currentTime) > Self.readingTolerance else { return }
        reading = WatchTimeline(position: currentTime, date: now, rate: rate)
    }

    func updateChapterPosition() {
        let position = ChapterPosition(at: currentTime, in: chapters)
        guard position != chapterPosition else { return }
        chapterPosition = position
    }

    /// Below what the times on screen show.
    private static let readingTolerance: Double = 0.5
}
