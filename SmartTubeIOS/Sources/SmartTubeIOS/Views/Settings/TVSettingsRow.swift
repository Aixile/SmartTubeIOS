#if os(tvOS)
import SwiftUI

struct TVSettingsRow: View {
    let title: String
    var value: String? = nil
    var subtitle: String? = nil
    var symbol: String? = nil
    var selected = false
    var opensPicker = false
    let focusID: String
    var focus: FocusState<String?>.Binding
    let action: () -> Void
    private var focused: Bool { focus.wrappedValue == focusID }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 20) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 24)).frame(width: 32)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(.system(size: 24, weight: .semibold)).lineLimit(2)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 18)).opacity(0.6).lineLimit(2)
                    }
                }
                Spacer(minLength: 20)
                if let value {
                    Text(value).font(.system(size: 22, weight: .medium)).opacity(0.65)
                        .lineLimit(1).frame(maxWidth: 270, alignment: .trailing)
                }
                if selected {
                    Image(systemName: AppSymbol.checkmark).font(.system(size: 20, weight: .bold))
                } else if opensPicker {
                    Image(systemName: AppSymbol.chevronRight).font(.system(size: 18, weight: .semibold)).opacity(0.5)
                }
            }
            .foregroundStyle(focused ? Color.black : Color.white)
            .padding(.horizontal, 24).padding(.vertical, 20)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(
                focused ? Color.white : Color.white.opacity(selected ? 0.1 : 0.045),
                in: RoundedRectangle(cornerRadius: 16)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16).strokeBorder(.white.opacity(focused ? 1 : 0.06))
            }
        }
        .buttonStyle(TVHomeNavigationButtonStyle())
        .focusEffectDisabled()
        .focused(focus, equals: focusID)
        .animation(.easeOut(duration: 0.12), value: focused)
    }
}
#endif

#if os(tvOS)
struct TVSettingsCategoryButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    let focusID: String
    var focus: FocusState<String?>.Binding
    let action: () -> Void
    private var focused: Bool { focus.wrappedValue == focusID }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol).frame(width: 26)
                Text(title).lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength: 0)
            }
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(focused ? Color.black : Color.white.opacity(selected ? 1 : 0.7))
            .padding(.horizontal, 18)
            .frame(height: 68)
            .appGlassSurface(
                cornerRadius: 18, tint: selected ? Color.indigo.opacity(0.25) : nil,
                prominent: focused, interactive: true
            )
            .overlay(alignment: .leading) {
                if selected && !focused {
                    Capsule().fill(TVBrowseLayout.brandGradient).frame(width: 3, height: 24).offset(x: -8)
                }
            }
        }
        .buttonStyle(TVHomeNavigationButtonStyle())
        .focusEffectDisabled()
        .focused(focus, equals: focusID)
    }
}
#endif
