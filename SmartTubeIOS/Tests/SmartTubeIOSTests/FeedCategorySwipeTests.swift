import Foundation
import Testing

@testable import SmartTubeIOSCore

@Suite("Home and Library swipe navigation")
struct FeedCategorySwipeTests {
    @Test("The feed follows short horizontal drags without committing a category switch")
    func interactiveDrag() {
        #expect(FeedCategorySwipe.dragDirection(horizontal: -20, vertical: 2) == .next)
        #expect(FeedCategorySwipe.dragDirection(horizontal: 20, vertical: 2) == .previous)
        #expect(FeedCategorySwipe.direction(horizontal: -20, vertical: 2) == nil)
        #expect(FeedCategorySwipe.dragDirection(horizontal: 10, vertical: 30) == nil)
    }

    @Test("Library-sized category lists stop at their ends and move one category at a time")
    func categoryBounds() {
        #expect(FeedCategorySwipe.adjacentIndex(from: 0, count: 5, direction: .previous) == nil)
        #expect(FeedCategorySwipe.adjacentIndex(from: 0, count: 5, direction: .next) == 1)
        #expect(FeedCategorySwipe.adjacentIndex(from: 3, count: 5, direction: .next) == 4)
        #expect(FeedCategorySwipe.adjacentIndex(from: 4, count: 5, direction: .previous) == 3)
        #expect(FeedCategorySwipe.adjacentIndex(from: 4, count: 5, direction: .next) == nil)
        #expect(FeedCategorySwipe.adjacentIndex(from: 0, count: 0, direction: .next) == nil)
        #expect(FeedCategorySwipe.adjacentIndex(from: 5, count: 5, direction: .previous) == nil)
        #expect(FeedCategorySwipe.adjacentIndex(from: -1, count: 5, direction: .next) == nil)
    }

    @Test("Left advances and right goes back")
    func directions() {
        #expect(FeedCategorySwipe.direction(horizontal: -120, vertical: 15) == .next)
        #expect(FeedCategorySwipe.direction(horizontal: 120, vertical: -15) == .previous)
    }

    @Test("Taps, vertical scrolling, and diagonal drags do not change topics")
    func ignoresOtherMovement() {
        #expect(FeedCategorySwipe.direction(horizontal: 0, vertical: 0) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: 40, vertical: 0) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: -60, vertical: 0) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: 90, vertical: 0) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: 15, vertical: 120) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: -80, vertical: -80) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: 100, vertical: 80) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: 120, vertical: 70) == nil)
        #expect(FeedCategorySwipe.direction(horizontal: 120, vertical: 60) == nil)
        #expect(
            FeedCategorySwipe.direction(
                horizontal: -FeedCategorySwipe.minimumDistance, vertical: 0) == .next)
    }

    @Test("Swipes follow the displayed order, stop at both ends, and return to All")
    @MainActor
    func orderedNavigation() async {
        let api = SwipeTopicsAPI()
        let model = RecommendationTopicsViewModel(api: api)
        await model.loadTopics()
        model.selectAdjacentTopic(.previous)
        #expect(model.selectedTopic == nil)
        model.selectAdjacentTopic(.next)
        await model.waitForCurrentRequest()
        #expect(model.selectedTopic?.title == "Science")
        model.selectAdjacentTopic(.next)
        await model.waitForCurrentRequest()
        #expect(model.selectedTopic?.title == "Music")
        let requestsAtEnd = await api.requests
        model.selectAdjacentTopic(.next)
        await model.waitForCurrentRequest()
        #expect(model.selectedTopic?.title == "Music")
        #expect(await api.requests == requestsAtEnd)
        model.selectAdjacentTopic(.previous)
        await model.waitForCurrentRequest()
        #expect(model.selectedTopic?.title == "Science")
        model.selectAdjacentTopic(.previous)
        #expect(model.selectedTopic == nil)
        #expect(model.videos.isEmpty)
        #expect(!model.isLoading)
    }

    @Test("Swiping works while a topic is loading and only the final selection supplies videos")
    @MainActor
    func rapidNavigation() async {
        let api = SwipeTopicsAPI()
        let model = RecommendationTopicsViewModel(api: api)
        await model.loadTopics()
        model.selectAdjacentTopic(.next)
        model.selectAdjacentTopic(.next)
        await model.waitForCurrentRequest()
        #expect(model.selectedTopic?.title == "Music")
        #expect(model.videos.map(\.title) == ["Music"])
        #expect(!model.isLoading)
    }

    @Test("Missing or refreshed topic lists cannot produce out-of-bounds selections")
    @MainActor
    func missingTopics() {
        let model = RecommendationTopicsViewModel(api: SwipeTopicsAPI())
        model.selectAdjacentTopic(.next)
        model.selectAdjacentTopic(.previous)
        #expect(model.selectedTopic == nil)
        model.select(RecommendationTopic(title: "Old topic", client: .tv, endpoint: .continuation("old")))
        model.selectAdjacentTopic(.next)
        model.selectAdjacentTopic(.previous)
        #expect(model.selectedTopic?.title == "Old topic")
        model.reset()
    }
}

private actor SwipeTopicsAPI: RecommendationTopicsAPI {
    private(set) var requests: [String] = []

    func fetchRecommendationTopics() -> [RecommendationTopic] {
        ["Science", "Music"].map {
            RecommendationTopic(title: $0, client: .tv, endpoint: .continuation($0))
        }
    }

    func fetchRecommendationVideos(topic: RecommendationTopic, continuation: String?) -> VideoGroup {
        requests.append(topic.title)
        return VideoGroup(videos: [Video(id: topic.title, title: topic.title, channelTitle: "Creator")])
    }
}
