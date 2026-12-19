import SwiftUI

enum SLMotion {
    static func settle(reduced: Bool) -> Animation? { reduced ? nil : .spring(duration: 0.36, bounce: 0.14) }
    static func press(reduced: Bool) -> Animation? { reduced ? nil : .snappy(duration: 0.19, extraBounce: 0) }
    static func selection(reduced: Bool) -> Animation? { reduced ? nil : .easeOut(duration: 0.21) }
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
                .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.2 : 0.1)))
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
        content.background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(scheme == .dark ? .white.opacity(0.18) : .white.opacity(0.70)))
    }
}

extension View {
    func slGlass<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(SLGlassSurface(shape: shape, interactive: interactive))
    }
}
