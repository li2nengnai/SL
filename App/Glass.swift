import SwiftUI

enum SLGlassStyle {
    case home
    case homeThin
    case sheetCard
    case remote
    case clear

    static var usesNativeLiquidGlass: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            return true
        }
        #endif
        return false
    }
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

    private var isReducedDemo: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] == "reduced"
        #else
        false
        #endif
    }

    private var legacyWhiteOpacity: Double {
        switch style {
        case .homeThin, .clear:
            return 0.06
        case .home, .sheetCard:
            return scheme == .dark ? 0.08 : 0.09
        case .remote:
            return 0.08
        }
    }

    private var legacyStrokeWidth: CGFloat {
        switch style {
        case .homeThin, .clear: return 0.5
        case .home, .sheetCard, .remote: return 0.75
        }
    }

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if isReducedDemo {
                content.background(opaqueFill, in: shape)
            } else {
                switch (style, interactive) {
                case (.clear, true):
                    content.glassEffect(.clear.interactive(), in: shape)
                case (.clear, false):
                    content.glassEffect(.clear, in: shape)
                case (_, true):
                    content.glassEffect(.regular.interactive(), in: shape)
                case (_, false):
                    content.glassEffect(.regular, in: shape)
                }
            }
        } else {
            legacyBody(content)
        }
        #else
        legacyBody(content)
        #endif
    }

    @ViewBuilder
    private func legacyBody(_ content: Content) -> some View {
        if reduceTransparency || isReducedDemo {
            content.background(opaqueFill, in: shape)
        } else {
            content
                .background {
                    ZStack {
                        shape.fill(.ultraThinMaterial).opacity(0.28)
                        shape.fill(Color.white.opacity(legacyWhiteOpacity))
                        LinearGradient(
                            colors: [
                                .white.opacity(scheme == .dark ? 0.16 : 0.34),
                                .white.opacity(scheme == .dark ? 0.03 : 0.06),
                                .clear
                            ],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.42)
                        )
                        .clipShape(shape)
                    }
                }
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(scheme == .dark ? 0.34 : 0.68), location: 0.0),
                                .init(color: .white.opacity(scheme == .dark ? 0.05 : 0.10), location: 0.48),
                                .init(color: .white.opacity(scheme == .dark ? 0.18 : 0.34), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: legacyStrokeWidth
                    )
                }
                .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.08), radius: 16, x: 0, y: 6)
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
