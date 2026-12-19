import SwiftUI

enum SLMotion {
    static func settle(reduced: Bool) -> Animation? { reduced ? nil : .spring(duration: 0.38, bounce: 0.08) }
    static func press(reduced: Bool) -> Animation? { reduced ? nil : .snappy(duration: 0.18, extraBounce: 0) }
    static func selection(reduced: Bool) -> Animation? { reduced ? nil : .spring(duration: 0.32, bounce: 0.04) }
}

// Only navigation, buttons and a few Home tiles use glass. Reading surfaces stay opaque.
private struct SLGlassSurface<S: InsettableShape>: ViewModifier {
    var shape: S
    var interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    @ViewBuilder func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.22 : 0.12), lineWidth: 0.8))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), !reduced {
                content.glassEffect(.regular.interactive(interactive), in: shape)
            } else {
                legacy(content)
            }
            #else
            legacy(content)
            #endif
        }
    }

    private func legacy(_ content: Content) -> some View {
        let rim = LinearGradient(
            colors: scheme == .dark
                ? [Color.white.opacity(0.28), Color.white.opacity(0.08)]
                : [Color.white.opacity(0.88), Color.black.opacity(0.06)],
            startPoint: .top, endPoint: .bottom
        )
        return content
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(rim, lineWidth: 0.8).allowsHitTesting(false))
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.28 : 0.08), radius: 10, x: 0, y: 4)
    }
}

extension View {
    func slGlass<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(SLGlassSurface(shape: shape, interactive: interactive))
    }

    func slSmoothPill(prominent: Bool = false, scheme: ColorScheme) -> some View {
        let rim = LinearGradient(
            colors: prominent
                ? [Color.white.opacity(scheme == .dark ? 0.45 : 0.22), Color.clear]
                : (scheme == .dark
                    ? [Color.white.opacity(0.24), Color.white.opacity(0.06)]
                    : [Color.white.opacity(0.9), Color.black.opacity(0.07)]),
            startPoint: .top, endPoint: .bottom
        )
        return self
            .overlay(Capsule().strokeBorder(rim, lineWidth: 0.8).allowsHitTesting(false))
            .shadow(color: Color.black.opacity(prominent ? (scheme == .dark ? 0.24 : 0.16) : (scheme == .dark ? 0.22 : 0.07)),
                    radius: prominent ? 12 : 8, x: 0, y: prominent ? 5 : 3)
    }
}
