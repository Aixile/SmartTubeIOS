import Foundation

public enum CommentSort: String, CaseIterable, Sendable, Identifiable {
    case top, newest
    public var id: String { rawValue }
    public var title: String { self == .top ? "Top comments" : "Newest first" }
}

public struct CommentsPage: Sendable {
    public let comments: [Comment]
    public let continuation: String?
    public let sortTokens: [CommentSort: String]
    public let selectedSort: CommentSort?

    public init(
        comments: [Comment] = [], continuation: String? = nil,
        sortTokens: [CommentSort: String] = [:], selectedSort: CommentSort? = nil
    ) {
        self.comments = comments
        self.continuation = continuation
        self.sortTokens = sortTokens
        self.selectedSort = selectedSort
    }
}

public protocol CommentsFetching: Sendable {
    func fetchCommentsPage(videoId: String, sort: CommentSort) async throws -> CommentsPage
    func fetchCommentsContinuation(token: String) async throws -> CommentsPage
}
