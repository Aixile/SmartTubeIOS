import Foundation
import Testing

@testable import SmartTubeIOSCore

private enum CommentFixture {
    static func continuation(_ token: String) -> [String: Any] {
        ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": token]]]]
    }
    static func thread(_ id: String, children: [[String: Any]] = []) -> [String: Any] {
        var thread: [String: Any] = [
            "commentViewModel": ["commentViewModel": ["commentId": id, "commentKey": "entity-" + id]]
        ]
        if !children.isEmpty { thread["replies"] = ["commentRepliesRenderer": ["subThreads": children]] }
        return ["commentThreadRenderer": thread]
    }
    static func entity(_ id: String) -> [String: Any] {
        [
            "entityKey": "entity-" + id,
            "payload": [
                "commentEntityPayload": [
                    "properties": [
                        "commentId": id, "content": ["content": "Text " + id], "publishedTime": "1 day ago",
                    ],
                    "author": ["displayName": "Author " + id, "avatarThumbnailUrl": "//example.invalid/avatar"],
                    "toolbar": ["likeCountNotliked": "12", "replyCount": "2"],
                ]
            ],
        ]
    }
    static func page(newest: Bool = false) -> [String: Any] {
        let items: [[String: Any]] =
            newest
            ? [thread("new"), continuation("new-more")]
            : [
                thread("b"),
                thread(
                    "a",
                    children: [thread("child", children: [continuation("grandchildren")]), continuation("reply-more")]),
                continuation("root-more"),
            ]
        let header: [String: Any] = [
            "commentsHeaderRenderer": [
                "sortMenu": [
                    "sortFilterSubMenuRenderer": [
                        "subMenuItems": [
                            [
                                "title": "Top comments", "selected": !newest,
                                "serviceEndpoint": ["continuationCommand": ["token": "top"]],
                            ],
                            [
                                "title": "Newest first", "selected": newest,
                                "serviceEndpoint": ["continuationCommand": ["token": "newest"]],
                            ],
                        ]
                    ]
                ]
            ]
        ]
        return [
            "onResponseReceivedEndpoints": [
                ["reloadContinuationItemsCommand": ["continuationItems": [header]]],
                ["reloadContinuationItemsCommand": ["continuationItems": items]],
            ],
            "frameworkUpdates": ["entityBatchUpdate": ["mutations": ["child", "orphan", "a", "new", "b"].map(entity)]],
        ]
    }
}

private final class CommentsFixtureProtocol: URLProtocol, @unchecked Sendable {
    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody
        if data == nil, let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4096)
            var body = Data()
            while stream.hasBytesAvailable {
                let count = stream.read(&bytes, maxLength: bytes.count)
                if count <= 0 { break }
                body.append(contentsOf: bytes.prefix(count))
            }
            data = body
        }
        let body = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let token = body["continuation"] as? String
        let json: [String: Any]
        if token == nil {
            let panelSort = body["videoId"] as? String == "panel-sort"
            let sortHeader: [String: Any] = [
                "engagementPanelTitleHeaderRenderer": [
                    "menu": [
                        "sortFilterSubMenuRenderer": [
                            "subMenuItems": [
                                ["selected": true, "serviceEndpoint": ["continuationCommand": ["token": "panel-top"]]],
                                [
                                    "selected": false,
                                    "serviceEndpoint": ["continuationCommand": ["token": "panel-newest"]],
                                ],
                            ]
                        ]
                    ]
                ]
            ]
            json = [
                "engagementPanels": [
                    [
                        "engagementPanelSectionListRenderer": [
                            "panelIdentifier": "engagement-panel-comments-section",
                            "header": panelSort ? sortHeader : [:],
                            "content": CommentFixture.continuation("initial"),
                        ]
                    ]
                ]
            ]
        } else if token == "failure" {
            json = ["error": ["message": "fixture failure"]]
        } else if token == "panel-newest" || token == "panel-top" {
            var page = CommentFixture.page(newest: token == "panel-newest")
            page["onResponseReceivedEndpoints"] = (page["onResponseReceivedEndpoints"] as? [[String: Any]])?.dropFirst()
                .map { $0 }
            json = page
        } else {
            json = CommentFixture.page(newest: token == "newest")
        }
        guard let url = request.url,
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil),
            let output = try? JSONSerialization.data(withJSONObject: json)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: output)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("YouTube comment threads and sorting")
struct CommentThreadsTests {
    @Test("Entity mutations are resolved in renderer order and nested threads retain their own continuation")
    func nestedEntities() async throws {
        let page = await InnerTubeAPI().parseCommentsPage(from: CommentFixture.page())
        #expect(page.comments.map(\.id) == ["b", "a"])
        #expect(page.continuation == "root-more")
        let parent = try #require(page.comments.last)
        #expect(parent.text == "Text a")
        #expect(parent.likeCount == "12")
        #expect(parent.replyCount == "2")
        #expect(parent.authorAvatarURL?.scheme == "https")
        #expect(parent.repliesContinuation == "reply-more")
        #expect(parent.replies.map(\.id) == ["child"])
        #expect(parent.replies.first?.repliesContinuation == "grandchildren")
        #expect(page.selectedSort == .top)
        #expect(page.sortTokens[.newest] == "newest")
    }

    @Test("Legacy reply lists and page tokens do not get flattened into the top-level feed")
    func legacy() async throws {
        let json: [String: Any] = [
            "continuationContents": [
                "itemSectionContinuation": [
                    "contents": [
                        [
                            "commentThreadRenderer": [
                                "comment": [
                                    "commentRenderer": [
                                        "commentId": "legacy", "contentText": ["simpleText": "Old format"],
                                        "replyCount": 3,
                                    ]
                                ],
                                "replies": [
                                    "commentRepliesRenderer": [
                                        "contents": [CommentFixture.continuation("legacy-replies")]
                                    ]
                                ],
                            ]
                        ]
                    ],
                    "continuations": [["nextContinuationData": ["continuation": "legacy-next"]]],
                ]
            ]
        ]
        let page = await InnerTubeAPI().parseCommentsPage(from: json)
        #expect(page.comments.count == 1)
        #expect(page.comments.first?.text == "Old format")
        #expect(page.comments.first?.repliesContinuation == "legacy-replies")
        #expect(page.continuation == "legacy-next")
    }

    @Test("Newest follows the server sort endpoint rather than locally reordering the first page")
    func serverSort() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CommentsFixtureProtocol.self]
        let api = InnerTubeAPI(authToken: nil, session: URLSession(configuration: config))
        let page = try await api.fetchCommentsPage(videoId: "fixture", sort: .newest)
        #expect(page.selectedSort == .newest)
        #expect(page.comments.map(\.id) == ["new"])
        #expect(page.continuation == "new-more")
        await #expect(throws: (any Error).self) { try await api.fetchCommentsContinuation(token: "failure") }
    }

    @Test("Engagement-panel sorting comes from the watch-page header when continuation headers omit the menu")
    func panelSort() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CommentsFixtureProtocol.self]
        let api = InnerTubeAPI(authToken: nil, session: URLSession(configuration: config))
        let newest = try await api.fetchCommentsPage(videoId: "panel-sort", sort: .newest)
        #expect(newest.selectedSort == .newest)
        #expect(newest.comments.map(\.id) == ["new"])
        #expect(newest.continuation == "new-more")
        let top = try await api.fetchCommentsPage(videoId: "panel-sort", sort: .top)
        #expect(top.selectedSort == .top)
        #expect(top.comments.map(\.id) == ["b", "a"])
    }
}
