import SwiftUI

enum SLGlassStyle {
    case home
    case homeThin
    case remote
    case clear
}

struct SLGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

private struct SLGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let shape: S
    let style: SLGlassStyle
    let interactive: Bool

    private var opaqueFill: Color {
        switch style {
        case .remote, .clear: return Color(red: 0.086, green: 0.118, blue: 0.157) // #161E28
        case .home, .homeThin:
            return scheme == .dark
                ? Color(red: 0.141, green: 0.149, blue: 0.161) // #242629
                : Color(red: 0.953, green: 0.945, blue: 0.925) // #F3F1EC
        }
    }

    private var opaqueStroke: Color {
        switch style {
        case .remote, .clear: return Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.22)
        case .home, .homeThin:
            return scheme == .dark
                ? Color.white.opacity(0.14)
                : Color(red: 0.059, green: 0.090, blue: 0.133).opacity(0.12)
        }
    }

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(opaqueFill, in: shape)
                .overlay(shape.strokeBorder(opaqueStroke, lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                switch (style, interactive) {
                case (.clear, true): content.glassEffect(.clear.interactive(), in: shape)
                case (.clear, false): content.glassEffect(.clear, in: shape)
                case (_, true): content.glassEffect(.regular.interactive(), in: shape)
                case (_, false): content.glassEffect(.regular, in: shape)
                }
            } else {
                legacyBody(content)
            }
            #else
            legacyBody(content)
            #endif
        }
    }

    @ViewBuilder
    private func legacyBody(_ content: Content) -> some View {
        let rim: LinearGradient = (style == .remote || style == .clear || scheme == .dark)
            ? LinearGradient(
                colors: [.white.opacity(0.28), .white.opacity(0.08), .clear],
                startPoint: .top, endPoint: .bottom
            )
            : LinearGradient(
                colors: [.white.opacity(0.72), .white.opacity(0.18), .clear],
                startPoint: .top, endPoint: .bottom
            )
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(rim, lineWidth: 1.0))
    }
}

extension View {
    func slGlass<S: InsettableShape>(in shape: S, style: SLGlassStyle = .home, interactive: Bool = false) -> some View {
        modifier(SLGlassModifier(shape: shape, style: style, interactive: interactive))
    }

    @ViewBuilder
    func slGlassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffectID(id, in: namespace)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
