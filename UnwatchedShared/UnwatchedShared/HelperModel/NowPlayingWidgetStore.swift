//
//  NowPlayingWidgetStore.swift
//  UnwatchedShared
//

import Foundation

public enum NowPlayingWidgetStore {
    public static let kind = "com.unwatched.nowPlayingWidget"
    public static let playerUrl = URL(string: "unwatched://player")

    private static let stateKey = "nowPlayingWidgetState"
    private static let artworkUrlKey = "nowPlayingWidgetArtworkUrl"

    private static var artworkFile: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: DataProvider.appGroupIdentifier)?
            .appending(path: "nowPlayingWidgetArtwork.jpg")
    }

    public static func load() -> NowPlayingWidgetState? {
        UserDefaults.appGroup.data(forKey: stateKey)
            .flatMap { try? JSONDecoder().decode(NowPlayingWidgetState.self, from: $0) }
    }

    public static func save(_ state: NowPlayingWidgetState?) {
        UserDefaults.appGroup.set(state.flatMap { try? JSONEncoder().encode($0) }, forKey: stateKey)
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
        // readable while locked
        try data.write(to: artworkFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        UserDefaults.appGroup.set(url.absoluteString, forKey: artworkUrlKey)
    }
}
