//
//  CommentActionsParser.swift
//  UnwatchedShared
//

import Foundation

/// The signed-in account's rating of a comment, and what to send to change it, reply or delete
struct CommentActions: Sendable, Equatable {
    var status: LikeStatus
    var likeAction: String?
    var unlikeAction: String?
    var dislikeAction: String?
    var undislikeAction: String?
    var replyParams: String?
    /// Only for the account's own comments
    var deleteAction: String?

    func action(for target: LikeStatus) -> String? {
        switch target {
        case .like: likeAction
        case .dislike: dislikeAction
        case .none: status == .dislike ? undislikeAction : unlikeAction
        }
    }
}

enum CommentActionsParser {
    enum ParseError: Error {
        case noComment
    }

    static func parse(_ body: String, commentId: String) throws -> CommentActions {
        let json = try JSONSerialization.jsonObject(with: Data(body.utf8))
        let payloads = JSONSearch.all("payload", in: json).compactMap { $0 as? [String: Any] }
        func entity(_ name: String, key: Any?) -> [String: Any]? {
            guard let key = key as? String else { return nil }
            return payloads.lazy.compactMap { $0[name] as? [String: Any] }.first { $0["key"] as? String == key }
        }
        // nested in itself inside a thread, and only the inner one has the id
        guard let model = models(in: json).first(where: { $0["commentId"] as? String == commentId }),
              let surface = entity("engagementToolbarSurfaceEntityPayload", key: model["toolbarSurfaceKey"]) else {
            throw ParseError.noComment
        }
        let state = entity("engagementToolbarStateEntityPayload", key: model["toolbarStateKey"])
        func action(_ command: String) -> String? {
            surface[command].flatMap { performAction(in: $0) }
        }
        let reply = JSONSearch.first("createCommentReplyEndpoint", in: surface) as? [String: Any]
        let deleteItem = JSONSearch.all("menuNavigationItemRenderer", in: surface).first {
            (JSONSearch.first("icon", in: $0) as? [String: Any])?["iconType"] as? String == "DELETE"
        }
        return CommentActions(
            status: status(state?["likeState"] as? String),
            likeAction: action("likeCommand"),
            unlikeAction: action("unlikeCommand"),
            dislikeAction: action("dislikeCommand"),
            undislikeAction: action("undislikeCommand"),
            replyParams: reply?["createReplyParams"] as? String,
            deleteAction: deleteItem.flatMap(performAction)
        )
    }

    static func createParams(in body: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) else { return nil }
        let endpoint = JSONSearch.first("createCommentEndpoint", in: json) as? [String: Any]
        return endpoint?["createCommentParams"] as? String
    }

    static func ownHandle(in body: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)),
              let header = JSONSearch.first("activeAccountHeaderRenderer", in: json),
              let handle = JSONSearch.first("channelHandle", in: header) as? [String: Any] else { return nil }
        let text = handle["simpleText"] as? String
            ?? (handle["runs"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        return text.flatMap { $0.hasPrefix("@") ? $0 : nil }
    }

    static func postedComment(in body: String) -> VideoComment? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else { return nil }
        return InnerTubeAPI.parsePostedComment(from: json)
    }

    static func hasStatus(_ body: String) -> Bool {
        !statuses(in: body).isEmpty
    }

    /// Whether YouTube turned the action down, although the request itself went through
    static func isRejected(_ body: String) -> Bool {
        statuses(in: body).contains { $0 != "STATUS_SUCCEEDED" }
    }

    private static func statuses(in body: String) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any] else {
            return ["unreadable"]
        }
        return [json["actionResults"], json["actionResult"]].compactMap { $0 }
            .flatMap { JSONSearch.all("status", in: $0) }
            .map { $0 as? String ?? "" }
    }

    private static func performAction(in object: Any) -> String? {
        (JSONSearch.first("performCommentActionEndpoint", in: object) as? [String: Any])?["action"] as? String
    }

    private static func models(in object: Any) -> [[String: Any]] {
        JSONSearch.all("commentViewModel", in: object).flatMap { model -> [[String: Any]] in
            guard let model = model as? [String: Any] else { return [] }
            return [model] + ((model["commentViewModel"] as? [String: Any]).map { [$0] } ?? [])
        }
    }

    private static func status(_ value: String?) -> LikeStatus {
        switch value {
        case "TOOLBAR_LIKE_STATE_LIKED": .like
        case "TOOLBAR_LIKE_STATE_DISLIKED": .dislike
        default: .none
        }
    }
}
