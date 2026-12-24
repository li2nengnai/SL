// Native iOS 26 Liquid Glass wrappers backed by Apple's official SwiftUI APIs:
// - View.glassEffect(_:in:) (iOS 26.0+, developer.apple.com/documentation/swiftui/view/glasseffect(_:in:))
// - GlassEffectContainer (iOS 26.0+, developer.apple.com/documentation/swiftui/glasseffectcontainer)
// - Glass (.regular / .clear / .tint(_:) / .interactive(_:), iOS 26.0+, developer.apple.com/documentation/swiftui/glass)
// - View.glassEffectID(_:in:) & View.scrollEdgeEffectStyle(_:for:) (iOS 26.0+, WWDC25 Adopting Liquid Glass)
// Zero .regularMaterial impersonation anywhere; iOS 17-25 legacy fallback uses .ultraThinMaterial + specular rim.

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

    private var opaqueStroke: Color {
        switch style {
        case .remote, .clear: return Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.22)
        case .home, .homeThin, .sheetCard:
            return scheme == .dark
                ? Color.white.opacity(0.14)
                : Color(red: 0.059, green: 0.090, blue: 0.133).opacity(0.12)
        }
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var resolvedGlass: Glass {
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

    private var sheetRim: LinearGradient {
        if scheme == .dark {
            return LinearGradient(
                colors: [.white.opacity(0.26), .white.opacity(0.08), .white.opacity(0.04)],
                startPoint: .top, endPoint: .bottom
            )
        } else {
            return LinearGradient(
                colors: [.white.opacity(0.82), .white.opacity(0.28), .black.opacity(0.08)],
                startPoint: .top, endPoint: .bottom
            )
        }
    }

    func body(content: Content) -> some View {
        #if DEBUG && targetEnvironment(simulator)
        let opaque = reduceTransparency || ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] == "reduced"
        #else
        let opaque = reduceTransparency
        #endif
        if opaque {
            content
                .background(opaqueFill, in: shape)
                .overlay(shape.strokeBorder(opaqueStroke, lineWidth: 1))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if style == .sheetCard {
                    content
                        .glassEffect(resolvedGlass, in: shape)
                        .overlay(shape.strokeBorder(sheetRim, lineWidth: 0.75))
                        .shadow(color: .black.opacity(scheme == .dark ? 0.28 : 0.10), radius: 14, y: 6)
                } else {
                    content.glassEffect(resolvedGlass, in: shape)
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
            .background {
                if let tint {
                    shape.fill(tint)
                }
            }
            .background(.ultraThinMaterial, in: shape)
            .overlay(shape.strokeBorder(rim, lineWidth: 1.0))
    }
}

extension View {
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
