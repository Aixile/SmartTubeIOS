#if os(tvOS)
import SwiftUI

private enum TVPlayerPanelLayout {
    static let width: CGFloat = 680
    static let margin: CGFloat = 48
    static let inset: CGFloat = 28
}

/// TV panels stay inside the player so opening a setting never interrupts playback.
struct TVPlayerOptionsPanel<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var isRoot = false
    var backTitle: String? = nil
    var prefersBackFocus = false
    var backFocusRequest = 0
    var onDownFromBack: (() -> Void)? = nil
    let identifier: String
    let onBack: () -> Void
    @ViewBuilder let content: () -> Content
    @FocusState private var backFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .trailing) {
                LinearGradient(
                    colors: [.black.opacity(0.12), .black.opacity(0.6)],
                    startPoint: .leading, endPoint: .trailing
                )
                .allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(alignment: .center, spacing: 16) {
                            Text(title).font(.system(size: 34, weight: .bold))
                            Spacer(minLength: 8)
                            Button(action: onBack) {
                                Label(
                                    backTitle ?? (isRoot ? "Done" : "Options"),
                                    systemImage: isRoot ? AppSymbol.xmark : AppSymbol.chevronLeft
                                )
                                .font(.system(size: 20, weight: .semibold))
                                .padding(.horizontal, 16).padding(.vertical, 12)
                                .foregroundStyle(backFocused ? Color.black : .white)
                                .background(
                                    backFocused ? Color.white : .white.opacity(0.08),
                                    in: RoundedRectangle(cornerRadius: 14))
                            }
                            .buttonStyle(TVPlayerOptionButtonStyle())
                            .focusEffectDisabled()
                            .focused($backFocused)
                            .modifier(
                                ConditionalMoveCommand(enabled: onDownFromBack != nil) { direction in
                                    if direction == .down { onDownFromBack?() }
                                }
                            )
                            .accessibilityIdentifier(AccessibilityID.TVPlayerOptions.back(identifier, root: isRoot))
                        }
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(.system(size: 22)).foregroundStyle(.white.opacity(0.6))
                                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(TVPlayerPanelLayout.inset)
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) { content() }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(TVPlayerPanelLayout.inset)
                    }
                    .accessibilityIdentifier(AccessibilityID.TVPlayerOptions.scroll(identifier))
                    Text(
                        backTitle.map { "Press Back to return to \($0)" }
                            ?? (isRoot ? "Press Back to continue watching" : "Press Back to return to options")
                    )
                    .font(.system(size: 18)).foregroundStyle(.white.opacity(0.45))
                    .padding(.horizontal, TVPlayerPanelLayout.inset).padding(.vertical, 20)
                }
                .frame(
                    width: min(TVPlayerPanelLayout.width, max(0, geometry.size.width - TVPlayerPanelLayout.margin * 2)),
                    height: max(0, geometry.size.height - TVPlayerPanelLayout.margin * 2)
                )
                .appGlassSurface(cornerRadius: 32)
                .clipShape(RoundedRectangle(cornerRadius: 32))
                .shadow(color: .black.opacity(0.5), radius: 28)
                .padding(TVPlayerPanelLayout.margin)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .accessibilityIdentifier(identifier)
        .defaultFocus($backFocused, prefersBackFocus)
        .onChange(of: backFocusRequest) { _, _ in backFocused = true }
        .task {
            guard prefersBackFocus else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            backFocused = true
        }
        .onExitCommand(perform: onBack)
    }
}

struct TVPlayerOptionLabel: View {
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil
    var value: String? = nil
    var selected = false
    var showsChevron = false
    let focused: Bool

    var body: some View {
        HStack(spacing: 18) {
            if let symbol { Image(systemName: symbol).font(.system(size: 26)).frame(width: 30) }
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 26, weight: .semibold)).lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 20)).lineLimit(2).opacity(0.6)
                }
            }
            Spacer(minLength: 12)
            if let value {
                Text(value).font(.system(size: 22, weight: .medium))
                    .lineLimit(1).truncationMode(.middle).opacity(0.65)
                    .frame(maxWidth: 180, alignment: .trailing)
            }
            if selected {
                Image(systemName: AppSymbol.checkmark).font(.system(size: 22, weight: .bold))
            } else if showsChevron {
                Image(systemName: AppSymbol.chevronRight).font(.system(size: 18, weight: .semibold)).opacity(0.45)
            }
        }
        .foregroundStyle(focused ? Color.black : .white)
        .padding(.horizontal, 22).padding(.vertical, 20)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
        .background(
            focused ? Color.white : .white.opacity(selected ? 0.12 : 0.045),
            in: RoundedRectangle(cornerRadius: 18)
        )
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(focused ? 1 : 0.05)) }
        .animation(.easeOut(duration: 0.12), value: focused)
    }
}

struct TVPlayerOptionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct TVPlayerChoice: Identifiable {
    let id: String
    let title: String
    var subtitle: String? = nil
    var selected = false
}

struct TVPlayerChoicePanel: View {
    let title: String
    let identifier: String
    let choices: [TVPlayerChoice]
    var backTitle = "Options"
    let onSelect: (String) -> Void
    let onBack: () -> Void
    @FocusState private var focusedChoice: String?
    @Namespace private var focusScope

    private var initialChoice: String? { choices.first(where: \.selected)?.id ?? choices.first?.id }

    var body: some View {
        ScrollViewReader { proxy in
            TVPlayerOptionsPanel(title: title, backTitle: backTitle, identifier: identifier, onBack: onBack) {
                ForEach(choices) { choice in
                    Button {
                        onSelect(choice.id)
                    } label: {
                        TVPlayerOptionLabel(
                            title: choice.title, subtitle: choice.subtitle,
                            selected: choice.selected, focused: focusedChoice == choice.id)
                    }
                    .buttonStyle(TVPlayerOptionButtonStyle())
                    .focusEffectDisabled()
                    .focused($focusedChoice, equals: choice.id)
                    .prefersDefaultFocus(choice.id == initialChoice, in: focusScope)
                    .accessibilityAddTraits(choice.selected ? [.isSelected] : [])
                    .accessibilityIdentifier(AccessibilityID.TVPlayerOptions.choice(identifier, choice.id))
                    .id(choice.id)
                }
            }
            .focusScope(focusScope)
            .defaultFocus($focusedChoice, initialChoice)
            .task {
                guard let initialChoice else { return }
                proxy.scrollTo(initialChoice, anchor: .center)
                await Task.yield()
                guard !Task.isCancelled else { return }
                focusedChoice = initialChoice
            }
        }
    }
}
#endif
