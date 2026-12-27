//
//  InnerTubeAPI+Comments.swift
//  UnwatchedShared
//

import Foundation

extension InnerTubeAPI {
    public func fetchComments(token: String) async throws -> VideoCommentPage {
        let body = makeBody(client: webClientContext, continuationToken: token)
        let data = try await post(endpoint: "next", body: body)
        guard let page = Self.parseComments(from: data) else {
            throw APIError.decodingError("No comments in the response")
        }
        return page
    }

    // MARK: - Stats

    public static func parseVideoStats(from json: [String: Any]) -> VideoStats {
        VideoStats(
            viewCount: viewCount(in: json),
            likeCount: likeCount(in: json),
            commentCount: commentCount(in: json),
            commentsToken: commentsToken(in: json)
        )
    }

    // `originalViewCount` is "0" for some videos
    private static func viewCount(in json: [String: Any]) -> Int? {
        guard let renderer = JSONSearch.first("videoViewCountRenderer", in: json) as? [String: Any],
              let text = (renderer["viewCount"] as? [String: Any])?["simpleText"] as? String else { return nil }
        return lockupViewCount(text)
    }

    // the exact number is in the label only: "like this video along with 1,234 other people"
    private static func likeCount(in json: [String: Any]) -> Int? {
        guard let button = JSONSearch.first("likeButtonViewModel", in: json),
              let label = JSONSearch.first("accessibilityText", in: button) as? String,
              let match = label.firstMatch(of: #/along with (\d[\d,]*)/#) else { return nil }
        return Int(match.1.replacingOccurrences(of: ",", with: ""))
    }

    private static func commentCount(in json: [String: Any]) -> Int? {
        let panels = (json["engagementPanels"] as? [[String: Any]] ?? [])
            .compactMap { $0["engagementPanelSectionListRenderer"] as? [String: Any] }
        guard let panel = panels.first(where: {
            $0["panelIdentifier"] as? String == "engagement-panel-comments-section"
        }),
        let header = panel["header"],
        let info = JSONSearch.first("contextualInfo", in: header) as? [String: Any],
        let text = (info["runs"] as? [[String: Any]])?.first?["text"] as? String else { return nil }
        return lockupViewCount(text)
    }

    static func commentsToken(in json: [String: Any]) -> String? {
        guard let contents = json["contents"] else { return nil }
        let section = JSONSearch.all("itemSectionRenderer", in: contents)
            .compactMap { $0 as? [String: Any] }
            .first { $0["sectionIdentifier"] as? String == "comment-item-section" }
        return section.flatMap(continuationToken)
    }

    private static func continuationToken(in object: Any) -> String? {
        (JSONSearch.first("continuationCommand", in: object) as? [String: Any])?["token"] as? String
    }

    // MARK: - Comments

    /// The items only hold keys; the comments themselves are in the entity mutations. Nil without a list of items.
    public static func parseComments(from json: [String: Any], now: Date = .now) -> VideoCommentPage? {
        let lists = (json["onResponseReceivedEndpoints"] as? [[String: Any]] ?? []).compactMap { endpoint in
            let action = endpoint["reloadContinuationItemsCommand"] ?? endpoint["appendContinuationItemsAction"]
            return (action as? [String: Any])?["continuationItems"] as? [[String: Any]]
        }
        guard !lists.isEmpty else { return nil }

        let entities = CommentEntities(json)
        var page = VideoCommentPage(comments: [])
        for item in lists.joined() {
            if let thread = item["commentThreadRenderer"] as? [String: Any] {
                if var comment = entities.comment(for: thread["commentViewModel"], now: now) {
                    comment.repliesToken = thread["replies"].flatMap(continuationToken)
                    page.comments.append(comment)
                }
            } else if let reply = item["commentViewModel"] {
                if let comment = entities.comment(for: reply, now: now) {
                    page.comments.append(comment)
                }
            } else if let next = item["continuationItemRenderer"] {
                page.nextPageToken = continuationToken(in: next)
            }
        }
        return page
    }

    static func parsePostedComment(from json: [String: Any]) -> VideoComment? {
        let entities = CommentEntities(json)
        let comment = JSONSearch.all("commentViewModel", in: json).lazy
            .compactMap { entities.comment(for: $0, now: .now) }
            .first
        guard var comment else { return nil }
        comment.publishedDate = VideoComment.justNow
        return comment
    }
}

private struct CommentEntities {
    private var comments = [String: [String: Any]]()
    private var toolbarStates = [String: [String: Any]]()
    private var surfaces = [String: [String: Any]]()

    init(_ json: [String: Any]) {
        let update = (json["frameworkUpdates"] as? [String: Any])?["entityBatchUpdate"] as? [String: Any]
        for mutation in update?["mutations"] as? [[String: Any]] ?? [] {
            guard let payload = mutation["payload"] as? [String: Any] else { continue }
            if let comment = payload["commentEntityPayload"] as? [String: Any], let key = comment["key"] as? String {
                comments[key] = comment
            } else if let state = payload["engagementToolbarStateEntityPayload"] as? [String: Any],
                      let key = state["key"] as? String {
                toolbarStates[key] = state
            } else if let surface = payload["commentSurfaceEntityPayload"] as? [String: Any],
                      let key = surface["key"] as? String {
                surfaces[key] = surface
            }
        }
    }

    func comment(for viewModel: Any?, now: Date) -> VideoComment? {
        guard var model = viewModel as? [String: Any] else { return nil }
        // nested once more inside a thread
        model = model["commentViewModel"] as? [String: Any] ?? model
        guard let entity = (model["commentKey"] as? String).flatMap({ comments[$0] }),
              let properties = entity["properties"] as? [String: Any],
              let id = properties["commentId"] as? String,
              let text = (properties["content"] as? [String: Any])?["content"] as? String else { return nil }
        let author = entity["author"] as? [String: Any]
        let toolbar = entity["toolbar"] as? [String: Any]
        let state = (model["toolbarStateKey"] as? String).flatMap { toolbarStates[$0] }
        let link = (model["commentSurfaceKey"] as? String)
            .flatMap { surfaces[$0]?["publishedTimeCommand"] }
            .flatMap { JSONSearch.first("watchEndpoint", in: $0) as? [String: Any] }
        return VideoComment(
            id: id,
            // replies start with a space before the mention
            text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            author: author?["displayName"] as? String ?? "",
            avatarUrl: (author?["avatarThumbnailUrl"] as? String).flatMap(URL.init),
            publishedDate: (properties["publishedTime"] as? String).flatMap { Self.date($0, now: now) },
            likeCount: count(toolbar?["likeCountNotliked"]),
            replyCount: count(toolbar?["replyCount"]),
            linkParams: link?["params"] as? String,
            isPinned: model["pinnedText"] != nil,
            isHearted: state?["heartState"] as? String == "TOOLBAR_HEART_STATE_HEARTED",
            isCreator: author?["isCreator"] as? Bool ?? false
        )
    }

    private func count(_ value: Any?) -> Int? {
        (value as? String).flatMap(InnerTubeAPI.lockupViewCount)
    }

    /// "2 years ago (edited)"; calendar based, so the app's own "2y ago" says the same
    private static func date(_ text: String, now: Date) -> Date? {
        guard let match = text.firstMatch(of: #/(\d+) (second|minute|hour|day|week|month|year)s? ago/#),
              let value = Int(match.1) else { return nil }
        let component: Calendar.Component = switch match.2 {
        case "second": .second
        case "minute": .minute
        case "hour": .hour
        case "day": .day
        case "week": .weekOfYear
        case "month": .month
        default: .year
        }
        return Calendar.current.date(byAdding: component, value: -value, to: now)
    }
}
