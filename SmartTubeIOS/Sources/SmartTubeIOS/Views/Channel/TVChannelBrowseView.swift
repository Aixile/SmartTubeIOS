#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// Channel browsing has its own TV viewport and three-column, remote-focused grid.
struct TVChannelBrowseView: View {
    let channel: Channel?
    let videos: [Video]
    let loadedCount: Int
    @Binding var filter: ChannelVideoFilter
    let isLoading: Bool
    let hasMore: Bool
    let canLoadMore: Bool
    let followTitle: String?
    var followEnabled = true
    var backTitle = "Back"
    let onBack: () -> Void
    let onSelect: (Video) -> Void
    let onLoadMore: () -> Void
    let onFollow: () -> Void
    @State private var panel: Panel?

    private enum Panel { case filters, sort, access, watchStatus, duration, search }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.045, green: 0.04, blue: 0.075), .black],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 28) {
                header
                tools
                videoGrid
            }
            .padding(.horizontal, TVBrowseLayout.horizontalInset)
            .padding(.top, 40)
            .padding(.bottom, 24)
            .disabled(panel != nil)
            if let panel { panelContent(panel) }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .accessibilityIdentifier(AccessibilityID.Channel.view)
    }

    private var header: some View {
        HStack(spacing: 28) {
            TVToolbarButton(action: onBack) { Label(backTitle, systemImage: AppSymbol.chevronLeft) }
                .accessibilityIdentifier(AccessibilityID.TVPlayerOptions.returnToVideo)
            AsyncImage(url: channel?.thumbnailURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: AppSymbol.personCircle)
                    .resizable().scaledToFit().foregroundStyle(.white.opacity(0.35))
            }
            .frame(width: 96, height: 96).clipShape(Circle())
            VStack(alignment: .leading, spacing: 10) {
                Text(channel?.title ?? "Channel")
                    .font(.system(size: 40, weight: .bold)).lineLimit(1)
                    .accessibilityIdentifier(AccessibilityID.Channel.title)
                HStack(spacing: 20) {
                    if let subscribers = channel?.subscriberCount, !subscribers.isEmpty {
                        Text(subscribers)
                            .accessibilityIdentifier(AccessibilityID.Channel.subscribers)
                    }
                    Text("\(loadedCount) videos")
                        .accessibilityIdentifier(AccessibilityID.Channel.resultCount)
                }
                .font(.system(size: 23)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let followTitle {
                TVToolbarButton(action: onFollow) { Text(followTitle) }
                    .disabled(!followEnabled)
                    .accessibilityIdentifier(AccessibilityID.Channel.followButton)
            }
        }
        .frame(height: 112)
        .focusSection()
        .accessibilityIdentifier(AccessibilityID.Channel.header)
    }

    private var tools: some View {
        HStack(spacing: 14) {
            ForEach(ChannelVideoFilter.Kind.allCases, id: \.self) { kind in
                TVToolbarButton(action: { filter.kind = kind }) {
                    HStack(spacing: 8) {
                        if filter.kind == kind { Image(systemName: AppSymbol.checkmark) }
                        Text(kindTitle(kind))
                    }
                }
                .accessibilityAddTraits(filter.kind == kind ? [.isSelected] : [])
            }
            Spacer(minLength: 16)
            TVToolbarButton(action: { panel = .search }) { Label("Search", systemImage: AppSymbol.search) }
                .accessibilityIdentifier(AccessibilityID.Channel.searchButton)
            TVToolbarButton(action: { panel = .sort }) { Label("Sort", systemImage: AppSymbol.sort) }
                .accessibilityIdentifier(AccessibilityID.Channel.sortMenu)
            TVToolbarButton(action: { panel = .filters }) {
                Label(
                    filter.activeCount > 0 ? "Filters (\(filter.activeCount))" : "Filters",
                    systemImage: AppSymbol.filters)
            }
            .accessibilityIdentifier(AccessibilityID.Channel.filtersButton)
        }
        .focusSection()
        .accessibilityIdentifier(AccessibilityID.Channel.browseHeader)
    }

    private func kindTitle(_ kind: ChannelVideoFilter.Kind) -> String {
        switch kind {
        case .live: "Live"
        case .archives: "Archives"
        default: kind.rawValue
        }
    }

    private var videoGrid: some View {
        ScrollView {
            LazyVGrid(columns: videoGridColumns, alignment: .leading, spacing: videoGridRowSpacing) {
                ForEach(videos) { video in
                    VideoCardView(video: video, onSelect: { onSelect(video) })
                        .accessibilityIdentifier(AccessibilityID.Channel.videoCard(video.id))
                        .onAppear {
                            if video.id == videos.last?.id, hasMore, canLoadMore, !filter.isActive { onLoadMore() }
                        }
                }
            }
            .padding(.vertical, 12)
            if isLoading {
                ProgressView("Loading videos…").padding(24)
            } else if videos.isEmpty {
                ContentUnavailableView("No matching videos", systemImage: AppSymbol.search)
                if filter.isActive {
                    TVToolbarButton(action: { filter = ChannelVideoFilter() }) { Text("Clear filters") }
                }
            }
            if hasMore && !isLoading {
                TVToolbarButton(action: onLoadMore) { Text("Load more videos") }
                    .padding(.vertical, 24)
                    .accessibilityIdentifier(AccessibilityID.Channel.loadMore)
            }
        }
        .clipped()
        .accessibilityIdentifier(AccessibilityID.Channel.videoGrid)
    }

    @ViewBuilder private func panelContent(_ panel: Panel) -> some View {
        switch panel {
        case .sort:
            choices("Sort videos", identifier: AccessibilityID.Channel.sort, selection: $filter.sort, back: nil)
        case .access:
            choices("Membership", identifier: AccessibilityID.Channel.access, selection: $filter.access, back: .filters)
        case .watchStatus:
            choices(
                "Watch status", identifier: AccessibilityID.Channel.watchStatus, selection: $filter.watchStatus,
                back: .filters)
        case .duration:
            choices(
                "Duration", identifier: AccessibilityID.Channel.duration, selection: $filter.duration, back: .filters)
        case .filters:
            TVPlayerOptionsPanel(
                title: "Filter videos", subtitle: "Refine the videos loaded from this channel", isRoot: true,
                identifier: AccessibilityID.Channel.filtersSheet, onBack: { self.panel = nil }
            ) {
                filterOption("Membership", value: filter.access.rawValue, panel: .access)
                filterOption("Watch status", value: filter.watchStatus.rawValue, panel: .watchStatus)
                filterOption("Duration", value: filter.duration.rawValue, panel: .duration)
                TVToolbarButton(action: {
                    filter = ChannelVideoFilter()
                    self.panel = nil
                }) {
                    Text("Reset filters").frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier(AccessibilityID.Channel.reset)
            }
        case .search:
            TVPlayerOptionsPanel(
                title: "Search channel videos", isRoot: true,
                identifier: AccessibilityID.Channel.search, onBack: { self.panel = nil }
            ) {
                TextField("Video title", text: $filter.query)
                    .font(.system(size: 26)).onSubmit { self.panel = nil }
                TVToolbarButton(action: { self.panel = nil }) {
                    Text("Show results").frame(maxWidth: .infinity, alignment: .leading)
                }
                TVToolbarButton(action: {
                    filter.query = ""
                    self.panel = nil
                }) {
                    Text("Clear search").frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func filterOption(_ title: String, value: String, panel: Panel) -> some View {
        TVToolbarButton(action: { self.panel = panel }) {
            HStack {
                Text(title)
                Spacer(minLength: 16)
                Text(value).opacity(0.6)
                Image(systemName: AppSymbol.chevronRight)
            }
        }
    }

    private func choices<Value: CaseIterable & RawRepresentable & Equatable>(
        _ title: String, identifier: String, selection: Binding<Value>, back: Panel?
    ) -> some View where Value.RawValue == String {
        TVPlayerChoicePanel(
            title: title, identifier: identifier,
            choices: Value.allCases.map {
                TVPlayerChoice(id: $0.rawValue, title: $0.rawValue, selected: selection.wrappedValue == $0)
            },
            onSelect: { id in
                guard let value = Value(rawValue: id) else { return }
                selection.wrappedValue = value
                panel = back
            }, onBack: { panel = back })
    }
}
#endif
