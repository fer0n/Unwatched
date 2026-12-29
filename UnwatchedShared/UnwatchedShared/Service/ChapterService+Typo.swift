//
//  ChapterService+Typo.swift
//  UnwatchedShared
//

import Foundation

extension ChapterService {

    /// Changes at most one digit: "54:32" between "52:00" and "53:40" becomes "52:32".
    static func correctingMistypedTimestamp(in chapters: [SendableChapter]) -> [SendableChapter] {
        let times = chapters.map(\.startTime)
        guard times.count > 2, !isAscending(times) else {
            return chapters
        }

        var best: (index: Int, time: Double)?
        var bestDistance = 0.0
        for index in 1..<(times.count - 1) {
            var others = times
            others.remove(at: index)
            guard times[index] > 0, isAscending(others) else { continue }

            for time in timesOneDigitAway(from: times[index]) {
                let distance = min(time - times[index - 1], times[index + 1] - time)
                if distance > bestDistance {
                    best = (index, time)
                    bestDistance = distance
                }
            }
        }

        guard let best else {
            return chapters
        }
        Log.chapters.info("corrected timestamp: \(times[best.index]) to \(best.time)")
        var corrected = chapters
        corrected[best.index].startTime = best.time
        return corrected
    }

    private static func isAscending(_ times: [Double]) -> Bool {
        zip(times, times.dropFirst()).allSatisfy { $0 <= $1 }
    }

    private static func timesOneDigitAway(from time: Double) -> [Double] {
        let places = [(36000.0, 10), (3600, 10), (600, 6), (60, 10), (10, 6), (1, 10)]
        return places.flatMap { place, base in
            let digit = Int(time / place) % base
            return (0..<base).filter { $0 != digit }.map { time + Double($0 - digit) * place }
        }
    }
}
