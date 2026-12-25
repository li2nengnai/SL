import SwiftUI

enum SLGlassStyle {
    case home
    case homeThin
    case sheetCard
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
    let tint: Color?
    let interactive: Bool

    private var opaqueFill: Color {
        switch style {
        case .remote, .clear: return Color(red: 0.086, green: 0.118, blue: 0.157) // #161E28
        case .home, .homeThin, .sheetCard:
            return scheme == .dark
                ? Color(red: 0.141, green: 0.149, blue: 0.161) // #242629
                : Color(red: 0.953, green: 0.945, blue: 0.925) // #F3F1EC
        }
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var resolvedGlass: Glass {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] == "reduced" {
            return .regular.tint(opaqueFill)
        }
        #endif
        var base: Glass
        switch style {
        case .clear:
            base = .clear
        case .sheetCard, .home, .homeThin, .remote:
            base = .regular
        }
        if let tint {
            base = base.tint(tint)
        }
        return interactive ? base.interactive() : base
    }
    #endif

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(resolvedGlass, in: shape)
        } else {
            legacyBody(content)
        }
        #else
        legacyBody(content)
        #endif
    }

    @ViewBuilder
    private func legacyBody(_ content: Content) -> some View {
        if reduceTransparency {
            content.background(opaqueFill, in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

extension View {
    @ViewBuilder
    func slGlassButton(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            buttonStyle(.bordered)
        }
        #else
        buttonStyle(.bordered)
        #endif
    }

    func slGlass<S: InsettableShape>(
        in shape: S,
        style: SLGlassStyle = .home,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        modifier(SLGlassModifier(shape: shape, style: style, tint: tint, interactive: interactive))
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

    @ViewBuilder
    func slSoftScrollEdgeEffect() -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
