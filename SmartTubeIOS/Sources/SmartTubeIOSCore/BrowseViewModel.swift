import Foundation
import Observation
import os

private let browseLog = ViewModelLogger(category: "Browse")

// MARK: - BrowseError

public enum BrowseError: LocalizedError {
    case timeout

    public var errorDescription: String? {
        switch self {
        case .timeout:
            return "The feed took too long to load. Check your connection and try again."
        }
    }
}

// MARK: - BrowseViewModel
//
// Drives the main browse screen.  Mirrors the Android `BrowsePresenter`.

@MainActor
@Observable
public final class BrowseViewModel {
    private static let initialHomeVideoTarget = 1_000
    private static let homeEmptyPageLimit = 3
    private static let homePrefetchRowCount = 3

    // MARK: - State

    public private(set) var sections: [BrowseSection] = BrowseSection.defaultSections
    public private(set) var currentSection: BrowseSection = BrowseSection.defaultSections[0]
    public private(set) var videoGroups: [VideoGroup] = []
    /// Populated when the current section is `.channels`; empty for all other sections.
    public private(set) var subscribedChannels: [Channel] = []
    public private(set) var isLoading: Bool = false
    /// True while a pagination (loadMore) request is in flight. Distinct from `isLoading`,
    /// which covers the initial/refresh fetch. Keeping these separate prevents the preload
    /// cache work that follows the initial fetch from blocking subsequent loadMore calls.
    public private(set) var isLoadingMore: Bool = false
    public var error: Error?
    /// True when the current section requires authentication and the user is not signed in.
    public private(set) var isAuthRequired: Bool = false
    /// Shorts fetched from FEshorts for the Recommended section.
    /// Always empty for all other sections.
    public private(set) var recommendedShortsVideos: [Video] = []
    /// Timestamp of the last successful content fetch for the current section.
    /// Used to detect stale feeds after the app returns from background.
    public private(set) var loadedAt: Date? = nil
    /// History's account row pages independently of the local-only row below it.
    public var paginationGroup: VideoGroup? {
        currentSection.type == .history ? videoGroups.first : videoGroups.last
    }
    /// A video to open immediately via deeplink / URL interception.
    /// Cleared by the UI after the player is presented.
    public var deepLinkedVideo: Video?

    // MARK: - Dependencies

    private let api: any InnerTubeAPIProtocol
    private let localHistory: LocalWatchHistoryStore
    private let watchLaterMembership: WatchLaterMembershipStore
    private var fetchTask: Task<Void, Never>?
    private var isPreloadingHome = false
    private var homePreloadTask: Task<Void, Never>?
    private var homePreloadGeneration = UUID()
    private var homeShelfEmptyPages: [UUID: Int] = [:]
    private var homeShelfConsumedTokens: [UUID: Set<String>] = [:]
    private var homeFeedConsumedTokens: Set<String> = []

    public var hasMoreHomeRecommendations: Bool {
        canLoadMoreHomeRecommendations(settings: nil)
    }

    public func canLoadMoreHomeRecommendations(settings: AppSettings?) -> Bool {
        currentSection.type == .home
            && videoGroups.contains {
                $0.nextPageToken != nil
                    || ($0.shelfContinuationToken != nil && homeShelfIsVisible($0, settings: settings))
            }
    }

    private func homeShelfIsVisible(_ row: VideoGroup, settings: AppSettings?) -> Bool {
        !(settings?.hideShorts == true && settings?.homeVideoFilter.kind != .shorts && row.videos.allSatisfy(\.isShort))
    }

    private func homeVideoCount(settings: AppSettings?) -> Int {
        let videos = videoGroups.flatMap(\.videos)
        return settings.map { $0.homeVideoFilter.apply(to: videos, settings: $0).count } ?? videos.count
    }
    private var enrichTask: Task<Void, Never>?
    /// When `false`, the History section returns empty content rather than fetching from YouTube.
    private var historyEnabled: Bool = true
    /// Counts consecutive pages fetched for the Shorts chip that produced 0 new unique videos
    /// (all results were already in the list). After 3 consecutive empty pages we clear the
    /// nextPageToken so the scroll-trigger sentinel cannot loop forever on a sparse result set.
    private var consecutiveEmptyShortPages: Int = 0
    /// True when the Recommended section fell back to a `/search?q=popular` result
    /// because the unauthenticated `/browse` home feed returned 0 videos.
    /// In this mode, pagination must also go through `/search` (not `/browse`).
    private var recommendedUsesSearchFallback: Bool = false
    /// True when a non-nil auth token has been set via updateAuthToken(_:).
    /// Used to select between the authenticated YouTube endpoints and the local RSS feed path.
    private var hasAuthToken: Bool = false
    private var hideObserverTasks: [Task<Void, Never>] = []

    public init(
        api: any InnerTubeAPIProtocol = InnerTubeAPI(), initialSection: BrowseSection? = nil,
        localHistory: LocalWatchHistoryStore = .shared,
        watchLaterMembership: WatchLaterMembershipStore = .shared
    ) {
        self.localHistory = localHistory
        self.watchLaterMembership = watchLaterMembership
        self.api = api
        if let initial = initialSection {
            // Ensure the initial section appears in the picker list.
            if !sections.contains(initial) {
                sections = [initial] + sections
            }
            currentSection = initial
        }
        observeFeedHideNotifications()
    }

    // MARK: - Feed hide handling

    private func observeFeedHideNotifications() {
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideVideoFromFeed) {
                    guard let self, let videoId = note.userInfo?["videoId"] as? String else { continue }
                    self.removeVideo(id: videoId)
                }
            })
        hideObserverTasks.append(
            Task { [weak self] in
                for await note in NotificationCenter.default.notifications(named: .hideChannelFromFeed) {
                    guard let self, let channelId = note.userInfo?["channelId"] as? String else { continue }
                    self.removeChannel(id: channelId)
                }
            })
    }

    public func removeVideo(id: String) {
        for i in videoGroups.indices {
            videoGroups[i].videos.removeAll { $0.id == id }
        }
    }

    public func removeChannel(id: String) {
        for i in videoGroups.indices {
            videoGroups[i].videos.removeAll { $0.channelId == id }
        }
    }

    // MARK: - Section selection

    public func select(section: BrowseSection) {
        guard section != currentSection else {
            browseLog.notice("select: already on section \(section.title) — ignored")
            return
        }
        let fromTitle = currentSection.title
        browseLog.notice("select: switching to \(section.title) from \(fromTitle)")
        currentSection = section
        loadContent(for: section, refresh: true, source: "select")
    }

    /// Reloads the given section unconditionally, bypassing the same-section guard in `select`.
    /// Use this to retry a failed/empty fetch or to recover from an observation gap.
    public func reload(section: BrowseSection) {
        browseLog.notice("reload: forcing refresh of \(section.title)")
        currentSection = section
        loadContent(for: section, refresh: true, source: "reload")
    }

    /// Rebuilds the visible sections list from settings.
    /// Call this when AppSettings.enabledSections changes.
    public func configureSections(_ enabledTypes: [BrowseSection.SectionType]) {
        let allSections = BrowseSection.allSections
        let ordered = enabledTypes.compactMap { type in allSections.first { $0.type == type } }
        sections = ordered.isEmpty ? BrowseSection.defaultSections : ordered
        // If current section is no longer in the list, switch to first
        if !sections.contains(currentSection), let first = sections.first {
            currentSection = first
        }
    }

    // MARK: - Loading

    /// Reuse an initial response fetched alongside the iPhone's subscriptions and
    /// Shorts, retaining both shelf and feed cursors for the shared pager.
    func seedHomeRecommendations(_ rows: [VideoGroup]) {
        currentSection = BrowseSection(type: .home)
        applyInitialHomeRows(rows)
        loadedAt = Date()
    }

    func cancel() {
        fetchTask?.cancel()
        homePreloadTask?.cancel()
        enrichTask?.cancel()
        hideObserverTasks.forEach { $0.cancel() }
    }

    private func applyInitialHomeRows(_ rows: [VideoGroup]) {
        var seen = Set<String>()
        var uniqueRows = rows.map { row -> VideoGroup in
            var copy = row
            copy.videos = row.videos.filter { seen.insert($0.id).inserted }
            return copy
        }.filter { !$0.videos.isEmpty }
        if !uniqueRows.isEmpty {
            uniqueRows[uniqueRows.count - 1].nextPageToken = rows.last?.nextPageToken
        }
        videoGroups = uniqueRows
    }

    public func loadContent(for section: BrowseSection? = nil, refresh: Bool = false, source: String = "unknown") {
        homePreloadTask?.cancel()
        homePreloadTask = nil
        homePreloadGeneration = UUID()
        isPreloadingHome = false
        error = nil
        let target = section ?? currentSection
        let chCount = subscribedChannels.count
        let vCount = videoGroups.flatMap(\.videos).count
        let loading = isLoading
        browseLog.notice(
            "loadContent source=\(source) section=\(target.title) refresh=\(refresh) channels=\(chCount) videos=\(vCount) loading=\(loading)"
        )
        if refresh {
            videoGroups = []
            subscribedChannels = []
            recommendedShortsVideos = []
            loadedAt = nil
            consecutiveEmptyShortPages = 0
            homeShelfEmptyPages = [:]
            homeShelfConsumedTokens = [:]
            homeFeedConsumedTokens = []
            enrichTask?.cancel()
            enrichTask = nil
        }
        // UI-testing synchronous inject: when `--uitesting-inject-recommended-ids=<ids>`
        // is present and the target section is `.recommended`, populate videoGroups
        // immediately on the main actor without an async fetch. This avoids race
        // conditions between the Task scheduling / cancellation and the view update.
        if target.type == .recommended,
            let arg = ProcessInfo.processInfo.arguments.first(where: {
                $0.hasPrefix("--uitesting-inject-recommended-ids=")
            })
        {
            let raw = String(arg.dropFirst("--uitesting-inject-recommended-ids=".count))
            let ids = raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
            if !ids.isEmpty {
                isAuthRequired = false
                recommendedUsesSearchFallback = false
                isLoading = false
                // Use .row layout (eager HStack inside ScrollView(.horizontal)) so all cards
                // are always rendered in the accessibility tree on iOS 26. LazyVGrid (.grid)
                // uses lazy rendering and its items do not appear in the XCTest accessibility tree.
                // Create 5 rows so the vertical scroll view has enough content for scroll-position
                // tests to swipe and move rows off-screen.
                videoGroups = (0..<5).map { rowIdx in
                    let rowVideos = ids.enumerated().map { i, id in
                        Video(
                            id: rowIdx == 0 ? id : "\(id)-\(rowIdx)",
                            title: id, channelTitle: "Test Channel")
                    }
                    return VideoGroup(
                        title: rowIdx == 0 ? "Recommended" : nil,
                        videos: rowVideos, layout: .row)
                }
                browseLog.notice("UI-testing inject: populated \(ids.count) recommended videos synchronously")
                return
            }
        }
        fetchTask?.cancel()
        // Publish loading before SwiftUI can render the newly cleared feed.
        isLoading = true
        fetchTask = Task { await fetchSection(target) }
    }

    public func loadMoreIfNeeded(lastVideo: Video) {
        // Use `contains` instead of `==` on the raw last video: when "Hide Shorts" is on,
        // the caller's last visible video may not be the raw last video (the raw last video
        // might be a Short that was filtered out). The user has reached the end of filtered
        // content as long as their last visible video appears anywhere in the last raw group.
        guard let lastGroup = paginationGroup,
            lastGroup.videos.contains(where: { $0.id == lastVideo.id })
                || (currentSection.type == .history
                    && videoGroups.last?.videos.contains(where: { $0.id == lastVideo.id }) == true),
            lastGroup.nextPageToken != nil,
            !isLoadingMore, !isPreloadingHome
        else {
            let hasToken = videoGroups.last?.nextPageToken != nil
            let lastVideoInGroup = videoGroups.last?.videos.contains(where: { $0.id == lastVideo.id }) == true
            browseLog.notice(
                "loadMore skipped: section=\(currentSection.title) isLoading=\(isLoading) isLoadingMore=\(isLoadingMore) hasToken=\(hasToken) lastVideoMatch=\(lastVideoInGroup)"
            )
            return
        }
        browseLog.notice(
            "loadMore triggered: section=\(currentSection.title) currentCount=\(videoGroups.first?.videos.count ?? 0)")
        isLoadingMore = true  // synchronous guard — prevents duplicate pagination tasks before the Task body runs
        fetchTask = Task { await fetchNextPage(for: currentSection) }
    }

    /// Follow the available TV feed pages while preserving YouTube's shelf order.
    public func preloadHomeRecommendations(settings: AppSettings? = nil) async {
        await runHomePreload(minimumCount: Self.initialHomeVideoTarget, settings: settings, allowFreshBatch: false)
    }

    /// Load another batch without resetting the videos already being browsed.
    public func loadMoreHomeRecommendations(settings: AppSettings? = nil) async {
        await runHomePreload(
            minimumCount: homeVideoCount(settings: settings) + Self.initialHomeVideoTarget, settings: settings,
            allowFreshBatch: true)
    }

    /// Own the task in the model so transient SwiftUI shelf updates cannot cancel
    /// a request halfway through and strand the remaining page links.
    private func runHomePreload(minimumCount: Int, settings: AppSettings?, allowFreshBatch: Bool) async {
        if let task = homePreloadTask {
            await task.value
            return
        }
        guard currentSection.type == .home, !isLoading else { return }
        let generation = homePreloadGeneration
        let task = Task {
            defer { if homePreloadGeneration == generation { homePreloadTask = nil } }
            if isLoadingMore { await fetchTask?.value }
            guard !Task.isCancelled, generation == homePreloadGeneration else { return }
            if allowFreshBatch, !canLoadMoreHomeRecommendations(settings: settings) {
                await appendFreshHomeRecommendations()
            }
            await fillHomeRecommendations(minimumCount: minimumCount, settings: settings)
        }
        homePreloadTask = task
        await task.value
    }

    /// Append another personalized batch when the previous TV feed ends.
    private func appendFreshHomeRecommendations() async {
        let generation = homePreloadGeneration
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let rows = try await api.fetchHomeRows()
            guard !Task.isCancelled, currentSection.type == .home, generation == homePreloadGeneration else { return }
            homeFeedConsumedTokens = []
            homeShelfConsumedTokens = [:]
            homeShelfEmptyPages = [:]
            for index in videoGroups.indices { videoGroups[index].nextPageToken = nil }
            var seen = Set(videoGroups.flatMap(\.videos).map(\.id))
            for row in rows {
                var copy = row
                copy.nextPageToken = nil
                copy.videos = row.videos.filter { seen.insert($0.id).inserted }
                if !copy.videos.isEmpty {
                    videoGroups.append(copy)
                } else if let token = row.shelfContinuationToken,
                    let index = videoGroups.firstIndex(where: { $0.title == row.title })
                {
                    videoGroups[index].shelfContinuationToken = token
                }
            }
            if !videoGroups.isEmpty { videoGroups[videoGroups.count - 1].nextPageToken = rows.last?.nextPageToken }
        } catch {
            if !Task.isCancelled { self.error = error }
        }
    }

    private func fillHomeRecommendations(minimumCount: Int, settings: AppSettings?) async {
        guard currentSection.type == .home, !isLoading, !isPreloadingHome else { return }
        let section = currentSection
        let generation = homePreloadGeneration
        isPreloadingHome = true
        defer { if homePreloadGeneration == generation { isPreloadingHome = false } }
        // An appearing shelf can start pagination before the view's preload task runs.
        if isLoadingMore { await fetchTask?.value }
        var emptyPages = 0
        var visitedShelves = Set<UUID>()
        var feedTurn = false
        while true {
            guard !Task.isCancelled, homePreloadGeneration == generation, currentSection == section, !isLoadingMore,
                homeVideoCount(settings: settings) < minimumCount,
                error == nil
            else { return }
            let availableShelves = videoGroups.filter {
                $0.shelfContinuationToken != nil && homeShelfIsVisible($0, settings: settings)
            }
            if availableShelves.allSatisfy({ visitedShelves.contains($0.id) }) { visitedShelves = [] }
            let shelf = availableShelves.first { !visitedShelves.contains($0.id) }
            if let shelf, !feedTurn || paginationGroup?.nextPageToken == nil || emptyPages >= Self.homeEmptyPageLimit {
                await fetchHomeShelf(id: shelf.id, section: section)
                visitedShelves.insert(shelf.id)
                feedTurn = true
                continue
            }
            guard emptyPages < Self.homeEmptyPageLimit, let token = paginationGroup?.nextPageToken else { return }
            let previousCount = videoGroups.flatMap(\.videos).count
            await fetchNextPage(for: section)
            emptyPages = videoGroups.flatMap(\.videos).count == previousCount ? emptyPages + 1 : 0
            if paginationGroup?.nextPageToken == token { emptyPages = Self.homeEmptyPageLimit }
            feedTurn = false
        }
    }

    public func loadMoreHomeShelf(id: UUID) {
        guard currentSection.type == .home, !isLoading, !isLoadingMore, !isPreloadingHome,
            videoGroups.contains(where: { $0.id == id && $0.shelfContinuationToken != nil })
        else { return }
        let section = currentSection
        isLoadingMore = true
        fetchTask = Task { await fetchHomeShelf(id: id, section: section) }
    }

    private func fetchHomeShelf(id: UUID, section: BrowseSection) async {
        guard let row = videoGroups.first(where: { $0.id == id }), let token = row.shelfContinuationToken else {
            return
        }
        if homeShelfConsumedTokens[id, default: []].contains(token) {
            if let index = videoGroups.firstIndex(where: { $0.id == id }) {
                videoGroups[index].shelfContinuationToken = nil
            }
            return
        }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let pages = try await api.fetchHomeRows(continuationToken: token)
            guard !Task.isCancelled, currentSection == section,
                let index = videoGroups.firstIndex(where: { $0.id == id && $0.shelfContinuationToken == token })
            else { return }
            var seen = Set(videoGroups.flatMap(\.videos).map(\.id))
            let videos = pages.flatMap(\.videos).filter { seen.insert($0.id).inserted }
            videoGroups[index].videos += videos
            homeShelfConsumedTokens[id, default: []].insert(token)
            homeShelfEmptyPages[id] = videos.isEmpty ? homeShelfEmptyPages[id, default: 0] + 1 : 0
            let next = pages.last?.nextPageToken
            videoGroups[index].shelfContinuationToken = next.flatMap {
                homeShelfConsumedTokens[id, default: []].contains($0)
                    || homeShelfEmptyPages[id, default: 0] >= Self.homeEmptyPageLimit ? nil : $0
            }
        } catch {
            if !Task.isCancelled {
                browseLog.error("Home shelf failed: \(error.localizedDescription)")
                self.error = error
            }
        }
    }

    /// Start the next batch before the viewer runs out of shelves to browse.
    public func prefetchMoreIfNeeded(visibleVideo: Video) {
        guard !isLoading else { return }
        if currentSection.type == .home {
            if let shelf = videoGroups.first(where: {
                $0.shelfContinuationToken != nil
                    && $0.videos.suffix(Self.homePrefetchRowCount).contains(where: { $0.id == visibleVideo.id })
            }) {
                loadMoreHomeShelf(id: shelf.id)
                return
            }
            guard
                videoGroups.suffix(Self.homePrefetchRowCount).contains(where: {
                    $0.videos.contains(where: { $0.id == visibleVideo.id })
                }), let last = videoGroups.last?.videos.last
            else { return }
            loadMoreIfNeeded(lastVideo: last)
        } else if currentSection.type == .history,
            let account = videoGroups.first,
            account.videos.suffix(Self.homePrefetchRowCount).contains(where: { $0.id == visibleVideo.id }),
            let last = account.videos.last
        {
            loadMoreIfNeeded(lastVideo: last)
        } else {
            loadMoreIfNeeded(lastVideo: visibleVideo)
        }
    }

    /// Refreshes the current section's feed if the last successful fetch was more than
    /// `threshold` seconds ago (default 15 min). No-op while a fetch is already in flight.
    public func refreshIfStale(threshold: TimeInterval = 15 * 60) {
        guard !isLoading else { return }
        let age = loadedAt.map { Date().timeIntervalSince($0) } ?? .infinity
        guard age > threshold else { return }
        let ageDesc = age.isFinite ? "\(Int(age))s" : "never loaded"
        browseLog.notice(
            "refreshIfStale: age=\(ageDesc) > threshold=\(Int(threshold))s — refreshing \(currentSection.title)")
        loadContent(refresh: true, source: "refreshIfStale")
    }

    /// Update whether history is enabled. If currently on the history section, reloads it.
    public func updateHistoryEnabled(_ enabled: Bool) {
        guard historyEnabled != enabled else { return }
        historyEnabled = enabled
        if currentSection.type == .history {
            loadContent(refresh: true, source: "updateHistoryEnabled")
        }
    }

    // MARK: - Auth

    /// Triggers a content reload when auth state changes.
    /// Sets the token on the API first so that the fetch always runs authenticated.
    public func updateAuthToken(_ token: String?) async {
        let wasAuthenticated = hasAuthToken
        hasAuthToken = token != nil
        await api.setAuthToken(token)
        if token != nil {
            // Signed in — reload everything
            loadContent(refresh: true, source: "updateAuthToken")
        } else if wasAuthenticated {
            // Signed out — reload auth-gated sections to show local content instead
            let authSections: Set<BrowseSection.SectionType> = [.subscriptions, .channels]
            if authSections.contains(currentSection.type) {
                loadContent(refresh: true, source: "updateAuthToken.signOut")
            }
        }
    }

    // MARK: - Private fetching

    private static var fetchTimeoutSeconds: TimeInterval {
        ProcessInfo.processInfo.arguments.contains("--uitesting-extended-fetch-timeout") ? 60 : 20
    }

    private func fetchSection(_ section: BrowseSection) async {
        guard !Task.isCancelled else { return }
        let generation = homePreloadGeneration
        isLoading = true
        defer { if generation == homePreloadGeneration { isLoading = false } }
        browseLog.notice("Fetching section: \(section.title) (\(String(describing: section.type)))")
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { try await self.fetchSectionBody(section) }
                group.addTask {
                    try await Task.sleep(for: .seconds(Self.fetchTimeoutSeconds))
                    throw BrowseError.timeout
                }
                try await group.next()
                group.cancelAll()
            }
        } catch {
            if !Task.isCancelled {
                let authSections: Set<BrowseSection.SectionType> = [.subscriptions, .history, .playlists, .channels]
                if let apiErr = error as? APIError,
                    case .httpError(let code) = apiErr,
                    (code == 401 || code == 403),
                    authSections.contains(section.type)
                {
                    isAuthRequired = true
                    browseLog.notice("Auth required for \(section.title) (HTTP \(code))")
                } else {
                    isAuthRequired = false
                    if case BrowseError.timeout = error {
                        browseLog.error("⏱ \(section.title) timed out after \(Int(Self.fetchTimeoutSeconds))s")
                    } else {
                        browseLog.error("❌ \(section.title) error: \(String(describing: error))")
                    }
                    self.error = error
                }
            }
        }
    }

    private func fetchSectionBody(_ section: BrowseSection) async throws {
        switch section.type {

        case .home:
            let rows = try await api.fetchHomeRows()
            if !Task.isCancelled {
                if rows.flatMap({ $0.videos }).isEmpty {
                    isAuthRequired = true
                    let popular = try await api.search(query: "popular")
                    var deduped = popular
                    deduped.videos = deduplicated(popular.videos)
                    videoGroups = [deduped]
                } else {
                    isAuthRequired = false
                    applyInitialHomeRows(rows)
                }
            }

        case .recommended:
            // UI-testing injection: bypass the network fetch when
            // `--uitesting-inject-recommended-ids=<id1,id2,...>` is present.
            // Allows Recommended chip tests to run on unauthenticated parallel
            // simulator clones without auth or visitor-session dependency.
            if let arg = ProcessInfo.processInfo.arguments.first(where: {
                $0.hasPrefix("--uitesting-inject-recommended-ids=")
            }) {
                let raw = String(arg.dropFirst("--uitesting-inject-recommended-ids=".count))
                let ids = raw.split(separator: ",").map(String.init).filter { !$0.isEmpty }
                guard !ids.isEmpty, !Task.isCancelled else { break }
                let videos = ids.map { Video(id: $0, title: $0, channelTitle: "Test Channel") }
                isAuthRequired = false
                recommendedUsesSearchFallback = false
                videoGroups = [VideoGroup(title: "Recommended", videos: videos)]
                break
            }
            let group = try await api.fetchHome()
            // Fetch Shorts in parallel: dedicated search + subs feed.
            // FEshorts browseId is deprecated (HTTP 400). The subs TV-browse
            // (tileRenderer, ustreamerConfig "GgIIBQ==") is the most reliable
            // source of many Shorts — mirrors HomeViewModel.homeShortsVideos.
            async let shortsFetch: VideoGroup? = try? api.fetchShorts()
            async let subsFetch: VideoGroup? = try? api.fetchSubscriptions()
            let (shortsGroup, subsGroup) = await (shortsFetch, subsFetch)
            if !Task.isCancelled {
                let searchShorts = shortsGroup?.videos ?? []
                let subsShorts = (subsGroup?.videos ?? []).filter { $0.isShort }
                let homeShorts = group.videos.filter { $0.isShort }
                var seen = Set<String>()
                recommendedShortsVideos = (searchShorts + subsShorts + homeShorts)
                    .filter { seen.insert($0.id).inserted }
                browseLog.notice(
                    "Recommended: \(recommendedShortsVideos.count) shorts (search=\(searchShorts.count) subs=\(subsShorts.count) home=\(homeShorts.count))"
                )
                if group.videos.isEmpty {
                    isAuthRequired = true
                    recommendedUsesSearchFallback = true
                    let popular = try await api.search(query: "popular")
                    browseLog.notice(
                        "Recommended: home feed empty, using search fallback (nextToken=\(popular.nextPageToken != nil))"
                    )
                    var deduped = popular
                    deduped.videos = deduplicated(popular.videos)
                    videoGroups = [deduped]
                } else {
                    isAuthRequired = false
                    recommendedUsesSearchFallback = false
                    var deduped = group
                    deduped.videos = deduplicated(group.videos)
                    videoGroups = [deduped]
                }
            }

        case .subscriptions:
            if hasAuthToken {
                let group = try await api.fetchSubscriptions()
                if !Task.isCancelled {
                    isAuthRequired = group.videos.isEmpty
                    var deduped = group
                    deduped.videos = deduplicated(group.videos)
                        .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
                    videoGroups = deduped.videos.isEmpty ? [] : [deduped]
                }
            } else {
                let videos = await LocalSubscriptionFeedService.shared.fetchFeed(api: api)
                if !Task.isCancelled {
                    isAuthRequired = false
                    let deduped = deduplicated(videos)
                        .sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
                    videoGroups = deduped.isEmpty ? [] : [VideoGroup(title: "Subscriptions", videos: deduped)]
                }
            }

        case .history:
            guard historyEnabled else {
                if !Task.isCancelled {
                    videoGroups = []
                    isAuthRequired = false
                }
                return
            }
            let local = localHistory.videos
            do {
                var remote = try await api.fetchHistory()
                guard !Task.isCancelled else { return }
                remote.title = "YouTube history"
                remote.videos = deduplicated(remote.videos)
                let accountIDs = Set(remote.videos.map(\.id))
                WatchHistorySync.shared.confirm(videoIDs: accountIDs)
                let localOnly = local.filter { !accountIDs.contains($0.id) }
                videoGroups = remote.videos.isEmpty && remote.nextPageToken == nil ? [] : [remote]
                if !localOnly.isEmpty {
                    videoGroups.append(VideoGroup(title: "On this device", videos: localOnly))
                }
                isAuthRequired = false
            } catch {
                guard !Task.isCancelled else { return }
                videoGroups = local.isEmpty ? [] : [VideoGroup(title: "On this device", videos: local)]
                isAuthRequired = !hasAuthToken && local.isEmpty
                if hasAuthToken { self.error = error }
            }

        case .playlists:
            let playlists = try await api.fetchUserPlaylists()
            if !Task.isCancelled {
                isAuthRequired = playlists.isEmpty
                // Convert PlaylistInfo list into a VideoGroup of placeholder videos
                let videos = playlists.map { pl -> Video in
                    Video(
                        id: pl.id, title: pl.title, channelTitle: pl.videoCount.map { "\($0) videos" } ?? "",
                        thumbnailURL: pl.thumbnailURL, playlistId: pl.id)
                }
                videoGroups = videos.isEmpty ? [] : [VideoGroup(title: "Playlists", videos: videos)]
            }

        case .channels:
            if hasAuthToken {
                let channels = try await api.fetchSubscribedChannels()
                browseLog.notice("channels fetch complete: \(channels.count) channels, isCancelled=\(Task.isCancelled)")
                if !Task.isCancelled {
                    isAuthRequired = channels.isEmpty
                    subscribedChannels = channels
                    videoGroups = []
                    let chCount = subscribedChannels.count
                    let authReq = isAuthRequired
                    browseLog.notice("channels state set: subscribedChannels=\(chCount) isAuthRequired=\(authReq)")
                    // Background-enrich avatars — the guide/params approaches yield no thumbnails;
                    // fetch each channel's About tab concurrently to get the avatar URL.
                    if !channels.isEmpty {
                        enrichTask?.cancel()
                        enrichTask = Task { await self.enrichChannelAvatars() }
                    }
                }
            } else {
                let localChannels = await LocalSubscriptionStore.shared.allChannelsSortedBySubscriptionDate()
                browseLog.notice(
                    "channels (local): \(localChannels.count) followed channels sorted by subscription date, isCancelled=\(Task.isCancelled)"
                )
                if !Task.isCancelled {
                    isAuthRequired = false
                    subscribedChannels = localChannels.map { $0.toChannel() }
                    videoGroups = []
                }
            }

        case .shorts:
            let group = try await api.fetchShorts()
            if !Task.isCancelled { videoGroups = group.videos.isEmpty ? [] : [group] }

        case .music:
            let group = try await api.fetchMusic()
            if !Task.isCancelled { videoGroups = [group] }

        case .gaming:
            let group = try await api.fetchGaming()
            if !Task.isCancelled { videoGroups = [group] }

        case .news:
            let rows = try await api.fetchNewsRows(continuationToken: nil)
            if !Task.isCancelled { videoGroups = rows }

        case .live:
            let group = try await api.fetchLive()
            if !Task.isCancelled { videoGroups = [group] }

        case .sports:
            let group = try await api.fetchSports()
            if !Task.isCancelled { videoGroups = [group] }

        case .watchLater:
            // #125: direct "Watch Later" home tab, easier access than Library > Playlists >
            // Watch Later. Stamps playlistId = "WL" on each video (parsePlaylistVideoRenderer
            // doesn't set it) so VideoCardView's Remove/Move-to-Playlist actions work here too
            // (VideoCardView falls back to video.playlistId when its explicit currentPlaylistId
            // parameter isn't passed — this section renders through the generic BrowseView
            // grid, which doesn't thread section context per-card).
            if !hasAuthToken {
                if !Task.isCancelled {
                    isAuthRequired = true
                    videoGroups = []
                }
            } else {
                var group = try await api.fetchPlaylistVideos(playlistId: "WL", continuationToken: nil)
                // #157: a video just added via this app can be momentarily missing here —
                // YouTube's own playlist index doesn't always reflect an add immediately, so even
                // an explicit pull-to-refresh right after saving can race it. One short delayed
                // re-fetch covers that window. Only *recent* saves count: the persisted membership
                // set is never pruned and only this first page is compared, so using it would add
                // a delay + second fetch to every load for anyone with an old or deep entry.
                let justSaved = watchLaterMembership.recentlySaved(within: 120)
                let fetchedIds = Set(group.videos.map(\.id))
                if !justSaved.isEmpty, !justSaved.isSubset(of: fetchedIds), !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    if !Task.isCancelled {
                        group = try await api.fetchPlaylistVideos(playlistId: "WL", continuationToken: nil)
                    }
                }
                if !Task.isCancelled {
                    isAuthRequired = false
                    var stamped = group
                    stamped.videos = group.videos.map { video -> Video in
                        var video = video
                        video.playlistId = "WL"
                        return video
                    }
                    videoGroups = stamped.videos.isEmpty ? [] : [stamped]
                }
            }

        case .settings:
            break
        }
        if !Task.isCancelled { loadedAt = Date() }
    }

    private func fetchNextPage(for section: BrowseSection, autoChainDepth: Int = 0) async {
        let generation = homePreloadGeneration
        guard let token = paginationGroup?.nextPageToken else {
            browseLog.notice("fetchNextPage: no token for section=\(section.title) — skipping")
            return
        }
        browseLog.notice("fetchNextPage start: section=\(section.title) token=\(token.prefix(20))…")
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            switch section.type {
            case .home:
                guard !homeFeedConsumedTokens.contains(token) else {
                    if !videoGroups.isEmpty { videoGroups[videoGroups.count - 1].nextPageToken = nil }
                    return
                }
                let newRows = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchHomeRows(continuationToken: token)
                }
                if Task.isCancelled || currentSection != section || homePreloadGeneration != generation {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    // Deduplicate new rows against all videos already in the feed.
                    // YouTube continuation responses occasionally re-include videos
                    // from earlier pages, causing blank cells in the grid.
                    let existingIds = Set(videoGroups.flatMap(\.videos).map(\.id))
                    var seenInPage = existingIds
                    var filteredRows = newRows.map { row -> VideoGroup in
                        var copy = row
                        copy.videos = row.videos.filter { seenInPage.insert($0.id).inserted }
                        return copy
                    }.filter { !$0.videos.isEmpty }
                    let count = filteredRows.flatMap(\.videos).count
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(count) nextToken=\(newRows.last?.nextPageToken != nil)"
                    )
                    // Consume the old token even when this page contains only duplicates.
                    // A filtered-out final shelf may still carry the next feed token.
                    let nextToken = newRows.last?.nextPageToken
                    homeFeedConsumedTokens.insert(token)
                    let advancingToken = nextToken.flatMap { homeFeedConsumedTokens.contains($0) ? nil : $0 }
                    if !videoGroups.isEmpty { videoGroups[videoGroups.count - 1].nextPageToken = nil }
                    if !filteredRows.isEmpty {
                        filteredRows[filteredRows.count - 1].nextPageToken = advancingToken
                        videoGroups.append(contentsOf: filteredRows)
                    } else if !videoGroups.isEmpty {
                        videoGroups[videoGroups.count - 1].nextPageToken = advancingToken
                    }
                }
            case .recommended:
                if recommendedUsesSearchFallback {
                    browseLog.notice("fetchNextPage: Recommended using search fallback path")
                    let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                        try await api.search(query: "popular", continuationToken: token, filter: .default)
                    }
                    if Task.isCancelled {
                        browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                    } else {
                        browseLog.notice(
                            "fetchNextPage success (search fallback): section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                        )
                        mergeIntoFirstGroup(group)
                    }
                } else {
                    let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                        try await api.fetchHome(continuationToken: token)
                    }
                    if Task.isCancelled {
                        browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                    } else {
                        browseLog.notice(
                            "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                        )
                        mergeIntoFirstGroup(group)
                    }
                }
            case .subscriptions:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchSubscriptions(continuationToken: token)
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                    )
                    // Append new videos at the bottom without re-sorting. Re-sorting the
                    // already-rendered feed after every page reorders visible rows mid-scroll,
                    // which is jarring. The initial load (loadContent) sorts once before
                    // anything is on screen; subsequent pages are simply appended in the
                    // order the API returns them.
                    mergeIntoFirstGroup(group)
                }
            case .history:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchHistory(continuationToken: token)
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                    )
                    var advancing = group
                    if advancing.nextPageToken == token { advancing.nextPageToken = nil }
                    mergeIntoFirstGroup(advancing)
                    let accountIDs = Set(videoGroups.first?.videos.map(\.id) ?? [])
                    WatchHistorySync.shared.confirm(videoIDs: accountIDs)
                    for index in videoGroups.indices.dropFirst() {
                        videoGroups[index].videos.removeAll { accountIDs.contains($0.id) }
                    }
                    videoGroups.removeAll { $0.videos.isEmpty && $0.nextPageToken == nil }
                    // Auto-chain: when every video on this page is a Short, the view's
                    // .onAppear sentinel won't re-fire (the visible filtered list doesn't
                    // grow). Immediately fetch the next page so history keeps loading.
                    if autoChainDepth < 5,
                        group.videos.allSatisfy(\.isShort),
                        group.nextPageToken != nil
                    {
                        browseLog.notice(
                            "fetchNextPage auto-chain (all-Shorts page): section=\(section.title) depth=\(autoChainDepth)"
                        )
                        await fetchNextPage(for: section, autoChainDepth: autoChainDepth + 1)
                    }
                }
            case .channels:
                break  // channel list doesn't paginate via videoGroups
            case .shorts:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchShortsMore(continuationToken: token)
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    let before = videoGroups.first?.videos.count ?? 0
                    mergeIntoFirstGroup(group)
                    let after = videoGroups.first?.videos.count ?? 0
                    let added = after - before
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(added) nextToken=\(group.nextPageToken != nil)"
                    )
                    if added == 0 {
                        consecutiveEmptyShortPages += 1
                        browseLog.notice("fetchNextPage: Shorts empty page #\(consecutiveEmptyShortPages)")
                        if consecutiveEmptyShortPages >= 3 {
                            // API is cycling through already-seen or empty results.
                            // Clear the token so the scroll-trigger sentinel stops looping.
                            browseLog.notice(
                                "fetchNextPage: clearing Shorts token after \(consecutiveEmptyShortPages) consecutive empty pages"
                            )
                            videoGroups[0].nextPageToken = nil
                            consecutiveEmptyShortPages = 0
                        }
                    } else {
                        consecutiveEmptyShortPages = 0
                    }
                }
            case .music:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchMusic()
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                    )
                    mergeIntoFirstGroup(group)
                }
            case .gaming:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchGaming()
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                    )
                    mergeIntoFirstGroup(group)
                }
            case .news:
                let rows = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchNewsRows(continuationToken: token)
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    // Consume the old page token before appending new shelves.
                    if !videoGroups.isEmpty { videoGroups[videoGroups.count - 1].nextPageToken = nil }
                    var nextRows = rows
                    if nextRows.last?.nextPageToken == token {
                        nextRows[nextRows.count - 1].nextPageToken = nil
                    }
                    videoGroups.append(contentsOf: nextRows)
                }
            case .live:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchLive()
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                    )
                    mergeIntoFirstGroup(group)
                }
            case .sports:
                let group = try await retryWithBackoff(label: "BrowseVM[\(section.title)]") {
                    try await api.fetchSports()
                }
                if Task.isCancelled {
                    browseLog.notice("fetchNextPage cancelled: section=\(section.title)")
                } else {
                    browseLog.notice(
                        "fetchNextPage success: section=\(section.title) newVideos=\(group.videos.count) nextToken=\(group.nextPageToken != nil)"
                    )
                    mergeIntoFirstGroup(group)
                }
            default:
                break
            }
        } catch {
            if !Task.isCancelled {
                browseLog.error("fetchNextPage failed: section=\(section.title) error=\(String(describing: error))")
                self.error = error
            }
        }
    }

    /// Appends `group.videos` into `videoGroups[0]` and updates its pagination token.
    /// Falls back to inserting `group` as a new group if none exist yet.
    private func mergeIntoFirstGroup(_ group: VideoGroup) {
        if videoGroups.isEmpty {
            videoGroups.append(group)
        } else {
            // Use a growing set so duplicate IDs within group.videos itself
            // (same video appearing twice in one page) are also caught.
            var seenIds = Set(videoGroups[0].videos.map(\.id))
            let newVideos = group.videos.filter { seenIds.insert($0.id).inserted }
            videoGroups[0].videos.append(contentsOf: newVideos)
            videoGroups[0].nextPageToken = group.nextPageToken
        }
    }

    /// Returns `videos` with duplicate IDs removed, preserving first-occurrence order.
    private func deduplicated(_ videos: [Video]) -> [Video] {
        var seen = Set<String>()
        return videos.filter { seen.insert($0.id).inserted }
    }

    // MARK: - Channel avatar enrichment

    /// Concurrently fetches the avatar thumbnail URL for each subscribed channel and
    /// patches it into `subscribedChannels` as results arrive.
    ///
    /// The TV subscription feed only returns video tiles (no channel avatars), so we
    /// fetch each channel's About tab to get the avatar URL. Requests are fired
    /// concurrently. The task is cancelled automatically when the user leaves the
    /// Channels section (enrichTask?.cancel() in loadContent).
    private func enrichChannelAvatars() async {
        let snapshot = subscribedChannels
        guard !snapshot.isEmpty else { return }
        let missing = snapshot.filter { $0.thumbnailURL == nil }
        guard !missing.isEmpty else { return }
        browseLog.notice("enrichChannelAvatars: fetching avatars for \(missing.count) channels")

        let apiRef = api
        let indexByID: [String: Int] = Dictionary(
            uniqueKeysWithValues: snapshot.enumerated().map { ($1.id, $0) }
        )

        await withTaskGroup(of: (String, URL?).self) { group in
            for channel in missing {
                guard !Task.isCancelled else { break }
                let channelId = channel.id
                group.addTask {
                    let url = try? await apiRef.fetchChannelThumbnailURL(channelId: channelId)
                    return (channelId, url)
                }
            }
            for await (channelId, thumbURL) in group {
                guard !Task.isCancelled else { break }
                guard let thumbURL,
                    let idx = indexByID[channelId],
                    idx < self.subscribedChannels.count
                else { continue }
                self.subscribedChannels[idx].thumbnailURL = thumbURL
            }
        }

        let finalCount = self.subscribedChannels.filter { $0.thumbnailURL != nil }.count
        let total = self.subscribedChannels.count
        browseLog.notice("enrichChannelAvatars done: \(finalCount)/\(total) have avatars")
    }
}
