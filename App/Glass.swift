import SwiftUI

enum SLGlassStyle {
    case home
    case homeThin
    case sheetCard
    case remote
    case clear
    case clearRimless

    static var usesNativeLiquidGlass: Bool {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { return true }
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
    let interactive: Bool

    private var opaqueFill: Color {
        switch style {
        case .remote, .clear, .clearRimless: return Color(red: 0.086, green: 0.118, blue: 0.157) // #161E28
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

    func body(content: Content) -> some View {
        if reduceTransparency || isReducedDemo {
            content.background(opaqueFill, in: shape)
        } else {
            glass(content)
        }
    }

    @ViewBuilder
    private func glass(_ content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(.clear.interactive(), in: shape)
            } else {
                content.glassEffect(.clear, in: shape)
            }
        } else {
            fallbackGlass(content)
        }
        #else
        fallbackGlass(content)
        #endif
    }

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        if style == .clearRimless {
            content.background(film, in: shape)
        } else {
            borderedFallback(content)
        }
    }

    private func borderedFallback(_ content: Content) -> some View {
        content
            .background(film, in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.65), location: 0),
                            .init(color: .white.opacity(0.06), location: 0.48),
                            .init(color: .white.opacity(0.30), location: 1)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
    }

    private var film: Color {
        scheme == .dark ? Color.black.opacity(0.14) : Color.white.opacity(0.08)
    }
}

private struct SLGlassButtonStyle: ButtonStyle {
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(prominent ? Color.accentColor : Color.primary)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Capsule())
            .slGlass(in: Capsule(), style: .home)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    func slGlassButton(prominent: Bool = false) -> some View {
        buttonStyle(SLGlassButtonStyle(prominent: prominent))
    }

    func slGlass<S: InsettableShape>(
        in shape: S,
        style: SLGlassStyle = .home,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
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
