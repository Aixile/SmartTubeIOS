import SwiftUI

/// Shared chrome for navigation and floating controls. Content stays on plain surfaces.
extension View {
    func appGlassGrouping(spacing: CGFloat = 12) -> some View {
        AppGlassGroup(spacing: spacing) { self }
    }

    func appGlassSurface(
        cornerRadius: CGFloat = 20, tint: Color? = nil,
        prominent: Bool = false, interactive: Bool = false
    ) -> some View {
        modifier(
            AppGlassSurface(cornerRadius: cornerRadius, tint: tint, prominent: prominent, interactive: interactive))
    }
}

private struct AppGlassSurface: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    let prominent: Bool
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    @ViewBuilder func body(content: Content) -> some View {
        if reduceTransparency || contrast == .increased {
            content.background(prominent ? Color.white : opaqueColor, in: shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.3)) }
        } else if #available(iOS 26, macOS 26, tvOS 26, *) {
            content
                .background(prominent ? Color.white.opacity(0.85) : .clear, in: shape)
                .glassEffect(.regular.tint(prominent ? .white : tint).interactive(interactive), in: shape)
        } else {
            content.background {
                shape.fill(.ultraThinMaterial)
                    .overlay { shape.fill(prominent ? Color.white : tint ?? .clear) }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.4), .white.opacity(0.08)],
                                startPoint: .topLeading, endPoint: .bottomTrailing))
                    }
            }
        }
    }

    private var opaqueColor: Color { colorScheme == .dark ? Color(white: 0.12) : Color(white: 0.94) }
}

/// Nearby controls share a glass rendering container rather than stacking materials.
struct AppGlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 26, macOS 26, tvOS 26, *) {
            GlassEffectContainer(spacing: spacing, content: content)
        } else {
            content()
        }
    }
}

#if os(tvOS)
/// Stationary color gives the glass depth without animating behind the video feed.
struct TVGlassBackdrop: View {
    var body: some View {
        Color(white: 0.025)
            .overlay {
                RadialGradient(
                    colors: [Color.indigo.opacity(0.25), .clear], center: .topLeading,
                    startRadius: 0, endRadius: 1100)
            }
            .overlay {
                RadialGradient(
                    colors: [Color.teal.opacity(0.1), .clear], center: .bottomTrailing,
                    startRadius: 0, endRadius: 900)
            }
            .ignoresSafeArea()
    }
}
#endif
