//
//  LikeButtonParser.swift
//  UnwatchedShared
//

import Foundation

enum LikeButtonParser {
    struct Button: Sendable {
        var status: LikeStatus
        var likeParams: String?
        var removeLikeParams: String?
    }

    enum ParseError: Error {
        case noLikeButton
    }

    static func parse(_ body: String) throws -> Button {
        let json = try JSONSerialization.jsonObject(with: Data(body.utf8))
        guard let likeButton = JSONSearch.first("segmentedLikeDislikeButtonViewModel", in: json)
                .flatMap({ JSONSearch.first("likeButtonViewModel", in: $0) }),
              let entity = JSONSearch.first("likeStatusEntity", in: likeButton) as? [String: Any] else {
            throw ParseError.noLikeButton
        }
        var button = Button(status: status(entity["likeStatus"] as? String))
        for endpoint in JSONSearch.all("likeEndpoint", in: likeButton) {
            guard let endpoint = endpoint as? [String: Any] else { continue }
            button.likeParams = button.likeParams ?? endpoint["likeParams"] as? String
            button.removeLikeParams = button.removeLikeParams ?? endpoint["removeLikeParams"] as? String
        }
        return button
    }

    private static func status(_ value: String?) -> LikeStatus {
        switch value {
        case "LIKE": .like
        case "DISLIKE": .dislike
        default: .none
        }
    }
}
