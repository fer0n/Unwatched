import Foundation

/// How a track's segments are fetched: how many ahead, and the last few played, so that a restart
/// at the same place (window ↔ immersive space) doesn't download them again.
final class SegmentFeed: @unchecked Sendable {
    let lookahead: Int
    private let lock = NSLock()
    private var played: [(number: Int, samples: [MP4Sample])] = []
    /// The one playing and the one before: a restart lands in one of them.
    private static let capacity = 2

    init(lookahead: Int) {
        self.lookahead = lookahead
    }

    func kept(_ number: Int) -> [MP4Sample]? {
        lock.withLock { played.first { $0.number == number }?.samples }
    }

    func keep(_ samples: [MP4Sample], number: Int) {
        lock.withLock {
            played.removeAll { $0.number == number }
            played.append((number, samples))
            if played.count > Self.capacity { played.removeFirst(played.count - Self.capacity) }
        }
    }
}
