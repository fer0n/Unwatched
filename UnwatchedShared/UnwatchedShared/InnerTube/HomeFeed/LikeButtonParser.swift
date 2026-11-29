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
        guard let likeButton = first("segmentedLikeDislikeButtonViewModel", in: json)
                .flatMap({ first("likeButtonViewModel", in: $0) }),
              let entity = first("likeStatusEntity", in: likeButton) as? [String: Any] else {
            throw ParseError.noLikeButton
        }
        var button = Button(status: status(entity["likeStatus"] as? String))
        for endpoint in all("likeEndpoint", in: likeButton) {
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

    private static func first(_ key: String, in object: Any) -> Any? {
        if let dict = object as? [String: Any] {
            if let value = dict[key] { return value }
            for value in dict.values {
                if let found = first(key, in: value) { return found }
            }
        } else if let array = object as? [Any] {
            for value in array {
                if let found = first(key, in: value) { return found }
            }
        }
        return nil
    }

    private static func all(_ key: String, in object: Any) -> [Any] {
        if let dict = object as? [String: Any] {
            return (dict[key].map { [$0] } ?? []) + dict.values.flatMap { all(key, in: $0) }
        } else if let array = object as? [Any] {
            return array.flatMap { all(key, in: $0) }
        }
        return []
    }
}
