//
//  NowPlayingWidgetStore.swift
//  UnwatchedShared
//

import Foundation

public enum NowPlayingWidgetStore {
    public static let kind = "com.unwatched.nowPlayingWidget"
    public static let premiumUrl = URL(string: "unwatched://premium")

    private static let artworkUrlKey = "nowPlayingWidgetArtworkUrl"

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
}
