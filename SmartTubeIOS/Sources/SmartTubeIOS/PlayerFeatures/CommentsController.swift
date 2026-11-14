import Foundation
import SmartTubeIOSCore

/// A page retains its own loading state while the user enters and leaves replies.
@MainActor
@Observable
final class CommentListState: Identifiable {
    let id = UUID()
    let parent: Comment?
    var comments: [Comment]
    var continuation: String?
    var isLoading = false
    var isLoadingMore = false
    var error: String?
    @ObservationIgnored var task: Task<Void, Never>?

    init(parent: Comment? = nil) {
        self.parent = parent
        comments = parent?.replies ?? []
        continuation = parent?.repliesContinuation
    }
}

/// Server-sorted comments and a navigation stack of reply threads of any depth.
@MainActor
@Observable
final class CommentsController {
    private(set) var root = CommentListState()
    private(set) var threads: [CommentListState] = []
    private(set) var sort: CommentSort = .top
    private(set) var lastClosedThreadID: String?
    private var videoID: String?
    private var replyCache: [String: CommentListState] = [:]
    private let api: any CommentsFetching
    private let logError: (String) -> Void

    var currentList: CommentListState { threads.last ?? root }
    var comments: [Comment] { currentList.comments }
    var isLoading: Bool { currentList.isLoading }
    var depth: Int { threads.count }

    init(api: any CommentsFetching, logError: @escaping (String) -> Void = { _ in }) {
        self.api = api
        self.logError = logError
    }

    @discardableResult
    func load(videoId: String) -> Task<Void, Never>? {
        guard videoID != videoId else { return root.task }
        root.task?.cancel()
        for list in replyCache.values { list.task?.cancel() }
        replyCache = [:]
        threads = []
        videoID = videoId
        root = CommentListState()
        return loadRoot()
    }

    @discardableResult
    func selectSort(_ selection: CommentSort) -> Task<Void, Never>? {
        guard selection != sort else { return root.task }
        root.task?.cancel()
        sort = selection
        threads = []
        root = CommentListState()
        return loadRoot()
    }

    @discardableResult
    private func loadRoot() -> Task<Void, Never>? {
        guard let videoID else { return nil }
        let list = root
        let selection = sort
        list.isLoading = true
        list.error = nil
        list.task = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await api.fetchCommentsPage(videoId: videoID, sort: selection)
                guard !Task.isCancelled else { return }
                list.comments = page.comments
                list.continuation = page.continuation
            } catch {
                guard !Task.isCancelled else { return }
                list.error = "Couldn’t load comments. Try again."
                logError("fetchComments failed: \(error)")
            }
            list.isLoading = false
            list.task = nil
        }
        return list.task
    }

    @discardableResult
    func openReplies(to comment: Comment) -> Task<Void, Never>? {
        guard comment.hasReplies else { return nil }
        let list = replyCache[comment.id] ?? CommentListState(parent: comment)
        replyCache[comment.id] = list
        threads.append(list)
        if list.comments.isEmpty { return loadNext(list: list) }
        return nil
    }

    @discardableResult
    func closeReplies() -> Bool {
        guard let list = threads.popLast() else { return false }
        lastClosedThreadID = list.parent?.id
        return true
    }

    @discardableResult
    func loadMore() -> Task<Void, Never>? { loadNext(list: currentList) }

    @discardableResult
    func retry() -> Task<Void, Never>? {
        if threads.isEmpty && root.comments.isEmpty { return loadRoot() }
        return loadNext(list: currentList)
    }

    private func loadNext(list: CommentListState) -> Task<Void, Never>? {
        guard !list.isLoading, !list.isLoadingMore, let token = list.continuation else { return list.task }
        list.isLoading = list.comments.isEmpty
        list.isLoadingMore = !list.comments.isEmpty
        list.error = nil
        list.task = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await api.fetchCommentsContinuation(token: token)
                guard !Task.isCancelled else { return }
                var seen = Set(list.comments.map(\.id))
                list.comments += page.comments.filter { seen.insert($0.id).inserted }
                list.continuation = page.continuation == token ? nil : page.continuation
            } catch {
                guard !Task.isCancelled else { return }
                list.error = "Couldn’t load comments. Try again."
                logError("fetchCommentContinuation failed: \(error)")
            }
            list.isLoading = false
            list.isLoadingMore = false
            list.task = nil
        }
        return list.task
    }
}
