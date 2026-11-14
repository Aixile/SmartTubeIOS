#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// Search uses the same scale and glass controls as the TV browsing screens.
struct TVSearchView: View {
    let onSelect: (Video) -> Void
    @Environment(SearchViewModel.self) private var model
    @Environment(SettingsStore.self) private var store
    @FocusState private var searchFocused: Bool
    @State private var showsFilters = false
    @State private var submittedQuery: String?

    private var videos: [Video] {
        model.results.filter {
            (!store.settings.hideShorts || !$0.isShort)
                && (!store.settings.hideLiveShorts || !($0.isLive && $0.isShort))
                && (!store.settings.hideVideoPremieres || !$0.isUpcoming)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Search").font(.system(size: 42, weight: .bold))
                    Text("Find videos, channels and playlists")
                        .font(.system(size: 22)).foregroundStyle(.secondary)
                }
                searchBar
                if !model.filter.isDefault {
                    Text(filterSummary).font(.system(size: 20)).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.leading, 24).padding(.trailing, TVBrowseLayout.horizontalInset)

            if !model.query.isEmpty, model.isLoading || !model.results.isEmpty {
                results
            } else if !model.query.isEmpty, submittedQuery == model.query {
                if model.error != nil {
                    emptyState("Couldn’t load results", detail: "Check your connection and try searching again.")
                } else {
                    emptyState("No matching videos", detail: "Try another search or change your filters.")
                }
            } else {
                suggestions
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .toolbar(.hidden, for: .navigationBar)
        .task(id: model.query) { await model.updateSuggestions(for: model.query) }
        .sheet(isPresented: $showsFilters) {
            TVSearchFilterPanel(
                current: model.filter, onDismiss: { showsFilters = false },
                onApply: {
                    submittedQuery = model.query
                    model.applyFilter($0)
                    showsFilters = false
                })
        }
    }

    private var searchBar: some View {
        @Bindable var model = model
        return HStack(spacing: 20) {
            HStack(spacing: 16) {
                Image(systemName: AppSymbol.search).font(.system(size: 25, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField("Search YouTube", text: $model.query)
                    .font(.system(size: 26, weight: .medium))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .onSubmit { submit(model.query) }
                    .accessibilityIdentifier(AccessibilityID.Search.bar)
            }
            .padding(.horizontal, 24).frame(height: 76)
            .appGlassSurface(cornerRadius: 22)
            .overlay {
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(.white.opacity(searchFocused ? 0.8 : 0.08), lineWidth: 2)
            }
            TVToolbarButton(
                action: { showsFilters = true },
                label: {
                    Label("Filters", systemImage: AppSymbol.filters)
                }
            )
            .accessibilityIdentifier(AccessibilityID.Search.filters)
            if !model.query.isEmpty {
                TVToolbarButton(
                    action: { model.query = "" },
                    label: {
                        Image(systemName: AppSymbol.xmark)
                    }
                )
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier(AccessibilityID.Search.clear)
            }
        }
        .appGlassGrouping(spacing: 20)
        .focusSection()
    }

    private var filterSummary: String {
        [
            model.filter.sortOrder.label, model.filter.uploadDate.label, model.filter.type.label,
            model.filter.duration.label,
        ]
        .joined(separator: " · ")
    }

    private var suggestions: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if !model.filteredHistory.isEmpty {
                    suggestionSection(
                        "Recent searches", terms: model.filteredHistory.prefix(6).map(\.query), recent: true)
                }
                suggestionSection(
                    model.query.isEmpty ? "Explore" : "Suggestions", terms: model.suggestions, recent: false)
            }
            .padding(.leading, 24).padding(.trailing, TVBrowseLayout.horizontalInset)
            .padding(.top, 8).padding(.bottom, 40)
        }
        .accessibilityIdentifier(AccessibilityID.Search.suggestions)
    }

    private func suggestionSection(_ title: String, terms: [String], recent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title).font(.system(size: 24, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if recent {
                    TVToolbarButton(action: model.clearHistory) { Text("Clear history") }
                }
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                ForEach(terms, id: \.self) { term in
                    TVSearchChoice(title: term, symbol: recent ? AppSymbol.clock : AppSymbol.search) { submit(term) }
                        .accessibilityIdentifier(
                            recent ? AccessibilityID.Search.history(term) : AccessibilityID.Search.suggestion(term))
                }
            }
            .appGlassGrouping(spacing: 14)
            .focusSection()
        }
    }

    private var results: some View {
        let visible = videos
        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    Text("Results for “\(model.query)”").font(.system(size: 26, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text("\(visible.count) videos").font(.system(size: 20)).foregroundStyle(.secondary)
                }
                .padding(.leading, 24).padding(.trailing, TVBrowseLayout.horizontalInset)
                VideoGridSection(
                    videos: visible,
                    onSelect: { video in
                        Task {
                            await CurrentQueueStore.shared.replaceAll(with: visible)
                            onSelect(video)
                        }
                    }, loadMore: model.loadMore)
                if model.isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding(32)
                } else if visible.isEmpty {
                    emptyState("No matching videos", detail: "Try another search or change your filters.")
                }
            }
            .padding(.top, 8).padding(.bottom, 32)
        }
        .accessibilityIdentifier(AccessibilityID.Search.results)
    }

    private func emptyState(_ title: String, detail: String) -> some View {
        VStack(spacing: 16) {
            Text(title).font(.system(size: 28, weight: .semibold))
            Text(detail).font(.system(size: 22)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func submit(_ term: String) {
        model.query = term
        submittedQuery = term
        model.search()
        searchFocused = false
    }
}

struct TVSearchChoice: View {
    let title: String
    var symbol: String?
    var selected = false
    let action: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                if let symbol { Image(systemName: symbol).font(.system(size: 22)).frame(width: 28) }
                Text(title).font(.system(size: 24, weight: .medium)).lineLimit(1)
                Spacer(minLength: 12)
                if selected { Image(systemName: AppSymbol.checkmark).font(.system(size: 20, weight: .semibold)) }
            }
            .foregroundStyle(focused ? Color.black : .white.opacity(0.9))
            .padding(.horizontal, 24).frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
            .appGlassSurface(cornerRadius: 18, tint: selected ? .indigo.opacity(0.25) : nil, prominent: focused)
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(focused ? 1 : 0.06)) }
        }
        .buttonStyle(TVHomeNavigationButtonStyle()).focusEffectDisabled().focused($focused)
    }
}
#endif
