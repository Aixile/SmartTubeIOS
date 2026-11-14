import Foundation
import Testing

@testable import SmartTubeIOSCore

private func newsTile(_ id: String) -> [String: Any] {
    [
        "tileRenderer": [
            "contentType": "TILE_CONTENT_TYPE_VIDEO",
            "onSelectCommand": ["watchEndpoint": ["videoId": id]],
            "metadata": ["tileMetadataRenderer": ["title": ["simpleText": id]]],
        ]
    ]
}

private func newsShelf(_ title: String, ids: [String], token: String? = nil) -> [String: Any] {
    var list: [String: Any] = ["items": ids.map(newsTile)]
    if let token { list["continuations"] = [["nextContinuationData": ["continuation": token]]] }
    return [
        "shelfRenderer": [
            "headerRenderer": [
                "shelfHeaderRenderer": [
                    "avatarLockup": [
                        "avatarLockupRenderer": [
                            "title": ["runs": [["text": title]]]
                        ]
                    ]
                ]
            ],
            "content": ["horizontalListRenderer": list],
        ]
    ]
}

@Suite("TV feed shelves")
struct TVFeedRowsTests {
    @Test("Named TV shelves preserve order and distinguish shelf pagination from feed pagination")
    func namedShelves() async {
        let response: [String: Any] = [
            "contents": [
                "sectionListRenderer": [
                    "contents": [
                        newsShelf("Live now: News", ids: ["live-1", "live-2"], token: "shelf-only"),
                        ["adSlotRenderer": newsShelf("Advertisement", ids: ["ad"])],
                        newsShelf("Empty", ids: []),
                        newsShelf("Top news", ids: ["story-1"]),
                    ],
                    "continuations": [["nextContinuationData": ["continuation": "feed-next"]]],
                ]
            ]
        ]
        let rows = await InnerTubeAPI().parseVideoGroupRowsForTesting(response)
        #expect(rows.map(\.title) == ["Live now: News", "Top news"])
        #expect(rows.map { $0.videos.map(\.id) } == [["live-1", "live-2"], ["story-1"]])
        #expect(rows.allSatisfy { $0.layout == .row })
        #expect(rows.first?.nextPageToken == nil)
        #expect(rows.first?.shelfContinuationToken == "shelf-only")
        #expect(rows.last?.nextPageToken == "feed-next")
    }

    @Test("Recommended shows resolve the episode and creator instead of treating the episode as its channel")
    func recommendedShowMetadata() async throws {
        let tile: [String: Any] = [
            "tileRenderer": [
                "contentType": "TILE_CONTENT_TYPE_VIDEO", "contentId": "episode",
                "onSelectCommand": [
                    "browseEndpoint": [
                        "browseId": "VLPL-show",
                        "pageAnimation": ["preloadPageConfig": ["ghostState": "GHOST_STATE_EPISODIC_SHOW_PAGE"]],
                    ]
                ],
                "metadata": [
                    "tileMetadataRenderer": [
                        "title": ["simpleText": "Show collection"],
                        "lines": ["Episode title", "AI 101 "].map { text in
                            ["lineRenderer": ["items": [["lineItemRenderer": ["text": ["simpleText": text]]]]]]
                        },
                    ]
                ],
                "onLongPressCommand": [
                    "showMenuCommand": [
                        "menu": [
                            "menuRenderer": [
                                "items": [
                                    [
                                        "menuNavigationItemRenderer": [
                                            "navigationEndpoint": ["browseEndpoint": ["browseId": "VLPL-show"]]
                                        ]
                                    ],
                                    [
                                        "menuNavigationItemRenderer": [
                                            "navigationEndpoint": ["browseEndpoint": ["browseId": "UC-creator"]]
                                        ]
                                    ],
                                ]
                            ]
                        ]
                    ]
                ],
            ]
        ]
        let group = try await InnerTubeAPI().parseVideoGroupForTesting(tile, title: "Recommended shows")
        let video = try #require(group.videos.first)
        #expect(video.id == "episode")
        #expect(video.title == "Episode title")
        #expect(video.channelTitle == "AI 101")
        #expect(video.channelId == "UC-creator")
        #expect(video.viewCount == nil)
        #expect(video.publicationLabel == nil)
    }

    @Test("A horizontal shelf continuation cannot restart the whole feed")
    func shelfTokenStaysLocal() async {
        let rows = await InnerTubeAPI().parseVideoGroupRowsForTesting(
            newsShelf("World news", ids: ["story"], token: "shelf-only"))
        #expect(rows.count == 1)
        #expect(rows.first?.nextPageToken == nil)
        #expect(rows.first?.shelfContinuationToken == "shelf-only")
    }

    @Test("Flat browse results still work when a response has no shelves")
    func flatFallback() async {
        let rows = await InnerTubeAPI().parseVideoGroupRowsForTesting(["contents": [newsTile("flat")]])
        #expect(rows.flatMap(\.videos).map(\.id) == ["flat"])
    }

    @Test("News preserves editorial shelves and forwards opaque pagination tokens")
    @MainActor func newsPagination() async {
        let api = MockInnerTubeAPI()
        api.newsRowsHandler = { token in
            if token == nil {
                return [
                    VideoGroup(title: "Live news", videos: [Video(id: "live", title: "Live", channelTitle: "News")]),
                    VideoGroup(
                        title: "Top news", videos: [Video(id: "top", title: "Top", channelTitle: "News")],
                        nextPageToken: "next"),
                ]
            }
            return [
                VideoGroup(
                    title: "World news", videos: [Video(id: "world", title: "World", channelTitle: "News")],
                    nextPageToken: "next")
            ]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .news))
        model.loadContent()
        await yieldUntil { model.videoGroups.count == 2 && !model.isLoading }
        #expect(model.videoGroups.map(\.title) == ["Live news", "Top news"])
        guard let last = model.videoGroups.last?.videos.last else {
            Issue.record("News did not load")
            return
        }
        model.loadMoreIfNeeded(lastVideo: last)
        await yieldUntil { model.videoGroups.count == 3 && !model.isLoadingMore }
        #expect(model.videoGroups.map(\.title) == ["Live news", "Top news", "World news"])
        #expect(api.calls.filter { $0.method == "fetchNewsRows" }.map(\.args) == [["nil"], ["next"]])
        #expect(model.videoGroups.allSatisfy { $0.nextPageToken == nil })
    }

    @Test(
        "Automatic Home pagination consumes duplicate pages without repeating a token",
        arguments: ["next", "later", ""])
    @MainActor func duplicateHomePage(nextToken: String) async {
        let api = MockInnerTubeAPI()
        let video = Video(id: "same", title: "Video", channelTitle: "Channel")
        api.homeRowsHandler = { token in
            if token == nil { return [VideoGroup(title: "Recommended", videos: [video], nextPageToken: "next")] }
            return [
                VideoGroup(title: "Duplicates", videos: [video]),
                VideoGroup(title: "Empty tail", videos: [], nextPageToken: nextToken.isEmpty ? nil : nextToken),
            ]
        }
        let model = BrowseViewModel(api: api)
        model.loadContent()
        await yieldUntil { !model.videoGroups.isEmpty && !model.isLoading }
        model.loadMoreIfNeeded(lastVideo: video)
        await yieldUntil { !model.isLoadingMore }
        #expect(model.videoGroups.flatMap(\.videos).map(\.id) == ["same"])
        #expect(model.videoGroups.last?.nextPageToken == (nextToken == "later" ? "later" : nil))
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.map(\.args) == [["nil"], ["next"]])
    }

    @MainActor private func yieldUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition(), ContinuousClock.now < deadline { await Task.yield() }
    }
}
