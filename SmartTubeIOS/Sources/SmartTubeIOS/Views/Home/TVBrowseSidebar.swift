#if os(tvOS)
import SmartTubeIOSCore
import SwiftUI

/// A stable full-height sidebar keeps the heading and shelves visible.
struct TVBrowseSidebar: View {
    let selection: String
    let onSelect: (String) -> Void
    let onExit: () -> Void
    @FocusState private var focusedDestination: String?

    private static let discover: [BrowseSection.SectionType] = [.news, .music, .gaming, .live, .sports]

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    Image(systemName: AppSymbol.play)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(TVBrowseLayout.brandGradient, in: RoundedRectangle(cornerRadius: 15))
                    Text("SmartTube").font(.system(size: 27, weight: .bold))
                }
                .frame(height: 72, alignment: .leading)
                .padding(.bottom, 12)
                item("Search", id: "search", symbol: AppSymbol.search)
                item(.home, symbol: AppSymbol.home)
                item(.subscriptions, symbol: AppSymbol.subscriptions)
                sectionLabel("DISCOVER")
                ForEach(Self.discover, id: \.self) { section in
                    item(section, symbol: symbol(section))
                }
                sectionLabel("YOUR LIBRARY")
                item("Library", id: "library", symbol: AppSymbol.library)
                item(.history, symbol: AppSymbol.clock)
                item(.watchLater, symbol: AppSymbol.watchLater)
                item("Settings", id: "settings", symbol: AppSymbol.settings)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: TVBrowseLayout.sidebarWidth)
        .background {
            LinearGradient(colors: [Color(white: 0.065), Color(white: 0.025)], startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .trailing) { Color.white.opacity(0.07).frame(width: 1) }
                .ignoresSafeArea(edges: [.top, .bottom, .leading])
        }
        .focusSection()
        .onMoveCommand { direction in
            if direction == .right { onExit() }
        }
        .defaultFocus($focusedDestination, selection)
        .accessibilityIdentifier(AccessibilityID.TVBrowse.sidebar)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .bold)).tracking(2)
            .foregroundStyle(.white.opacity(0.4))
            .frame(height: 24, alignment: .bottomLeading)
            .padding(.leading, 10)
            .padding(.bottom, 6)
    }

    private func item(_ section: BrowseSection.SectionType, symbol: String) -> some View {
        item(section.defaultTitle, id: section.rawValue, symbol: symbol)
    }

    private func item(_ title: String, id: String, symbol: String) -> some View {
        let focused = focusedDestination == id
        let selected = selection == id
        return Button {
            onSelect(id)
        } label: {
            HStack(spacing: 18) {
                Image(systemName: symbol).frame(width: 28)
                Text(title).lineLimit(1)
            }
            .font(.system(size: 22, weight: focused || selected ? .semibold : .medium))
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.horizontal, 10)
            .foregroundStyle(focused ? Color.black : .white.opacity(selected ? 1 : 0.65))
            .background(focused ? .white : .white.opacity(selected ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 13))
            .overlay(alignment: .leading) {
                if selected, !focused {
                    Capsule().fill(TVBrowseLayout.brandGradient).frame(width: 3, height: 22).offset(x: -8)
                }
            }
        }
        .buttonStyle(TVHomeNavigationButtonStyle())
        .focusEffectDisabled()
        .focused($focusedDestination, equals: id)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(AccessibilityID.TVBrowse.destination(id))
    }

    private func symbol(_ section: BrowseSection.SectionType) -> String {
        switch section {
        case .news: AppSymbol.news
        case .music: AppSymbol.music
        case .gaming: AppSymbol.gaming
        case .live: AppSymbol.live
        case .sports: AppSymbol.sports
        default: AppSymbol.tvMediabox
        }
    }
}

/// One focus treatment for all of the compact feed controls.
struct TVToolbarButton<Content: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Content
    @FocusState private var focused: Bool

    var body: some View {
        Button(action: action) {
            label()
                .font(.system(size: 22, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 20)
                .frame(height: 60)
                .foregroundStyle(focused ? Color.black : Color.white.opacity(0.9))
                .background {
                    RoundedRectangle(cornerRadius: 18)
                        .fill(focused ? Color.white : Color.white.opacity(0.07))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(focused ? 1 : 0.1))
                        }
                }
                .scaleEffect(focused ? 1.04 : 1)
        }
        .buttonStyle(TVHomeNavigationButtonStyle())
        .focusEffectDisabled()
        .focused($focused)
        .animation(.easeOut(duration: 0.15), value: focused)
    }
}
#endif
