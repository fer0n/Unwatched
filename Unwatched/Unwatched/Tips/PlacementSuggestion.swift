//
//  PlacementSuggestion.swift
//  Unwatched
//

import SwiftUI
import SwiftData
import UnwatchedShared

@Observable
@MainActor
final class PlacementSuggestion {
    static let shared = PlacementSuggestion()

    struct Suggestion: Equatable {
        let subscriptionId: PersistentIdentifier
        let title: String
        let placement: VideoPlacement
    }

    var pending: Suggestion?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var beforeSuggestion: (youtubeId: String, streak: Streak)?

    private static let streaksKey = "placementSuggestion.streaks"
    private static let throttleKey = "placementSuggestion"
    private static let requiredCount = 4
    private static let requiredClearedDays = 8
    private static let maxShown = 2
    private static let lookback: TimeInterval = 60 * 60 * 24 * 30

    /// Not in the store: writes would sync and refresh views
    private struct Streak: Codable {
        var filed = [Filed]()
        var shown = 0
    }

    private struct Filed: Codable {
        let youtubeId: String
        let date: Date
        let placement: VideoPlacement?
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func willFile(
        _ video: Video,
        to placement: VideoPlacement?,
        at date: Date = .now,
        _ modelContext: ModelContext
    ) {
        guard video.inboxEntry != nil,
              let sub = video.subscription,
              let key = sub.subscriptionKey,
              goesToInbox(sub),
              placement != .nothing || (isUnseen(video) && video.isYtShort != true) else {
            return
        }
        updateStreak(key) { streak in
            guard streak.shown < Self.maxShown else { return }
            streak.filed.removeAll { $0.youtubeId == video.youtubeId }
            if placement == .nothing, let last = streak.filed.last, last.placement == .nothing,
               Calendar.current.isDate(last.date, inSameDayAs: date) {
                return
            }
            streak.filed.append(Filed(youtubeId: video.youtubeId, date: date, placement: placement))
            streak.filed = streak.filed.suffix(Self.requiredClearedDays)

            guard let placement,
                  let start = habitStart(streak, placement),
                  defaults.isDue(Self.throttleKey, interval: .daily) else {
                return
            }
            beforeSuggestion = (video.youtubeId, streak)
            streak.filed = []
            guard !isContradicted(placement, sub, since: start, before: date, modelContext) else { return }
            defaults.markPerformed(Self.throttleKey)
            streak.shown += 1
            pending = Suggestion(
                subscriptionId: sub.persistentModelID,
                title: sub.displayTitle,
                placement: placement
            )
            Signal.log("Placement.Suggestion", parameters: ["action": "shown", "placement": "\(placement)"])
        }
    }

    func handleUndo(_ videos: [Video]) {
        var streaks = loadStreaks()
        guard !streaks.isEmpty || beforeSuggestion != nil else { return }
        for video in videos {
            guard let key = video.subscription?.subscriptionKey else { continue }
            if let beforeSuggestion, beforeSuggestion.youtubeId == video.youtubeId {
                streaks[key] = beforeSuggestion.streak
                self.beforeSuggestion = nil
            }
            streaks[key]?.filed.removeAll { $0.youtubeId == video.youtubeId }
        }
        save(streaks)
    }

    private func goesToInbox(_ sub: Subscription) -> Bool {
        guard !sub.isArchived, !sub.isWatchLater else { return false }
        guard sub.videoPlacement == .defaultPlacement else {
            return sub.videoPlacement == .inbox
        }
        return defaults.integer(forKey: Const.defaultVideoPlacement) == VideoPlacement.inbox.rawValue
    }

    private func isUnseen(_ video: Video) -> Bool {
        video.watchedDate == nil && (video.elapsedSeconds ?? 0) == 0
    }

    private func isUnwanted(_ video: Video) -> Bool {
        isUnseen(video) && video.queueEntry == nil && video.deferDate == nil && video.bookmarkedDate == nil
    }

    private func habitStart(_ streak: Streak, _ placement: VideoPlacement) -> Date? {
        let required = placement == .nothing ? Self.requiredClearedDays : Self.requiredCount
        let run = streak.filed.suffix(required)
        guard run.count == required,
              run.allSatisfy({ $0.placement == placement }),
              let first = run.first,
              let last = run.last,
              !Calendar.current.isDate(first.date, inSameDayAs: last.date) else {
            return nil
        }
        return first.date
    }

    private func isContradicted(
        _ placement: VideoPlacement,
        _ sub: Subscription,
        since start: Date,
        before date: Date,
        _ modelContext: ModelContext
    ) -> Bool {
        let cutoff = min(start, date.addingTimeInterval(-Self.lookback))
        do {
            let videos = try touchedVideos(sub, since: cutoff, modelContext)
            if placement == .nothing {
                return !videos.allSatisfy(isUnwanted)
            }
            let ignoresShorts = sub.shortsSetting.shouldHide()
            return sub.episodeLimit == nil && videos.contains {
                isUnwanted($0) && !(ignoresShorts && $0.isYtShort == true)
            }
        } catch {
            Log.error("isContradicted: \(error)")
            return true
        }
    }

    private func touchedVideos(
        _ sub: Subscription,
        since cutoff: Date,
        _ modelContext: ModelContext
    ) throws -> [Video] {
        let subId = sub.persistentModelID
        let past = Date.distantPast
        return try modelContext.fetch(FetchDescriptor<Video>(predicate: #Predicate {
            $0.subscription?.persistentModelID == subId
                && ($0.queueEntry != nil
                        || $0.deferDate != nil
                        || ($0.watchedDate ?? past) > cutoff
                        || ($0.bookmarkedDate ?? past) > cutoff
                        || ($0.clearedDate ?? past) > cutoff)
        }))
    }

    private func updateStreak(_ key: String, _ update: (inout Streak) -> Void) {
        var streaks = loadStreaks()
        update(&streaks[key, default: Streak()])
        save(streaks)
    }

    private func loadStreaks() -> [String: Streak] {
        guard let data = defaults.data(forKey: Self.streaksKey) else { return [:] }
        return (try? JSONDecoder().decode([String: Streak].self, from: data)) ?? [:]
    }

    private func save(_ streaks: [String: Streak]) {
        let kept = streaks.filter { !$0.value.filed.isEmpty || $0.value.shown > 0 }
        defaults.set(try? JSONEncoder().encode(kept), forKey: Self.streaksKey)
    }
}
