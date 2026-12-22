import SwiftUI

enum SLGlassStyle {
    case home
    case homeThin
    case remote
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
        case .remote: return Color(red: 0.086, green: 0.118, blue: 0.157) // #161E28
        case .home, .homeThin:
            return scheme == .dark
                ? Color(red: 0.141, green: 0.149, blue: 0.161) // #242629
                : Color(red: 0.953, green: 0.945, blue: 0.925) // #F3F1EC
        }
    }

    private var opaqueStroke: Color {
        switch style {
        case .remote: return Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.18)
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
                let slateTint = Color(red: 0.078, green: 0.114, blue: 0.157).opacity(0.26)
                let homeTint = scheme == .dark ? Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.14) : Color(red: 0.220, green: 0.282, blue: 0.361).opacity(0.11)
                switch (style, interactive) {
                case (.remote, true): content.glassEffect(.regular.tint(slateTint).interactive(), in: shape)
                case (.remote, false): content.glassEffect(.regular.tint(slateTint), in: shape)
                case (_, true): content.glassEffect(.regular.tint(homeTint).interactive(), in: shape)
                case (_, false): content.glassEffect(.regular.tint(homeTint), in: shape)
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
        let rim: LinearGradient = (style == .remote || scheme == .dark)
            ? LinearGradient(
                colors: [Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.36), Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.14), Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.06)],
                startPoint: .top, endPoint: .bottom
            )
            : LinearGradient(
                colors: [.white.opacity(0.78), .white.opacity(0.24), .black.opacity(0.10)],
                startPoint: .top, endPoint: .bottom
            )
        content
            .background(.ultraThinMaterial, in: shape)
            .background(
                style == .remote
                    ? AnyShapeStyle(Color(red: 0.078, green: 0.114, blue: 0.157).opacity(0.28))
                    : AnyShapeStyle(
                        scheme == .dark
                            ? Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.08)
                            : Color(red: 0.220, green: 0.282, blue: 0.361).opacity(0.08)
                    ),
                in: shape
            )
            .overlay(shape.strokeBorder(rim, lineWidth: 1.0))
    }
}

extension View {
    func slGlass<S: InsettableShape>(in shape: S, style: SLGlassStyle = .home, interactive: Bool = false) -> some View {
        modifier(SLGlassModifier(shape: shape, style: style, interactive: interactive))
    }
}
