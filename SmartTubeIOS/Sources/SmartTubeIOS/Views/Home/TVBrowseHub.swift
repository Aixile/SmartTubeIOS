#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// A TV destination keeps YouTube's named shelves and remote-first navigation.
struct TVBrowseHub: View {
    let api: InnerTubeAPI
    @Environment(BrowseViewModel.self) private var browse
    @Environment(SettingsStore.self) private var store
    @Environment(AuthService.self) private var auth
    @State private var topics: RecommendationTopicsViewModel
    @State private var destination = BrowseSection.SectionType.home.rawValue
    @State private var selectedVideo: Video?
    @State private var selectedPlaylist: Video?
    @State private var channelDestination: ChannelDestination?
    @State private var showsRegion = false
    @State private var hasLoaded = false
    @State private var settingsCategoryFocusRequest = 0
    @State private var subscriptionsChannelFocusRequest = 0
    @State private var subscriptionsRefreshRequest = 0
    @State private var sidebarIsFocused = true
    @State private var sidebarFocusRequest = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var contentFocusScope
    @Environment(\.resetFocus) private var resetFocus

    init(api: InnerTubeAPI) {
        self.api = api
        _topics = State(initialValue: RecommendationTopicsViewModel(api: api))
    }

    private var section: BrowseSection.SectionType? {
        BrowseSection.SectionType(rawValue: destination)
    }
    private var title: String {
        section?.defaultTitle ?? (destination == "search" ? "Search" : "Library")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            TVBrowseSidebar(
                selection: destination, expanded: sidebarIsFocused, focusRequest: sidebarFocusRequest,
                onSelect: selectDestination,
                onExit: {
                    resetFocus(in: contentFocusScope)
                    if section == .settings { settingsCategoryFocusRequest += 1 }
                    if section == .subscriptions { subscriptionsChannelFocusRequest += 1 }
                },
                onFocusChange: { sidebarIsFocused = $0 }
            )
            .frame(
                width: sidebarIsFocused ? TVBrowseLayout.sidebarWidth : TVBrowseLayout.compactSidebarWidth,
                alignment: .leading
            )
            .zIndex(2)
            VStack(alignment: .leading, spacing: 20) {
                if section != nil { header }
                destinationContent
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .focusScope(contentFocusScope)
            .focusSection()
            .modifier(
                TVBackToSidebarModifier(
                    enabled: section == .home || destination == "search",
                    onBack: { sidebarFocusRequest += 1 })
            )
        }
        .padding(.top, 24)
        .padding(.leading, 24)
        .padding(.bottom, 24)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: sidebarIsFocused)
        .background {
            TVGlassBackdrop()
        }
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
        .toolbar(.hidden, for: .navigationBar)
        .task {
            guard !hasLoaded else { return }
            await api.setFeedCountry(store.settings.feedCountryCode)
            guard !Task.isCancelled else { return }
            // The app entry point owns authentication. Start the selected feed
            // after the country is applied, without overwriting a remote selection.
            if let section, section != .settings { browse.reload(section: BrowseSection(type: section)) }
            hasLoaded = true
            await topics.loadTopics()
        }
        .onChange(of: store.settings.feedCountryCode) { _, code in
            topics.reset()
            Task {
                await api.setFeedCountry(code)
                guard store.settings.feedCountryCode == code else { return }
                await topics.loadTopics()
            }
        }
        .task {
            for await notification in NotificationCenter.default.notifications(named: .openChannel) {
                guard let id = notification.userInfo?["channelId"] as? String, !id.isEmpty else { continue }
                channelDestination = ChannelDestination(channelId: id)
            }
        }
        .navigationDestination(item: $selectedVideo) { PlayerView(video: $0, api: api) }
        .onChange(of: WatchHistorySync.shared.pendingCount) { old, new in
            if old > 0, new == 0, section == .history { reload() }
        }
        .navigationDestination(item: $selectedPlaylist) {
            PlaylistView(playlistId: $0.id, playlistTitle: $0.title, api: api)
        }
        .navigationDestination(item: $channelDestination) { ChannelView(channelId: $0.channelId) }
        .sheet(isPresented: $showsRegion) { FeedCountryPicker() }
    }

    private func selectDestination(_ id: String) {
        destination = id
        topics.select(nil)
        if let type = BrowseSection.SectionType(rawValue: id), type != .settings {
            browse.select(section: BrowseSection(type: type))
        }
    }

    private var header: some View {
        @Bindable var settings = store
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text(section == .news ? "FROM YOUR REGION" : (section == .home ? "FOR YOU" : "BROWSE"))
                    .font(.system(size: 13, weight: .bold)).tracking(3)
                    .foregroundStyle(.white.opacity(0.45))
                Text(title).font(.system(size: 42, weight: .bold))
                if section == .home {
                    Text(
                        auth.isSignedIn
                            ? "Recommended for you · \(groups.flatMap(\.videos).count) videos"
                            : "Sign in for personalized recommendations"
                    )
                    .font(.system(size: 22)).foregroundStyle(.secondary)
                } else if section == .history {
                    Text(
                        WatchHistorySync.shared.pendingCount > 0
                            ? "\(WatchHistorySync.shared.pendingCount) new watches waiting to sync"
                            : "YouTube account and this device"
                    )
                    .font(.system(size: 22)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 20)
            if section == .home { TVHomeTools(topics: topics, filter: $settings.settings.homeVideoFilter) }
            if section == .history, WatchHistorySync.shared.pendingCount > 0 {
                TVToolbarButton(action: { WatchHistorySync.shared.retry() }) {
                    Text(WatchHistorySync.shared.isSyncing ? "Syncing…" : "Sync now")
                }
                .accessibilityIdentifier(AccessibilityID.History.sync)
            }
            if section != .settings {
                TVToolbarButton(action: { showsRegion = true }) {
                    Label(FeedCountry.name(for: settings.settings.feedCountryCode), systemImage: AppSymbol.globe)
                        .frame(maxWidth: 260)
                }
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Feed country: \(FeedCountry.name(for: settings.settings.feedCountryCode))")
                .accessibilityIdentifier(AccessibilityID.TVBrowse.region)
                TVToolbarButton(action: reload) {
                    Image(systemName: AppSymbol.refresh)
                }
                .accessibilityLabel("Refresh feed")
                .accessibilityIdentifier(AccessibilityID.TVBrowse.refresh)
            }
        }
        .appGlassGrouping(spacing: 16)
        .padding(.leading, 24)
        .padding(.trailing, TVBrowseLayout.horizontalInset)
        .padding(.bottom, 12)
        .focusSection()
    }

    @ViewBuilder private var destinationContent: some View {
        if destination == "search" {
            SearchView()
        } else if destination == "library" {
            LibraryView()
        } else if section == .settings {
            SettingsView()
                .environment(\.tvSettingsCategoryFocusRequest, settingsCategoryFocusRequest)
        } else if section == .subscriptions {
            TVSubscriptionsView(
                api: api, focusRequest: subscriptionsChannelFocusRequest,
                refreshRequest: subscriptionsRefreshRequest,
                onSelectVideo: open,
                onOpenChannel: { channelDestination = ChannelDestination(channelId: $0.id) })
        } else if section == .home, topics.selectedTopic != nil {
            TopicRecommendationsView(model: topics, settings: store.settings) { video, _ in open(video) }
        } else {
            shelves
        }
    }

    private struct Shelf: Identifiable {
        let id: String
        let title: String?
        let videos: [Video]
        var hasMore = false
    }

    private var groups: [Shelf] {
        let filter = section == .home ? store.settings.homeVideoFilter : HomeVideoFilter()
        if filter.grouping != .none {
            let videos = filter.apply(to: browse.videoGroups.flatMap(\.videos), settings: store.settings)
            return filter.groups(in: videos).map { Shelf(id: $0.id, title: $0.title, videos: $0.videos) }
        }
        return browse.videoGroups.compactMap { row in
            let videos = filter.apply(to: row.videos, settings: store.settings)
            return videos.isEmpty
                ? nil
                : Shelf(
                    id: row.id.uuidString, title: row.title, videos: videos,
                    hasMore: section == .home && row.shelfContinuationToken != nil)
        }
    }

    private var isPreparingFeed: Bool {
        !hasLoaded || (groups.isEmpty && (browse.isLoading || browse.isLoadingMore))
    }

    private var shelves: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: videoGridRowSpacing) {
                if isPreparingFeed {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 400)
                }
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(group.title ?? title)
                            .font(.system(size: 30, weight: .bold))
                            .padding(.horizontal, 24)
                        TVYouTubeShelf(
                            videos: group.videos, focusScope: contentFocusScope,
                            prefersInitialFocus: group.id == groups.first?.id, onSelect: open,
                            onLoadMore: group.hasMore
                                ? {
                                    if let id = UUID(uuidString: group.id) { browse.loadMoreHomeShelf(id: id) }
                                } : nil
                        ) { video in
                            browse.prefetchMoreIfNeeded(visibleVideo: video)
                        }
                    }
                    .focusSection()
                }
                if let error = browse.error {
                    Text(error.localizedDescription).foregroundStyle(.secondary)
                    Button("Try again") { reload() }
                } else if browse.isAuthRequired {
                    ContentUnavailableView(
                        "Sign in to see this feed", systemImage: AppSymbol.personCircle,
                        description: Text("Open Settings to connect your YouTube account."))
                } else if groups.isEmpty, !isPreparingFeed {
                    ContentUnavailableView(
                        "No videos available", systemImage: AppSymbol.tvMediabox,
                        description: Text("Try refreshing, adjusting filters, or choosing another feed country."))
                }
                if browse.isLoadingMore { ProgressView() }
                if section == .home, !browse.videoGroups.isEmpty, browse.error == nil {
                    TVToolbarButton(action: {
                        Task { await browse.loadMoreHomeRecommendations(settings: store.settings) }
                    }) {
                        Label(
                            browse.canLoadMoreHomeRecommendations(settings: store.settings)
                                ? "More recommendations" : "Find more recommendations",
                            systemImage: AppSymbol.chevronDown)
                    }
                    .onAppear {
                        Task { await browse.loadMoreHomeRecommendations(settings: store.settings) }
                    }
                    .accessibilityIdentifier(AccessibilityID.TVBrowse.loadMore)
                } else if section != .home, let last = browse.paginationGroup, let token = last.nextPageToken,
                    let video = last.videos.last, browse.error == nil
                {
                    TVToolbarButton(action: { browse.loadMoreIfNeeded(lastVideo: video) }) {
                        Label("More videos", systemImage: AppSymbol.chevronDown)
                    }
                    .id(token)
                    .onAppear { browse.loadMoreIfNeeded(lastVideo: video) }
                    .accessibilityIdentifier(AccessibilityID.TVBrowse.loadMore)
                }
            }
            .padding(.vertical, 16)
        }
        .task(id: browse.isLoading) {
            if !browse.isLoading, section == .home { await browse.preloadHomeRecommendations(settings: store.settings) }
        }
        .refreshable { reload() }
        .clipped()
        .accessibilityIdentifier(AccessibilityID.TVBrowse.shelves)
    }

    private func reload() {
        if section == .subscriptions { subscriptionsRefreshRequest += 1 }
        if section == .home, topics.selectedTopic != nil {
            topics.retry()
        } else {
            browse.loadContent(refresh: true, source: "tvRefresh")
        }
    }

    private func open(_ video: Video) {
        if video.playlistId == video.id { selectedPlaylist = video } else { selectedVideo = video }
    }

}

/// Only Home content owns this handler; the sidebar remains outside its responder
/// chain, so Back there retains the system behavior. Keep the hierarchy stable
/// as focus moves between the content and sidebar.
private struct TVBackToSidebarModifier: ViewModifier {
    let enabled: Bool
    let onBack: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.onExitCommand(perform: onBack)
        } else {
            content
        }
    }
}

private struct TVYouTubeShelf: View {
    let videos: [Video]
    let focusScope: Namespace.ID
    let prefersInitialFocus: Bool
    let onSelect: (Video) -> Void
    var onLoadMore: (() -> Void)? = nil
    let onApproachEnd: (Video) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 32) {
                ForEach(videos) { video in
                    VideoCardView(video: video, onSelect: { onSelect(video) })
                        .frame(width: TVBrowseLayout.shelfCardWidth)
                        .prefersDefaultFocus(prefersInitialFocus && video.id == videos.first?.id, in: focusScope)
                        .accessibilityIdentifier(AccessibilityID.Channel.videoCard(video.id))
                        .onAppear { onApproachEnd(video) }
                }
                if let onLoadMore {
                    TVToolbarButton(action: onLoadMore) {
                        Label("More videos", systemImage: AppSymbol.chevronRight)
                    }
                    .accessibilityIdentifier(AccessibilityID.TVBrowse.shelfMore(videos.first?.id ?? "empty"))
                    .frame(height: TVBrowseLayout.shelfHeight - TVBrowseLayout.shelfVerticalInset * 2)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, TVBrowseLayout.shelfVerticalInset)
        }
        .frame(height: TVBrowseLayout.shelfHeight)
        .focusSection()
    }
}
#endif
