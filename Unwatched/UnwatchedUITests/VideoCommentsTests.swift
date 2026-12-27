//
//  VideoCommentsTests.swift
//  UnwatchedUITests
//

import XCTest
@testable import UnwatchedShared

final class VideoCommentsTests: XCTestCase {
    private func json(_ text: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    // MARK: - Stats

    func testStatsComeFromTheTextsWhenTheNumberFieldsAreUnset() throws {
        let stats = InnerTubeAPI.parseVideoStats(from: try json("""
        {
          "contents": {"results": [
            {"videoViewCountRenderer": {
              "viewCount": {"simpleText": "452,835,091 views"},
              "shortViewCount": {"simpleText": "452M views"},
              "originalViewCount": "0"
            }},
            {"likeButtonViewModel": {"buttonViewModel": {
              "title": "20M",
              "accessibilityText": "like this video along with 20,212,314 other people"
            }}},
            {"itemSectionRenderer": {
              "sectionIdentifier": "comment-item-section",
              "contents": [{"continuationItemRenderer": {"continuationEndpoint": {
                "continuationCommand": {"token": "first"}
              }}}]
            }}
          ]},
          "engagementPanels": [
            {"engagementPanelSectionListRenderer": {
              "panelIdentifier": "engagement-panel-comments-section",
              "header": {"engagementPanelTitleHeaderRenderer": {"contextualInfo": {"runs": [{"text": "10M"}]}}}
            }}
          ]
        }
        """))
        XCTAssertEqual(stats, VideoStats(
            viewCount: 452_835_091, likeCount: 20_212_314, commentCount: 10_000_000, commentsToken: "first"
        ))
    }

    func testNoLikesAndNoTokenWhenHiddenOrTurnedOff() throws {
        let stats = InnerTubeAPI.parseVideoStats(from: try json("""
        {"contents": [
          {"videoViewCountRenderer": {"viewCount": {"runs": [{"text": "1,234"}, {"text": " watching now"}]}}},
          {"likeButtonViewModel": {"buttonViewModel": {"title": "Like", "accessibilityText": "I like this"}}},
          {"itemSectionRenderer": {
            "sectionIdentifier": "comment-item-section",
            "contents": [{"messageRenderer": {"text": {"runs": [{"text": "Comments are turned off. "}]}}}]
          }}
        ]}
        """))
        XCTAssertEqual(stats, VideoStats())
    }

    // MARK: - Comments

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func mutations(_ id: String, likes: String, replies: String, hearted: Bool = false) -> String {
        """
        {"payload": {"commentEntityPayload": {
          "key": "key-\(id)",
          "properties": {
            "commentId": "\(id)", "content": {"content": " Text \(id)"}, "publishedTime": "2 years ago (edited)"
          },
          "author": {
            "displayName": "@\(id)", "avatarThumbnailUrl": "https://example.com/\(id)", "isCreator": \(hearted)
          },
          "toolbar": {"likeCountNotliked": "\(likes)", "replyCount": "\(replies)"}
        }}},
        {"payload": {"engagementToolbarStateEntityPayload": {
          "key": "state-\(id)", "heartState": "TOOLBAR_HEART_STATE_\(hearted ? "HEARTED" : "UNHEARTED")"
        }}}
        """
    }

    func testThreadsKeepTheirOrderAndPageTokensApartFromReplyTokens() throws {
        let page = try XCTUnwrap(InnerTubeAPI.parseComments(from: json("""
        {
          "onResponseReceivedEndpoints": [
            {"reloadContinuationItemsCommand": {"continuationItems": [{"commentsHeaderRenderer": {}}]}},
            {"reloadContinuationItemsCommand": {"continuationItems": [
              {"commentThreadRenderer": {
                "commentViewModel": {"commentViewModel": {
                  "commentKey": "key-b", "toolbarStateKey": "state-b", "pinnedText": "Pinned by @b"
                }},
                "replies": {"commentRepliesRenderer": {"contents": [{"continuationItemRenderer": {
                  "continuationEndpoint": {"continuationCommand": {"token": "replies-b"}}
                }}]}}
              }},
              {"commentThreadRenderer": {
                "commentViewModel": {"commentViewModel": {"commentKey": "key-a", "toolbarStateKey": "state-a"}}
              }},
              {"commentThreadRenderer": {"commentViewModel": {"commentViewModel": {"commentKey": "missing"}}}},
              {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "next"}}}}
            ]}}
          ],
          "frameworkUpdates": {"entityBatchUpdate": {"mutations": [
            \(mutations("a", likes: "", replies: "")),
            \(mutations("b", likes: "78K", replies: "807", hearted: true))
          ]}}
        }
        """), now: now))

        XCTAssertEqual(page.nextPageToken, "next")
        XCTAssertEqual(page.comments.map(\.id), ["b", "a"])
        let date = Calendar.current.date(byAdding: .year, value: -2, to: now)
        XCTAssertEqual(page.comments[0], VideoComment(
            id: "b", text: "Text b", author: "@b", avatarUrl: URL(string: "https://example.com/b"),
            publishedDate: date, likeCount: 78_000, replyCount: 807, repliesToken: "replies-b",
            isPinned: true, isHearted: true, isCreator: true
        ))
        XCTAssertEqual(page.comments[1], VideoComment(
            id: "a", text: "Text a", author: "@a", avatarUrl: URL(string: "https://example.com/a"),
            publishedDate: date
        ))
    }

    func testRepliesAreBareItemsWithAMoreButton() throws {
        let page = try XCTUnwrap(InnerTubeAPI.parseComments(from: json("""
        {
          "onResponseReceivedEndpoints": [{"appendContinuationItemsAction": {"continuationItems": [
            {"commentViewModel": {"commentKey": "key-r"}},
            {"continuationItemRenderer": {"button": {"buttonRenderer": {"command": {
              "continuationCommand": {"token": "more"}
            }}}}}
          ]}}],
          "frameworkUpdates": {"entityBatchUpdate": {"mutations": [\(mutations("r", likes: "3.3K", replies: ""))]}}
        }
        """)))
        XCTAssertEqual(page.comments.map(\.id), ["r"])
        XCTAssertEqual(page.comments.first?.likeCount, 3_300)
        XCTAssertEqual(page.nextPageToken, "more")
    }

    func testAResponseWithoutAListIsNoPage() {
        XCTAssertNil(InnerTubeAPI.parseComments(from: [:]))
    }

    // MARK: - Rating

    func testRatingUsesTheActionsOfTheRightComment() throws {
        let neutral = try CommentActionsParser.parse(
            ratingBody(likeState: "TOOLBAR_LIKE_STATE_INDIFFERENT"), commentId: "b"
        )
        XCTAssertEqual(neutral.status, .none)
        XCTAssertEqual(neutral.action(for: .like), "like-b")
        XCTAssertEqual(neutral.action(for: .dislike), "dislike-b")

        let disliked = try CommentActionsParser.parse(
            ratingBody(likeState: "TOOLBAR_LIKE_STATE_DISLIKED"), commentId: "b"
        )
        XCTAssertEqual(disliked.status, .dislike)
        XCTAssertEqual(disliked.action(for: .none), "undislike-b")

        let threaded = try CommentActionsParser.parse(ratingBody(likeState: ""), commentId: "a")
        XCTAssertEqual(threaded.status, .like)
        XCTAssertEqual(threaded.action(for: .none), "unlike-a")

        XCTAssertEqual(threaded.replyParams, "reply-a")
        XCTAssertEqual(threaded.deleteAction, "delete-a")
        XCTAssertEqual(neutral.replyParams, "reply-b")
        XCTAssertNil(neutral.deleteAction)

        XCTAssertThrowsError(try CommentActionsParser.parse(ratingBody(likeState: ""), commentId: "c"))
    }

    func testOnlyAStatusOtherThanSucceededIsRejected() {
        XCTAssertFalse(CommentActionsParser.isRejected(#"{"actionResults": [{"status": "STATUS_SUCCEEDED"}]}"#))
        XCTAssertTrue(CommentActionsParser.isRejected(#"{"actionResults": [{"status": "STATUS_FAILED"}]}"#))
        XCTAssertTrue(CommentActionsParser.isRejected("not json"))
    }

    func testPostedCommentIsReadFromTheResponse() throws {
        let body = """
        {
          "actionResult": {"status": "STATUS_SUCCEEDED"},
          "actions": [{"createCommentAction": {"contents": {"commentThreadRenderer": {
            "commentViewModel": {"commentViewModel": {"commentKey": "key-n"}}
          }}}}],
          "frameworkUpdates": {"entityBatchUpdate": {"mutations": [\(mutations("n", likes: "", replies: ""))]}}
        }
        """
        let posted = try XCTUnwrap(CommentActionsParser.postedComment(in: body))
        XCTAssertEqual(posted.id, "n")
        XCTAssertEqual(posted.text, "Text n")
        XCTAssertTrue(CommentActionsParser.hasStatus(body))
        XCTAssertNil(CommentActionsParser.postedComment(in: "{}"))
        XCTAssertFalse(CommentActionsParser.hasStatus("{}"))
    }

    func testOwnHandleIsReadFromTheAccountMenu() {
        let body = #"{"header": {"activeAccountHeaderRenderer": {"channelHandle": {"simpleText": "@me"}}}}"#
        XCTAssertEqual(CommentActionsParser.ownHandle(in: body), "@me")
        XCTAssertNil(CommentActionsParser.ownHandle(in: #"{"channelHandle": {"simpleText": "@other"}}"#))
    }

    func testCreateParamsAreOnlyThereWhenSignedIn() {
        let body = #"{"header": {"submitButton": {"createCommentEndpoint": {"createCommentParams": "create"}}}}"#
        XCTAssertEqual(CommentActionsParser.createParams(in: body), "create")
        XCTAssertNil(CommentActionsParser.createParams(in: "{}"))
    }

    // MARK: - Live

    /// Rating loads the comment again this way; signed out it comes without the actions
    func testALinkedCommentCanBeFoundAgain() async throws {
        try requireNetworkTests()
        let api = InnerTubeAPI()
        let youtubeId = "dQw4w9WgXcQ"
        let stats = try await api.fetchWatchPage(videoId: youtubeId).stats
        let page = try await api.fetchComments(token: XCTUnwrap(stats.commentsToken))
        let repliesToken = try XCTUnwrap(page.comments.compactMap(\.repliesToken).first)
        let replies = try await api.fetchComments(token: repliesToken).comments
        let reply = try XCTUnwrap(replies.last)
        for comment in [try XCTUnwrap(page.comments.last), reply] {
            var body = await api.makeBody(client: api.webClientContext)
            body["videoId"] = youtubeId
            body["params"] = try XCTUnwrap(comment.linkParams)
            let linked = try await api.post(endpoint: "next", body: body)
            let token = try XCTUnwrap(InnerTubeAPI.parseVideoStats(from: linked).commentsToken)
            let data = try await api.post(
                endpoint: "next", body: api.makeBody(client: api.webClientContext, continuationToken: token)
            )
            let text = try XCTUnwrap(String(bytes: JSONSerialization.data(withJSONObject: data), encoding: .utf8))
            // throws when it isn't there
            XCTAssertEqual(try CommentActionsParser.parse(text, commentId: comment.id), CommentActions(status: .none))
        }
    }

    func testFetchCommentsAndReplies() async throws {
        try requireNetworkTests()
        let api = InnerTubeAPI()
        let stats = try await api.fetchWatchPage(videoId: "dQw4w9WgXcQ").stats
        XCTAssertGreaterThan(stats.viewCount ?? 0, 1_000_000_000)
        XCTAssertGreaterThan(stats.likeCount ?? 0, 1_000_000)
        XCTAssertGreaterThan(stats.commentCount ?? 0, 1_000_000)

        let first = try await api.fetchComments(token: XCTUnwrap(stats.commentsToken))
        XCTAssertGreaterThan(first.comments.count, 5)
        let second = try await api.fetchComments(token: XCTUnwrap(first.nextPageToken))
        XCTAssertTrue(Set(second.comments.map(\.id)).isDisjoint(with: first.comments.map(\.id)))

        let token = try XCTUnwrap(first.comments.compactMap(\.repliesToken).first)
        let replies = try await api.fetchComments(token: token)
        XCTAssertFalse(replies.comments.isEmpty)
    }
}

private extension VideoCommentsTests {
    func ratingBody(likeState: String) -> String {
        func command(_ action: String) -> String {
            "{\"innertubeCommand\": {\"performCommentActionEndpoint\": {\"action\": \"\(action)\"}}}"
        }
        func surface(_ id: String) -> String {
            """
            {"payload": {"engagementToolbarSurfaceEntityPayload": {
              "key": "surface-\(id)",
              "likeCommand": \(command("like-\(id)")), "unlikeCommand": \(command("unlike-\(id)")),
              "dislikeCommand": \(command("dislike-\(id)")), "undislikeCommand": \(command("undislike-\(id)")),
              "replyCommand": {"innertubeCommand": {"createCommentReplyDialogEndpoint": {"dialog": {
                "createCommentReplyEndpoint": {"createReplyParams": "reply-\(id)"}
              }}}},
              "menuCommand": {"items": [
                {"menuNavigationItemRenderer": {
                  "icon": {"iconType": "FLAG"}, "navigationEndpoint": \(command("report-\(id)"))
                }},
                {"menuNavigationItemRenderer": {
                  "icon": {"iconType": "\(id == "a" ? "DELETE" : "EDIT")"},
                  "navigationEndpoint": {"confirmDialogEndpoint": \(command("delete-\(id)"))}
                }}
              ]}
            }}},
            {"payload": {"engagementToolbarStateEntityPayload": {
              "key": "state-\(id)", "likeState": "\(id == "b" ? likeState : "TOOLBAR_LIKE_STATE_LIKED")"
            }}}
            """
        }
        func model(_ id: String) -> String {
            """
            {"commentId": "\(id)", "toolbarSurfaceKey": "surface-\(id)", "toolbarStateKey": "state-\(id)"}
            """
        }
        return """
        {
          "items": [
            {"commentThreadRenderer": {"commentViewModel": {"commentViewModel": \(model("a"))}}},
            {"commentViewModel": \(model("b"))}
          ],
          "mutations": [\(surface("a")), \(surface("b"))]
        }
        """
    }
}
