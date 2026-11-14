import Foundation
import Testing

@testable import SmartTubeIOSCore

@Suite("TV Home feed capacity")
@MainActor
struct TVHomeFeedCapacityTests {
    @Test("A queued initial load publishes loading before the request starts")
    func startupDoesNotPresentAnEmptyFeed() {
        let model = BrowseViewModel(api: MockInnerTubeAPI(), initialSection: BrowseSection(type: .home))
        defer { model.cancel() }
        model.loadContent()
        #expect(model.isLoading)
        #expect(model.videoGroups.isEmpty)
    }

    private func row(_ page: Int, count: Int = 20, token: String? = nil) -> VideoGroup {
        VideoGroup(
            title: "Shelf \(page)",
            videos: (0..<count).map { Video(id: "\(page)-\($0)", title: "Video", channelTitle: "Creator") },
            nextPageToken: token)
    }
    private func waitUntilLoaded(_ model: BrowseViewModel) async {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while model.videoGroups.isEmpty || model.isLoading || model.isLoadingMore, ContinuousClock.now < deadline {
            await Task.yield()
        }
    }

    @Test("A small first batch preloads more shelves without reordering the existing videos")
    func initialCapacity() async {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            let page = token.flatMap(Int.init) ?? 0
            return [row(page, token: page < 4 ? String(page + 1) : nil)]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        await model.preloadHomeRecommendations()
        #expect(model.videoGroups.flatMap(\.videos).count == 100)
        #expect(model.videoGroups.map(\.title) == ["Shelf 0", "Shelf 1", "Shelf 2", "Shelf 3", "Shelf 4"])
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.map(\.args) == [["nil"], ["1"], ["2"], ["3"], ["4"]])
    }

    @Test("Preloading is bounded when YouTube returns pages containing only duplicates")
    func duplicatePagesAreBounded() async {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            let page = token.flatMap(Int.init) ?? 0
            return [row(0, count: 1, token: String(page + 1))]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        await model.preloadHomeRecommendations()
        #expect(model.videoGroups.flatMap(\.videos).count == 1)
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.count == 4)
        #expect(model.videoGroups.last?.nextPageToken == "4")
    }

    @Test("Preloading continues after a shelf has already started loading the next page")
    func preloadAfterVisibleShelf() async throws {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            let page = token.flatMap(Int.init) ?? 0
            return [row(page, token: page < 4 ? String(page + 1) : nil)]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        model.prefetchMoreIfNeeded(visibleVideo: try #require(model.videoGroups.first?.videos.first))
        #expect(model.isLoadingMore)
        await model.preloadHomeRecommendations()
        #expect(model.videoGroups.flatMap(\.videos).count == 100)
        #expect(model.videoGroups.last?.nextPageToken == nil)
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.count == 5)
    }

    @Test("The feed cursor survives a duplicate final shelf and approaching the last shelves loads ahead")
    func earlyPagingAndDuplicateTail() async throws {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            if token == nil {
                return [row(0), row(1), row(2), row(3), row(0, token: "next")]
            }
            return [row(4)]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        #expect(model.videoGroups.count == 4)
        #expect(model.videoGroups.last?.nextPageToken == "next")
        model.prefetchMoreIfNeeded(visibleVideo: try #require(model.videoGroups.first?.videos.first))
        #expect(!model.isLoadingMore)
        model.prefetchMoreIfNeeded(visibleVideo: model.videoGroups[1].videos[0])
        await waitUntilLoaded(model)
        #expect(model.videoGroups.flatMap(\.videos).count == 100)
        #expect(model.videoGroups.last?.nextPageToken == nil)
    }

    @Test("Home expands horizontal recommendations without replacing the feed cursor or duplicating videos")
    func horizontalRecommendations() async throws {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            switch token {
            case nil:
                var first = row(0, count: 7, token: "feed")
                first.shelfContinuationToken = "recommended"
                return [first]
            case "recommended":
                return [VideoGroup(videos: row(0, count: 7).videos + row(1).videos, nextPageToken: "recommended-more")]
            case "recommended-more": return [row(2)]
            case "feed": return [row(3)]
            default:
                Issue.record("Unexpected token")
                return []
            }
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        let id = try #require(model.videoGroups.first?.id)
        await model.preloadHomeRecommendations()
        #expect(model.videoGroups.first?.id == id)
        #expect(model.videoGroups.first?.videos.count == 47)
        #expect(model.videoGroups.count == 2)
        #expect(model.videoGroups.flatMap(\.videos).count == 67)
        #expect(
            api.calls.filter { $0.method == "fetchHomeRows" }.map(\.args) == [
                ["nil"], ["recommended"], ["feed"], ["recommended-more"],
            ])
        #expect(model.videoGroups.first?.shelfContinuationToken == nil)
    }

    @Test("Account history pages ahead of local watches and removes newly confirmed duplicates")
    func accountHistoryPagination() async throws {
        let api = MockInnerTubeAPI()
        api.historyHandler = { token in
            token == nil
                ? VideoGroup(videos: row(0, count: 3).videos, nextPageToken: "account-more")
                : VideoGroup(videos: row(1, count: 3).videos)
        }
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        let local = LocalWatchHistoryStore(defaults: defaults)
        local.record(row(1, count: 3).videos[0])
        local.record(Video(id: "local", title: "Local only", channelTitle: "Creator"))
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .history), localHistory: local)
        model.loadContent()
        await waitUntilLoaded(model)
        #expect(model.videoGroups.map(\.title) == ["YouTube history", "On this device"])
        #expect(model.paginationGroup?.nextPageToken == "account-more")
        model.prefetchMoreIfNeeded(visibleVideo: try #require(model.videoGroups.first?.videos.last))
        await waitUntilLoaded(model)
        #expect(model.videoGroups.first?.videos.count == 6)
        #expect(model.videoGroups.last?.videos.map(\.id) == ["local"])
        #expect(model.paginationGroup?.nextPageToken == nil)
    }

    @Test("Home passes forty pages and keeps loading after the initial thousand videos")
    func beyondPreloadRequestLimit() async {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            let page = token.flatMap(Int.init) ?? 0
            return [row(page, token: page < 59 ? String(page + 1) : nil)]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        await model.preloadHomeRecommendations()
        #expect(model.videoGroups.flatMap(\.videos).count == 1_000)
        #expect(model.hasMoreHomeRecommendations)
        await model.loadMoreHomeRecommendations()
        #expect(model.videoGroups.flatMap(\.videos).count == 1_200)
        #expect(!model.hasMoreHomeRecommendations)
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.count == 60)
    }

    @Test("Duplicate-only shelf pages are followed until fresh videos arrive, while token cycles stop")
    func duplicateShelfPagesAndCycles() async {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            switch token {
            case nil:
                var shelf = row(0)
                shelf.shelfContinuationToken = "duplicates-1"
                return [shelf]
            case "duplicates-1": return [row(0, token: "duplicates-2")]
            case "duplicates-2": return [row(0, token: "fresh")]
            case "fresh": return [row(1, token: "duplicates-1")]
            default:
                Issue.record("Unexpected continuation")
                return []
            }
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        await model.preloadHomeRecommendations()
        #expect(model.videoGroups.first?.videos.count == 40)
        #expect(!model.hasMoreHomeRecommendations)
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.count == 4)
    }

    @Test("Hidden Shorts do not fill the visible-video quota or consume horizontal preload requests")
    func visibleVideoQuota() async {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            if token == nil {
                return [
                    VideoGroup(
                        title: "Shorts",
                        videos: (0..<1_000).map {
                            Video(id: "short-\($0)", title: "Short", channelTitle: "Creator", isShort: true)
                        },
                        shelfContinuationToken: "hidden-shorts"),
                    row(0, token: "more-videos"),
                ]
            }
            #expect(token == "more-videos")
            return [row(1)]
        }
        var settings = AppSettings()
        settings.hideShorts = true
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        await model.preloadHomeRecommendations(settings: settings)
        #expect(settings.homeVideoFilter.apply(to: model.videoGroups.flatMap(\.videos), settings: settings).count == 40)
        #expect(!model.canLoadMoreHomeRecommendations(settings: settings))
        #expect(api.calls.filter { $0.method == "fetchHomeRows" }.count == 2)
    }

    @Test("An exhausted feed appends a fresh personalized batch without losing or repeating existing videos")
    func freshBatchAfterFeedEnds() async throws {
        let api = MockInnerTubeAPI()
        var initialRequests = 0
        api.homeRowsHandler = { token in
            if token != nil { return [row(2)] }
            initialRequests += 1
            return initialRequests == 1 ? [row(0)] : [row(0), row(1, token: "fresh-next")]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        let originalID = try #require(model.videoGroups.first?.id)
        await model.preloadHomeRecommendations()
        #expect(!model.hasMoreHomeRecommendations)
        await model.loadMoreHomeRecommendations()
        #expect(model.videoGroups.first?.id == originalID)
        #expect(
            model.videoGroups.flatMap(\.videos).map(\.id) == (row(0).videos + row(1).videos + row(2).videos).map(\.id))
        #expect(initialRequests == 2)
        #expect(!model.hasMoreHomeRecommendations)
    }

    @Test("Home session identity belongs inside the client context")
    func visitorContext() async {
        let api = InnerTubeAPI()
        await api.updateVisitorData(from: ["responseContext": ["visitorData": "fixture-visitor"]])
        let serialized = await homeRequestData(api)
        let body = (try? JSONSerialization.jsonObject(with: serialized)) as? [String: Any]
        let context = body?["context"] as? [String: Any]
        let client = context?["client"] as? [String: Any]
        #expect(client?["visitorData"] as? String == "fixture-visitor")
        #expect(body?["visitorData"] == nil)
    }

    @Test("A cancelled shelf view task does not cancel the model's background loading")
    func viewCancellationDoesNotStrandLoading() async {
        let api = MockInnerTubeAPI()
        api.homeRowsHandler = { token in
            let page = token.flatMap(Int.init) ?? 0
            return [row(page, token: page < 4 ? String(page + 1) : nil)]
        }
        let model = BrowseViewModel(api: api, initialSection: BrowseSection(type: .home))
        model.loadContent()
        await waitUntilLoaded(model)
        let viewTask = Task { await model.preloadHomeRecommendations() }
        viewTask.cancel()
        await viewTask.value
        #expect(model.videoGroups.flatMap(\.videos).count == 100)
        #expect(!model.hasMoreHomeRecommendations)
    }
}

private func homeRequestData(_ api: InnerTubeAPI) async -> Data {
    await api.homeRequestDataForTesting()
}

extension InnerTubeAPI {
    fileprivate func homeRequestDataForTesting() -> Data {
        (try? JSONSerialization.data(withJSONObject: makeBody(client: tvClientContext, includeVisitorData: true)))
            ?? Data()
    }
}
