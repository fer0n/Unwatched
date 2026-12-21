//
//  QueueStack+UI.swift
//  Unwatched
//

import SwiftUI
import UnwatchedShared

extension QueueStack {
    var autoFillSource: Subscription? {
        if isAutoFilling { return subscription }
        return QueueStackService.commonSubscription(of: self).flatMap { $0.canAutoFill ? $0 : nil }
    }

    /// The channel whose videos it can keep together.
    var autoStackSource: Subscription? {
        let source = subscription ?? QueueStackService.commonSubscription(of: self)
        return source.flatMap { $0.isWatchLater ? nil : $0 }
    }
}

private extension Subscription {
    var canAutoFill: Bool {
        guard !isWatchLater else { return false }
        if isPodcast { return link != nil }
        return SubscriptionVideoListVM.Source(self) != nil
    }
}

extension QueueStackOrder {
    var title: LocalizedStringKey {
        switch self {
        case .manual: "stackOrderManual"
        case .oldestFirst: "stackOrderOldestFirst"
        case .newestFirst: "stackOrderNewestFirst"
        }
    }

    var systemImage: String {
        switch self {
        case .manual: "hand.draw"
        case .oldestFirst: "arrow.down"
        case .newestFirst: "arrow.up"
        }
    }
}
