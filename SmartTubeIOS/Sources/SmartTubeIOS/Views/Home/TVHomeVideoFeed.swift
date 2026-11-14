#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// Regular videos lead the TV feed; a labelled Shorts shelf separates its first
/// two rows from the rest. One outer scroll view keeps remote navigation vertical.
struct TVHomeVideoFeed: View {
    let videos: [Video]
    let shorts: [Video]
    let onSelect: (Video, [Video]) -> Void
    let loadMore: () -> Void

    private var firstPageCount: Int { TVBrowseLayout.columns * 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: videoGridRowSpacing) {
            if !videos.isEmpty {
                VideoGridSection(
                    videos: Array(videos.prefix(firstPageCount)),
                    onSelect: { onSelect($0, videos) },
                    loadMore: videos.count <= firstPageCount ? loadMore : nil)
            }
            if !shorts.isEmpty {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Shorts").font(.title3.bold())
                        .padding(.horizontal, TVBrowseLayout.horizontalInset)
                    ShortsRowSection(videos: shorts, onSelect: { onSelect($0, shorts) })
                }
            }
            if videos.count > firstPageCount {
                VideoGridSection(
                    videos: Array(videos.dropFirst(firstPageCount)),
                    onSelect: { onSelect($0, videos) }, loadMore: loadMore)
            }
        }
        .padding(.vertical, 20)
    }
}

struct TVHomeTools: View {
    let topics: RecommendationTopicsViewModel
    @Binding var filter: HomeVideoFilter
    @State private var showsTopics = false
    @State private var showsFilters = false

    var body: some View {
        HStack(spacing: 16) {
            TVToolbarButton(action: { showsTopics = true }) {
                Label(topics.selectedTopic?.title ?? "Topics", systemImage: AppSymbol.chevronDown)
                    .frame(maxWidth: 240)
            }
            .accessibilityIdentifier(AccessibilityID.Home.topicBar)
            .sheet(isPresented: $showsTopics) { RecommendationTopicPicker(model: topics) }
            TVToolbarButton(action: { showsFilters = true }) {
                Label(filter.isActive ? "Filters (\(filter.activeCount))" : "Filters", systemImage: AppSymbol.filters)
            }
            .accessibilityIdentifier(AccessibilityID.Home.filtersButton)
            .sheet(isPresented: $showsFilters) { HomeFiltersSheet(filter: $filter) }
        }
        .fixedSize(horizontal: true, vertical: false)
        .focusSection()
    }

}

/// The labels already draw selection/focus. Avoid a second system pill around
/// them, which makes the navigation row jump in size when focus moves.
struct TVHomeNavigationButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}
#endif
