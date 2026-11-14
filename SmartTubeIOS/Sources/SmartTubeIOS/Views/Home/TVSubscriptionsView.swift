#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// A channel rail keeps subscriptions one remote press away from their videos.
struct TVSubscriptionsView: View {
    let api: InnerTubeAPI
    let focusRequest: Int
    let refreshRequest: Int
    let onSelectVideo: (Video) -> Void
    let onOpenChannel: (Channel) -> Void
    @Environment(BrowseViewModel.self) private var feed
    @Environment(AuthService.self) private var auth
    @Environment(SettingsStore.self) private var store
    @State private var channels: BrowseViewModel
    @State private var uploads: ChannelViewModel
    @State private var selectedChannel: Channel?
    @State private var query = ""
    @FocusState private var focusedChannel: String?

    private static let allVideosID = "all"
    private static let railWidth: CGFloat = 300
    private static let avatarSize: CGFloat = 48
    private static let columns = Array(
        repeating: GridItem(.flexible(), spacing: videoGridRowSpacing), count: TVBrowseLayout.columns - 1)

    private struct LoadContext: Equatable {
        let token: String?
        let refresh: Int
    }

    init(
        api: InnerTubeAPI, focusRequest: Int, refreshRequest: Int,
        onSelectVideo: @escaping (Video) -> Void, onOpenChannel: @escaping (Channel) -> Void
    ) {
        self.api = api
        self.focusRequest = focusRequest
        self.refreshRequest = refreshRequest
        self.onSelectVideo = onSelectVideo
        self.onOpenChannel = onOpenChannel
        _channels = State(initialValue: BrowseViewModel(api: api, initialSection: BrowseSection(type: .channels)))
        _uploads = State(initialValue: ChannelViewModel(api: api))
    }

    private var visibleChannels: [Channel] {
        channels.subscribedChannels
            .filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private var videos: [Video] {
        let source = selectedChannel == nil ? feed.videoGroups.flatMap(\.videos) : uploads.videos
        return source.filter {
            (!store.settings.hideShorts || !$0.isShort)
                && (!store.settings.hideLiveShorts || !($0.isShort && $0.isLive))
                && (!store.settings.hideVideoPremieres || !$0.isUpcoming)
                && (!store.settings.hideWatchedVideos || !$0.isWatched(threshold: store.settings.hideWatchedThreshold))
        }
    }

    private var loading: Bool { selectedChannel == nil ? feed.isLoading || feed.isLoadingMore : uploads.isLoading }
    private var loadError: Error? { selectedChannel == nil ? feed.error : uploads.error }
    private var hasMore: Bool { selectedChannel == nil ? feed.videoGroups.last?.nextPageToken != nil : uploads.hasMore }

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            channelRail.frame(width: Self.railWidth)
            videoFeed.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.leading, 24).padding(.trailing, TVBrowseLayout.horizontalInset)
        .accessibilityIdentifier(AccessibilityID.TVSubscriptions.view)
        .task(id: LoadContext(token: auth.accessToken, refresh: refreshRequest)) {
            selectedChannel = nil
            await channels.updateAuthToken(auth.accessToken)
            guard !Task.isCancelled else { return }
            if auth.accessToken == nil { channels.reload(section: BrowseSection(type: .channels)) }
        }
        .onChange(of: focusRequest) { _, _ in focusChannelRail() }
    }

    private var channelRail: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Your channels").font(.system(size: 24, weight: .bold))
                Spacer(minLength: 4)
                Text("\(channels.subscribedChannels.count)").font(.system(size: 18)).foregroundStyle(.secondary)
            }
            TextField("Find a channel", text: $query)
                .font(.system(size: 20))
                .accessibilityIdentifier(AccessibilityID.TVSubscriptions.search)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        channelButton(nil)
                        ForEach(visibleChannels) { channel in channelButton(channel) }
                        if channels.isLoading { ProgressView().padding(20) }
                        if channels.error != nil {
                            Text("Couldn’t load channels").font(.system(size: 18)).foregroundStyle(.secondary)
                            Button("Try again") { reloadChannels() }
                        } else if visibleChannels.isEmpty, !channels.isLoading {
                            Text(query.isEmpty ? "Follow channels to see them here" : "No matching channels")
                                .font(.system(size: 18)).foregroundStyle(.secondary).padding(.vertical, 20)
                        }
                    }
                }
                .onChange(of: focusedChannel) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
        }
        .padding(18)
        .appGlassSurface(cornerRadius: 26)
        .focusSection()
        .accessibilityIdentifier(AccessibilityID.TVSubscriptions.channels)
    }

    private func channelButton(_ channel: Channel?) -> some View {
        let id = channel?.id ?? Self.allVideosID
        let focused = focusedChannel == id
        let selected = selectedChannel?.id == channel?.id
        return Button {
            selectedChannel = channel
            if let channel { uploads.load(channelId: channel.id) }
        } label: {
            HStack(spacing: 14) {
                if let channel {
                    avatar(channel)
                } else {
                    Image(systemName: AppSymbol.subscriptions)
                        .font(.system(size: 25)).frame(width: Self.avatarSize, height: Self.avatarSize)
                }
                Text(channel?.title ?? "All videos")
                    .font(.system(size: 21, weight: selected ? .semibold : .medium))
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 12)
            .foregroundStyle(focused ? Color.black : Color.white)
            .background(
                focused ? Color.white : Color.white.opacity(selected ? 0.12 : 0),
                in: RoundedRectangle(cornerRadius: 18)
            )
            .overlay(alignment: .leading) {
                if selected, !focused {
                    Capsule().fill(TVBrowseLayout.brandGradient).frame(width: 3, height: 26)
                }
            }
        }
        .buttonStyle(TVHomeNavigationButtonStyle())
        .focusEffectDisabled()
        .focused($focusedChannel, equals: id)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(AccessibilityID.TVSubscriptions.channel(id))
        .id(id)
    }

    private func avatar(_ channel: Channel) -> some View {
        AsyncImage(url: channel.thumbnailURL) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Text(String(channel.title.prefix(1)))
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(TVBrowseLayout.brandGradient)
        }
        .frame(width: Self.avatarSize, height: Self.avatarSize).clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var videoFeed: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(selectedChannel?.title ?? "Latest uploads")
                    .font(.system(size: 30, weight: .bold)).lineLimit(1)
                Spacer(minLength: 16)
                if let selectedChannel {
                    TVToolbarButton(action: { onOpenChannel(selectedChannel) }) {
                        Label("Channel", systemImage: AppSymbol.personRectangle)
                    }
                    .accessibilityIdentifier(AccessibilityID.TVSubscriptions.openChannel)
                }
            }
            ScrollView {
                LazyVGrid(columns: Self.columns, alignment: .leading, spacing: videoGridRowSpacing) {
                    ForEach(videos) { video in
                        VideoCardView(video: video, onSelect: { onSelectVideo(video) })
                            .accessibilityIdentifier(AccessibilityID.Channel.videoCard(video.id))
                            .onAppear { if video.id == videos.last?.id, loadError == nil { loadMore() } }
                    }
                }
                .padding(.vertical, 12)
                if loading { ProgressView().padding(24) }
                if loadError != nil {
                    Text("Couldn’t load videos").foregroundStyle(.secondary)
                    TVToolbarButton(action: retryVideos) { Text("Try again") }
                } else if videos.isEmpty, !loading {
                    ContentUnavailableView("No videos available", systemImage: AppSymbol.tvMediabox)
                }
                if hasMore, !loading, loadError == nil {
                    TVToolbarButton(action: loadMore) { Text("Load more videos") }
                        .padding(.vertical, 20)
                }
            }
            .id(selectedChannel?.id ?? Self.allVideosID)
            .clipped()
            .focusSection()
            .accessibilityIdentifier(AccessibilityID.TVSubscriptions.videos)
            .onMoveCommand { direction in
                if direction == .left { focusChannelRail() }
            }
        }
    }

    private func focusChannelRail() { focusedChannel = selectedChannel?.id ?? Self.allVideosID }
    private func reloadChannels() { channels.reload(section: BrowseSection(type: .channels)) }
    private func retryVideos() {
        if let selectedChannel { uploads.load(channelId: selectedChannel.id) } else { feed.loadContent(refresh: true) }
    }
    private func loadMore() {
        if selectedChannel != nil {
            uploads.loadMore()
        } else if let last = feed.videoGroups.last?.videos.last {
            feed.loadMoreIfNeeded(lastVideo: last)
        }
    }
}
#endif
