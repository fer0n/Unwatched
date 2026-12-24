//
//  LibraryFile+Models.swift
//  Unwatched
//

import Foundation
import UnwatchedShared

extension LibraryFile.Media {
    var isPodcast: Bool {
        type.map { $0 == .podcast } ?? PodcastService.isPodcastEpisodeId(id)
    }

    var isListed: Bool {
        list == .queue || list == .inbox
    }

    var wasOnlyInInbox: Bool {
        exported?.list == .inbox && list == .inbox && !isWatchedChanged && !isBookmarkChanged
            && watchedDate == nil && bookmarkedDate == nil
    }

    var isWatchedChanged: Bool {
        Self.isChanged(watched, watchedDate, exported: exported?.watchedDate)
    }

    var isBookmarkChanged: Bool {
        Self.isChanged(bookmarked, bookmarkedDate, exported: exported?.bookmarkedDate)
    }

    private static func isChanged(_ flag: Bool?, _ date: Date?, exported: Date?) -> Bool {
        flag == false || date != exported || (flag == true && exported == nil)
    }

    func wasWatchedThere(since fileDate: Date) -> Bool {
        guard watched ?? (watchedDate != nil) else { return false }
        return exported != nil ? isWatchedChanged : watchedDate.map { $0 > fileDate } ?? true
    }

    var hasState: Bool {
        isListed
            || watched == true || watchedDate != nil
            || bookmarked == true || bookmarkedDate != nil
            || (position ?? 0) > 0
    }

    var isYoutubeId: Bool {
        id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil
    }

    var subscriptionKey: String? {
        LibraryFile.Feed(
            type: isPodcast ? .podcast : .youtube,
            channelId: channelId,
            playlistId: playlistId,
            feedUrl: feedUrl
        ).key
    }

    func makeVideo() -> Video? {
        guard let title else { return nil }
        if isPodcast {
            guard PodcastService.isPodcastEpisodeId(id), mediaUrl != nil else { return nil }
        } else if !isYoutubeId {
            return nil
        }
        return Video(
            title: title,
            url: isPodcast ? url : YoutubeUrlParser.watchUrl(youtubeId: id),
            youtubeId: id,
            thumbnailUrl: thumbnailUrl ?? (isPodcast ? nil : URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")),
            publishedDate: publishedDate,
            youtubeChannelId: isPodcast ? nil : channelId,
            channelTitle: channelTitle,
            duration: duration,
            mediaUrl: isPodcast ? mediaUrl : nil
        )
    }
}

extension LibraryFile.Feed {
    var sendable: SendableSubscription {
        SendableSubscription(
            link: feedUrl.map { PodcastService.secureUrl($0) ?? $0 },
            title: title ?? playlistId ?? channelId ?? feedUrl?.absoluteString ?? "-",
            isPodcast: type == .podcast,
            youtubeChannelId: channelId,
            youtubePlaylistId: playlistId
        )
    }

    var key: String? {
        sendable.duplicateKey
    }
}
