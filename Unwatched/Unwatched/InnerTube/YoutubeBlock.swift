//
//  YoutubeBlock.swift
//  Unwatched
//

import Foundation
import OSLog
import UnwatchedShared

/// YouTube refusing the native player on one network ("confirm you're not a bot").
struct YoutubeBlock: Codable, Equatable {
    static let lifetime: TimeInterval = 60 * 60

    let since: Date
    let network: String

    var expiresAt: Date { since.addingTimeInterval(Self.lifetime) }

    func applies(on network: String?, now: Date = .now) -> Bool {
        (network == nil || network == self.network) && now >= since && now < expiresAt
    }
}

@MainActor @Observable
final class YoutubeBlockStore {
    static let shared = YoutubeBlockStore()

    private static let defaultsKey = "youtubeBlock"

    private(set) var block: YoutubeBlock?

    private init() {
        block = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(YoutubeBlock.self, from: $0) }
    }

    var blockOnCurrentNetwork: YoutubeBlock? {
        guard let block, block.applies(on: NetworkCost.networkId) else { return nil }
        return block
    }

    var isActive: Bool { blockOnCurrentNetwork != nil }

    func record() {
        Log.player.notice("YouTube blocks the native player, not picking it for \(Int(YoutubeBlock.lifetime / 60)) min")
        store(YoutubeBlock(since: .now, network: NetworkCost.networkId ?? ""))
        AVPlayerPrefetchManager.shared.cancelAll()
    }

    func clear() {
        guard block != nil else { return }
        Log.player.info("YouTube block cleared")
        store(nil)
    }

    private func store(_ newBlock: YoutubeBlock?) {
        block = newBlock
        UserDefaults.standard.set(newBlock.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.defaultsKey)
    }
}
