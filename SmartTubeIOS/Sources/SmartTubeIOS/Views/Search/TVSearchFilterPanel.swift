#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// Remote-friendly categories and choices keep the complete filter panel on screen.
struct TVSearchFilterPanel: View {
    let onDismiss: () -> Void
    let onApply: (SearchFilter) -> Void
    @State private var draft: SearchFilter
    @State private var category: Category = .sort
    @Namespace private var focusScope
    @Environment(\.resetFocus) private var resetFocus

    private enum Category: String, CaseIterable {
        case sort = "Sort by", date = "Upload date", type = "Result type", duration = "Duration"
    }

    init(current: SearchFilter, onDismiss: @escaping () -> Void, onApply: @escaping (SearchFilter) -> Void) {
        self.onDismiss = onDismiss
        self.onApply = onApply
        _draft = State(initialValue: current)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 28) {
                Text("Search filters").font(.system(size: 34, weight: .bold))
                HStack(alignment: .top, spacing: 28) {
                    VStack(spacing: 12) {
                        ForEach(Category.allCases, id: \.self) { item in
                            TVSearchChoice(title: item.rawValue, selected: category == item) { category = item }
                                .prefersDefaultFocus(item == .sort, in: focusScope)
                        }
                    }
                    .frame(width: 300).focusSection()
                    VStack(spacing: 12) { choices }
                        .frame(maxWidth: .infinity, alignment: .topLeading).focusSection()
                }
                .frame(height: 492, alignment: .top)
                Divider().overlay(.white.opacity(0.1))
                HStack(spacing: 18) {
                    TVToolbarButton(action: { draft = .default }, label: { Text("Reset") })
                    Spacer()
                    TVToolbarButton(action: onDismiss) { Text("Cancel") }
                    TVToolbarButton(action: { onApply(draft) }, label: { Text("Apply filters") })
                        .accessibilityIdentifier(AccessibilityID.Search.applyFilters)
                }
                .focusSection()
            }
            .padding(36).frame(width: 980)
            .appGlassSurface(cornerRadius: 30, tint: .black.opacity(0.35))
            .appGlassGrouping(spacing: 16)
            .focusScope(focusScope)
            .task { resetFocus(in: focusScope) }
            .onExitCommand(perform: onDismiss)
        }
        .accessibilityIdentifier(AccessibilityID.Search.filterPanel)
    }

    @ViewBuilder private var choices: some View {
        switch category {
        case .sort:
            ForEach(SearchFilter.SortOrder.allCases, id: \.self) { value in
                TVSearchChoice(title: value.label, selected: draft.sortOrder == value) { draft.sortOrder = value }
            }
        case .date:
            ForEach(SearchFilter.UploadDate.allCases, id: \.self) { value in
                TVSearchChoice(title: value.label, selected: draft.uploadDate == value) { draft.uploadDate = value }
            }
        case .type:
            ForEach(SearchFilter.VideoType.allCases, id: \.self) { value in
                TVSearchChoice(title: value.label, selected: draft.type == value) { draft.type = value }
            }
        case .duration:
            ForEach(SearchFilter.Duration.allCases, id: \.self) { value in
                TVSearchChoice(title: value.label, selected: draft.duration == value) { draft.duration = value }
            }
        }
    }
}
#endif
