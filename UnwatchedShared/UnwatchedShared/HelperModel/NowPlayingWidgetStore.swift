//
//  NowPlayingWidgetStore.swift
//  UnwatchedShared
//

import CryptoKit
import Foundation

public enum NowPlayingWidgetStore {
    public static let kind = "com.unwatched.nowPlayingWidget"
    public static let premiumUrl = URL(string: "unwatched://premium")

    public static let artworkPixelSize: CGFloat = 720
    private static let artworkUrlKey = "nowPlayingWidgetArtworkUrl\(Int(artworkPixelSize))"

    private static let readableWhileLocked: Data.WritingOptions = [
        .atomic, .completeFileProtectionUntilFirstUserAuthentication
    ]

    private static var artworkFile: URL? { file("nowPlayingWidgetArtwork.jpg") }

    /// `UserDefaults` may reach the widget late.
    private static var stateFile: URL? { file("nowPlayingWidgetState.json") }

    private static func file(_ name: String) -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: DataProvider.appGroupIdentifier)?
            .appending(path: name)
    }

    public static func load() -> NowPlayingWidgetState? {
        stateFile
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(NowPlayingWidgetState.self, from: $0) }
    }

    public static func save(_ state: NowPlayingWidgetState?) {
        guard let stateFile else { return }
        guard let state else {
            try? FileManager.default.removeItem(at: stateFile)
            return
        }
        do {
            try JSONEncoder().encode(state).write(to: stateFile, options: readableWhileLocked)
        } catch {
            Log.player.error("now playing widget: saving failed: \(error.localizedDescription)")
        }
    }

    public static func artwork(for url: URL?) -> Data? {
        guard let url, let artworkFile, hasArtwork(for: url) else { return nil }
        return try? Data(contentsOf: artworkFile)
    }

    public static func hasArtwork(for url: URL) -> Bool {
        UserDefaults.appGroup.string(forKey: artworkUrlKey) == url.absoluteString
    }

    public static func saveArtwork(_ data: Data, for url: URL) throws {
        guard let artworkFile else { return }
        try data.write(to: artworkFile, options: readableWhileLocked)
        UserDefaults.appGroup.set(url.absoluteString, forKey: artworkUrlKey)
    }

    // MARK: - Queue artwork

    private static var queueArtworkFolder: URL? { file("nowPlayingWidgetQueue") }

    private static func queueArtworkFile(for url: URL) -> URL? {
        let name = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return queueArtworkFolder?.appending(path: "\(name).jpg")
    }

    public static func queueArtwork(for url: URL) -> Data? {
        queueArtworkFile(for: url).flatMap { try? Data(contentsOf: $0) }
    }

    public static func hasQueueArtwork(for url: URL) -> Bool {
        queueArtworkFile(for: url).map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    public static func saveQueueArtwork(_ data: Data, for url: URL) throws {
        guard let queueArtworkFolder, let file = queueArtworkFile(for: url) else { return }
        try FileManager.default.createDirectory(at: queueArtworkFolder, withIntermediateDirectories: true)
        try data.write(to: file, options: readableWhileLocked)
    }

    public static func removeQueueArtwork(except urls: [URL]) {
        guard let queueArtworkFolder,
              let files = try? FileManager.default.contentsOfDirectory(
                at: queueArtworkFolder,
                includingPropertiesForKeys: nil
              ) else { return }
        let kept = Set(urls.compactMap { queueArtworkFile(for: $0)?.lastPathComponent })
        for file in files where !kept.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
