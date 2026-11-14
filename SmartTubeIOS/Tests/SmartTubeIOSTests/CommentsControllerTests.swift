import SmartTubeIOSCore
import Testing

@testable import SmartTubeIOS

private actor CommentsFake: CommentsFetching {
    private(set) var rootRequests: [CommentSort] = []
    private(set) var continuationRequests: [String] = []
    var failsReply = true

    func fetchCommentsPage(videoId: String, sort: CommentSort) async throws -> CommentsPage {
        rootRequests.append(sort)
        if videoId == "empty" { return CommentsPage() }
        if sort == .newest { return CommentsPage(comments: [Comment(id: "newest", author: "A", text: "New")]) }
        return CommentsPage(
            comments: [
                Comment(id: "parent", author: "A", text: "Parent", replyCount: "3", repliesContinuation: "replies")
            ], continuation: "root-next")
    }
    func fetchCommentsContinuation(token: String) async throws -> CommentsPage {
        continuationRequests.append(token)
        switch token {
        case "root-next":
            return CommentsPage(comments: [
                Comment(id: "parent", author: "A", text: "Duplicate"),
                Comment(id: "second", author: "B", text: "Second"),
            ])
        case "replies":
            if failsReply {
                failsReply = false
                throw APIError.unavailable("fixture")
            }
            return CommentsPage(
                comments: [Comment(id: "child", author: "C", text: "Child", repliesContinuation: "nested")],
                continuation: "reply-next")
        case "nested":
            return CommentsPage(comments: [Comment(id: "grandchild", author: "D", text: "Grandchild")])
        default:
            return CommentsPage(comments: [Comment(id: "child2", author: "E", text: "Child 2")])
        }
    }
}

@Suite("Comment thread navigation")
@MainActor
struct CommentsControllerTests {
    @Test("Reply failures retry, nested replies return to the exact parent list, and paging deduplicates")
    func nestedNavigationAndPaging() async throws {
        let api = CommentsFake()
        let model = CommentsController(api: api)
        await model.load(videoId: "video")?.value
        let parent = try #require(model.comments.first)
        await model.openReplies(to: parent)?.value
        #expect(model.currentList.error != nil)
        await model.retry()?.value
        #expect(model.currentList.error == nil)
        let child = try #require(model.comments.first)
        await model.openReplies(to: child)?.value
        #expect(model.depth == 2)
        #expect(model.comments.map(\.id) == ["grandchild"])
        #expect(model.closeReplies())
        #expect(model.lastClosedThreadID == "child")
        await model.loadMore()?.value
        #expect(model.comments.map(\.id) == ["child", "child2"])
        #expect(model.closeReplies())
        #expect(model.lastClosedThreadID == "parent")
        await model.loadMore()?.value
        #expect(model.comments.map(\.id) == ["parent", "second"])
        #expect(model.currentList.continuation == nil)
        #expect(!model.closeReplies())
        await model.openReplies(to: parent)?.value
        #expect(model.comments.map(\.id) == ["child", "child2"])
        #expect(await api.continuationRequests.filter { $0 == "replies" }.count == 2)
    }

    @Test("Sort replaces the feed and empty pages are cached without repeated requests")
    func sortingAndEmptyCaching() async {
        let api = CommentsFake()
        let model = CommentsController(api: api)
        await model.load(videoId: "video")?.value
        await model.selectSort(.newest)?.value
        #expect(model.sort == .newest)
        #expect(model.comments.map(\.id) == ["newest"])
        await model.load(videoId: "empty")?.value
        await model.load(videoId: "empty")?.value
        #expect(model.comments.isEmpty)
        #expect(await api.rootRequests == [.top, .newest, .newest])
    }
}
