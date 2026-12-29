import SwiftUI

// MARK: - 1. Alabaster & Frosted Ceramic Material Tokens

/// Unified "Alabaster & Frosted Ceramic" palette for SkyLine's 5 subpages.
/// Warm porcelain paper `#F7F6F2`, two-tier frosted ceramic surfaces, obsidian ink `#181817`, and liquid mercury accents.
enum SLMistPalette {
    // Canvas & 12pt micro-grid
    static let canvas = Color(red: 247.0 / 255.0, green: 246.0 / 255.0, blue: 242.0 / 255.0)       // #F7F6F2
    static let gridLine = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.035)
    static let darkCanvas = Color(red: 17.0 / 255.0, green: 17.0 / 255.0, blue: 16.0 / 255.0)      // #111110
    static let darkGridLine = Color.white.opacity(0.04)

    // Two-tier frosted ceramic layers
    static let panelFill = Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 239.0 / 255.0).opacity(0.80)
    static let panelSolid = Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 239.0 / 255.0)
    static let panelOuterStroke = Color.white.opacity(0.88)
    static let panelAmbientShadow = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.12)

    static let insetFill = Color(red: 224.0 / 255.0, green: 224.0 / 255.0, blue: 222.0 / 255.0).opacity(0.62)
    static let insetDivider = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.085)
    static let trackpadFill = Color(red: 224.0 / 255.0, green: 224.0 / 255.0, blue: 222.0 / 255.0).opacity(0.52)

    // Controls & capsules
    static let obsidian = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0)        // #181817
    static let obsidianText = Color(red: 247.0 / 255.0, green: 246.0 / 255.0, blue: 242.0 / 255.0) // #F7F6F2
    static let hairlineCapsuleFill = Color(red: 247.0 / 255.0, green: 246.0 / 255.0, blue: 242.0 / 255.0).opacity(0.72)
    static let hairlineCapsuleStroke = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.20)
    static let ceramicGrey = Color(red: 234.0 / 255.0, green: 234.0 / 255.0, blue: 229.0 / 255.0)  // #EAEAE5
    static let iconRingStroke = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.42)

    // Typography inks
    static let ink = Color(red: 26.0 / 255.0, green: 26.0 / 255.0, blue: 25.0 / 255.0)             // #1A1A19
    static let secondaryInk = Color(red: 104.0 / 255.0, green: 104.0 / 255.0, blue: 102.0 / 255.0) // #686866
    static let tertiaryInk = Color(red: 147.0 / 255.0, green: 147.0 / 255.0, blue: 145.0 / 255.0)  // #939391

    // Liquid black-silver focal card
    static let mercuryBase = Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 16.0 / 255.0)     // #0F0F10
    static let mercuryTopRim = Color.white.opacity(0.24)

    // Calm semantic status dots (zero glaring cobalt-blue)
    static let online = Color(red: 0.133, green: 0.624, blue: 0.388)
    static let working = Color(red: 0.796, green: 0.506, blue: 0.137)
    static let danger = Color(red: 0.769, green: 0.239, blue: 0.220)

    // Compatibility aliases mapped cleanly onto Alabaster & Frosted Ceramic tokens
    static let surface = hairlineCapsuleFill
    static let elevated = panelSolid
    static let ceramic = panelFill
    static let recessed = ceramicGrey
    static let hairline = insetDivider
    static let strongHairline = hairlineCapsuleStroke
    static let pillBorder = hairlineCapsuleStroke
    static let charcoal = obsidian
    static let shadowKey = panelAmbientShadow
    static let shadowAmbient = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0).opacity(0.05)
}

/// Restrained editorial motion curve `cubic-bezier(0.22, 1, 0.36, 1)` respecting Reduce Motion.
enum SLMistMotion {
    static let curve = Animation.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.32)

    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : curve
    }
}

/// Backdrop variation across subpages while sharing the signature `#F7F6F2` + 12pt micro-grid canvas.
enum SLRemoteLightStyle {
    case morningDiffuse
    case sundialGlow
    case studioPaper
    case viewportEdge
    case sessionSummary
}

private struct SLAlabasterGridCanvas: View {
    let style: SLRemoteLightStyle
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            (isDark ? SLMistPalette.darkCanvas : SLMistPalette.canvas)

            Canvas { context, size in
                let step: CGFloat = 12.0
                var grid = Path()
                var x: CGFloat = step
                while x < size.width {
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                    x += step
                }
                var y: CGFloat = step
                while y < size.height {
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
                context.stroke(
                    grid,
                    with: .color(isDark ? SLMistPalette.darkGridLine : SLMistPalette.gridLine),
                    lineWidth: 0.6
                )
            }

            if !reduceTransparency && !isDark {
                subtleZenithWash
            }
        }
        .ignoresSafeArea(.container)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var subtleZenithWash: some View {
        switch style {
        case .morningDiffuse:
            RadialGradient(
                colors: [Color.white.opacity(0.65), .clear],
                center: UnitPoint(x: 0.22, y: 0.08),
                startRadius: 12,
                endRadius: 310
            )
        case .sundialGlow:
            RadialGradient(
                colors: [Color.white.opacity(0.55), .clear],
                center: UnitPoint(x: 0.50, y: 0.36),
                startRadius: 16,
                endRadius: 290
            )
        case .studioPaper, .viewportEdge, .sessionSummary:
            RadialGradient(
                colors: [Color.white.opacity(0.48), .clear],
                center: UnitPoint(x: 0.50, y: 0.06),
                startRadius: 10,
                endRadius: 280
            )
        }
    }
}

extension View {
    func slRemoteSky(_ style: SLRemoteLightStyle = .morningDiffuse) -> some View {
        background { SLAlabasterGridCanvas(style: style) }
            .preferredColorScheme(.light)
            .tint(SLMistPalette.ink)
    }
}

// MARK: - 2. Two-Tier Frosted Ceramic Surfaces, Mercury Card & Tactile Controls

/// Primary translucent frosted ceramic panel (`rgba(242,242,239,0.80)` + `.ultraThinMaterial`, r=28, 1pt white rim, top inner highlight).
struct SLCeramicPanel<Content: View>: View {
    var cornerRadius: CGFloat = 28
    var padding: CGFloat = 0
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .background {
                ZStack {
                    if reduceTransparency {
                        shape.fill(SLMistPalette.panelSolid)
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(SLMistPalette.panelFill)
                    }
                }
                .overlay(alignment: .top) {
                    shape
                        .inset(by: 1)
                        .stroke(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.95), location: 0.0),
                                    .init(color: Color.white.opacity(0.0), location: 0.18)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                }
                .overlay {
                    shape.strokeBorder(SLMistPalette.panelOuterStroke, lineWidth: 1)
                }
                .shadow(color: SLMistPalette.panelAmbientShadow, radius: 20, x: 0, y: 14)
            }
    }
}

/// Backward-compatible alias for lightweight ceramic surface usages.
typealias SLCeramicCard = SLCeramicPanel

/// Secondary recessed group (`rgba(224,224,222,0.62)`, r=20) seated inside `SLCeramicPanel` or standalone tool strips.
struct SLCeramicInsetGroup<Content: View>: View {
    var cornerRadius: CGFloat = 20
    var padding: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .background(SLMistPalette.insetFill, in: shape)
    }
}

/// 1px hairline divider (`rgba(24,24,23,0.085)`) with 16pt horizontal inset for `SLCeramicInsetGroup`.
struct SLCeramicInsetDivider: View {
    var horizontalInset: CGFloat = 16
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(SLMistPalette.insetDivider)
            .frame(height: 1.0 / max(1.0, displayScale))
            .padding(.horizontal, horizontalInset)
    }
}

/// Liquid Black-Silver Focal Card (`#0F0F10`, r=22, soft diagonal flowing silver sheen + 1pt `rgba(255,255,255,0.24)` top highlight).
/// Restrained usage: maximum 1 focal card per page (Subpage 2 Connecting).
struct SLMercuryCard<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var progress: Double = 0.35
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .background {
                TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion)) { timeline in
                    let phase: Double = reduceMotion
                        ? 0.35
                        : (sin(timeline.date.timeIntervalSinceReferenceDate * 0.85) + 1.0) * 0.5
                    let shift: Double = min(1.0, max(0.0, progress * 0.55 + phase * 0.35))
                    ZStack {
                        shape.fill(SLMistPalette.mercuryBase)

                        // Diagonal silver-grey radial specular sheen
                        RadialGradient(
                            stops: [
                                .init(color: Color(white: 0.90).opacity(0.14), location: 0.0),
                                .init(color: Color(white: 0.68).opacity(0.05), location: 0.48),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: UnitPoint(x: 0.22 + shift * 0.46, y: 0.12 + phase * 0.14),
                            startRadius: 8,
                            endRadius: 260
                        )
                        .clipShape(shape)

                        // Restrained diagonal conic/linear metallic reflection band
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.07), location: 0.0),
                                .init(color: .clear, location: 0.38),
                                .init(color: Color(white: 0.78).opacity(0.05), location: 0.72),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: UnitPoint(x: 0.0, y: 0.0),
                            endPoint: UnitPoint(x: 1.0, y: 0.92)
                        )
                        .clipShape(shape)
                    }
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: SLMistPalette.mercuryTopRim, location: 0.0),
                                    .init(color: Color.white.opacity(0.09), location: 0.36),
                                    .init(color: Color.white.opacity(0.05), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    }
                    .shadow(color: Color.black.opacity(0.20), radius: 22, x: 0, y: 14)
                }
            }
    }
}

/// Damped spring press style (`scale 0.965`) respecting Reduce Motion.
struct SLObsidianPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1.0)
            .animation(
                reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.78),
                value: configuration.isPressed
            )
    }
}

/// Obsidian solid primary CTA (`#181817` fill + `#F7F6F2` text) or hairline-outlined secondary capsule.
struct SLRemoteAction: View {
    let title: String
    var symbol: String? = nil
    var prominent: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .tracking(0.15)
                if let symbol, !symbol.isEmpty {
                    Image(systemName: symbol)
                        .font(.footnote.weight(.semibold))
                }
            }
            .foregroundStyle(prominent ? SLMistPalette.obsidianText : SLMistPalette.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(pillBackground)
            .contentShape(Capsule())
        }
        .buttonStyle(SLObsidianPressStyle())
    }

    @ViewBuilder
    private var pillBackground: some View {
        if prominent {
            Capsule()
                .fill(SLMistPalette.obsidian)
                .shadow(color: SLMistPalette.obsidian.opacity(0.16), radius: 14, x: 0, y: 7)
        } else {
            Capsule()
                .fill(SLMistPalette.hairlineCapsuleFill)
                .overlay {
                    Capsule().strokeBorder(SLMistPalette.hairlineCapsuleStroke, lineWidth: 1)
                }
        }
    }
}

/// Soft Mist Ceramic-Grey borderless capsule button (`#EAEAE5`) or Hairline Outlined capsule (`rgba(247,246,242,0.72)` + `1pt`).
struct SLSecondaryCapsuleButton: View {
    enum Variant {
        case ceramicGrey
        case hairline
    }

    let title: String
    var symbol: String? = nil
    var variant: Variant = .ceramicGrey
    var foreground: Color = SLMistPalette.ink
    var fullWidth: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol, !symbol.isEmpty {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.footnote.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 18)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background {
                switch variant {
                case .ceramicGrey:
                    Capsule().fill(SLMistPalette.ceramicGrey)
                case .hairline:
                    Capsule()
                        .fill(SLMistPalette.hairlineCapsuleFill)
                        .overlay {
                            Capsule().strokeBorder(SLMistPalette.hairlineCapsuleStroke, lineWidth: 1)
                        }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(SLObsidianPressStyle())
    }
}

/// Hairline selector pill for navigation actions (e.g. "连接电脑" in Studio header).
struct SLMistPill<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.footnote.weight(.medium))
            .foregroundStyle(SLMistPalette.ink)
            .padding(.horizontal, 13)
            .frame(minHeight: 36)
            .background {
                Capsule()
                    .fill(SLMistPalette.hairlineCapsuleFill)
                    .overlay {
                        Capsule().strokeBorder(SLMistPalette.hairlineCapsuleStroke, lineWidth: 1)
                    }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// 38pt circular hairline icon button (`Color.clear` + `1pt rgba(24,24,23,0.42)`, 44x44 hit target).
struct SLChromeIconButton: View {
    let symbol: String
    let label: String
    var tint: Color = SLMistPalette.ink
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .overlay {
                    Circle().strokeBorder(SLMistPalette.iconRingStroke, lineWidth: 1)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(SLObsidianPressStyle())
        .accessibilityLabel(label)
    }
}

/// Sliding ceramic-grey / obsidian capsule segmented control (`#EAEAE5` rail + `#181817` active pill).
struct SLCeramicSegmentedControl<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option

    @Namespace private var segmentNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { idx in
                let optValue = options[idx].0
                let optTitle = options[idx].1
                let active = selection == optValue
                Button {
                    withAnimation(SLMistMotion.animation(reduceMotion: reduceMotion)) {
                        selection = optValue
                    }
                } label: {
                    Text(optTitle)
                        .font(.caption.weight(active ? .semibold : .medium))
                        .foregroundStyle(active ? SLMistPalette.obsidianText : SLMistPalette.secondaryInk)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 30)
                        .background {
                            if active {
                                Capsule()
                                    .fill(SLMistPalette.obsidian)
                                    .matchedGeometryEffect(id: "sl-seg-pill", in: segmentNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(SLMistPalette.ceramicGrey, in: Capsule())
    }
}

// MARK: - 3. Subpage 1: Minimal Host Identity & Dual-Route Ceramic Panel

/// Editorial minimal host header (zero bulky reticle/crosshair rings).
struct SLHostIdentityHeader: View {
    let paired: Bool
    let hostName: String
    let editorialTag: String
    let subtitle: String
    let statusDotTint: Color
    let isProbing: Bool
    let keyError: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotTint)
                    .frame(width: 6.5, height: 6.5)
                    .opacity(isProbing && pulse ? 0.38 : 1.0)
                Text(editorialTag)
                    .font(.system(.caption, design: .serif).italic())
                    .foregroundStyle(SLMistPalette.secondaryInk)
            }

            Text(hostName)
                .font(.system(size: 25, weight: .semibold))
                .monospacedDigit()
                .tracking(-0.2)
                .foregroundStyle(SLMistPalette.ink)
                .textSelection(.enabled)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }

            if let keyError, !keyError.isEmpty {
                Text(keyError)
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.danger)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .onAppear { syncPulse() }
        .onChange(of: isProbing) { _, _ in syncPulse() }
    }

    private func syncPulse() {
        guard isProbing && !reduceMotion else {
            pulse = false
            return
        }
        withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) {
            pulse = true
        }
    }
}

/// `SLCeramicPanel` embedding `SLCeramicInsetGroup` for dual routes (`直连` / `香港 ECS` + monospaced `ms` + green dot, tap to switch & probe).
struct SLRouteTelemetryDeck: View {
    let directHost: String
    let relayHost: String
    let directLatencyMs: Int?
    let relayLatencyMs: Int?
    let isProbing: Bool
    let preferDirect: Bool
    let onSelectRoute: (Bool) -> Void
    let onReprobe: () -> Void

    var body: some View {
        SLCeramicPanel(cornerRadius: 28, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("双路径通道")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SLMistPalette.secondaryInk)
                    Text("Dual Route")
                        .font(.system(.caption2, design: .serif).italic())
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                    Spacer(minLength: 8)
                    Button(action: onReprobe) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 10, weight: .semibold))
                            Text(isProbing ? "测速中" : "测速")
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 26)
                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("重新测速双路径")
                }
                .padding(.horizontal, 4)

                SLCeramicInsetGroup(cornerRadius: 20) {
                    VStack(spacing: 0) {
                        SLRouteOptionRow(
                            title: "直连",
                            host: directHost,
                            latencyMs: directLatencyMs,
                            isProbing: isProbing,
                            isSelected: preferDirect
                        ) {
                            onSelectRoute(true)
                        }

                        SLCeramicInsetDivider()

                        SLRouteOptionRow(
                            title: "香港 ECS",
                            host: relayHost,
                            latencyMs: relayLatencyMs,
                            isProbing: isProbing,
                            isSelected: !preferDirect
                        ) {
                            onSelectRoute(false)
                        }
                    }
                }
            }
        }
    }
}

private struct SLRouteOptionRow: View {
    let title: String
    let host: String
    let latencyMs: Int?
    let isProbing: Bool
    let isSelected: Bool
    let action: () -> Void

    private var isReachable: Bool {
        (latencyMs ?? -1) > 0
    }

    private var dotTint: Color {
        if isReachable { return SLMistPalette.online }
        if isProbing { return SLMistPalette.working }
        return SLMistPalette.tertiaryInk.opacity(0.45)
    }

    private var latencyLabel: String {
        if let ms = latencyMs {
            return ms < 0 ? "未响应" : "\(ms) ms"
        }
        return isProbing ? "测速中" : "待测"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .strokeBorder(
                            isSelected ? SLMistPalette.obsidian : SLMistPalette.tertiaryInk.opacity(0.45),
                            lineWidth: 1.2
                        )
                        .frame(width: 15, height: 15)
                    if isSelected {
                        Circle()
                            .fill(SLMistPalette.obsidian)
                            .frame(width: 8, height: 8)
                    }
                }

                HStack(spacing: 7) {
                    Text(title)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(SLMistPalette.ink)
                    Text(verbatim: host)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                HStack(spacing: 6) {
                    Circle()
                        .fill(dotTint)
                        .frame(width: 6, height: 6)
                    Text(latencyLabel)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(isReachable ? SLMistPalette.ink : SLMistPalette.tertiaryInk)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Clean frosted ceramic 3-step pairing card shown on Subpage 1 when unpaired.
struct SLUnpairedStepsCard: View {
    var body: some View {
        SLCeramicPanel(cornerRadius: 28, padding: 14) {
            SLCeramicInsetGroup(cornerRadius: 20) {
                VStack(spacing: 0) {
                    stepRow(num: "01", title: "开启电脑伴随端", detail: "生成一次性配对二维码")
                    SLCeramicInsetDivider()
                    stepRow(num: "02", title: "扫码锁定证书指纹", detail: "Ed25519 本机签名校验")
                    SLCeramicInsetDivider()
                    stepRow(num: "03", title: "双路径随时直连", detail: "直连与香港 ECS 自动容灾")
                }
            }
        }
    }

    private func stepRow(num: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Text(num)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(SLMistPalette.tertiaryInk)
                .frame(width: 22, alignment: .leading)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(SLMistPalette.ink)
            Spacer(minLength: 8)
            Text(detail)
                .font(.caption)
                .foregroundStyle(SLMistPalette.secondaryInk)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
    }
}

// MARK: - 4. Subpage 2: Single-Focus Liquid Black-Silver Connecting Card

enum SLProbeState: Equatable {
    case pending
    case probing
    case connected
    case failed
    case disabled

    var label: String {
        switch self {
        case .pending: "待探测"
        case .probing: "探测中"
        case .connected: "已连通"
        case .failed: "未连通"
        case .disabled: "未启用"
        }
    }

    var mercuryDotColor: Color {
        switch self {
        case .pending: Color.white.opacity(0.28)
        case .probing: Color(red: 0.93, green: 0.72, blue: 0.34)
        case .connected: Color(red: 0.25, green: 0.84, blue: 0.55)
        case .failed: Color(red: 0.94, green: 0.40, blue: 0.38)
        case .disabled: Color.white.opacity(0.18)
        }
    }

    var mercuryTextColor: Color {
        switch self {
        case .pending, .disabled: Color.white.opacity(0.45)
        case .probing: Color(white: 0.88)
        case .connected: Color(red: 0.34, green: 0.88, blue: 0.61)
        case .failed: Color(red: 0.95, green: 0.48, blue: 0.45)
        }
    }
}

struct SLProbeRow: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let state: SLProbeState
}

/// Single focal `SLMercuryCard` on Subpage 2 (Connecting): serif-italic micro-label, stage progress bar, and 3 hairline probe rows.
struct SLOpticalConnectingDeck: View {
    let title: String
    let host: String
    let rows: [SLProbeRow]
    let footer: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    private var completedSteps: Int {
        rows.filter { $0.state == .connected }.count
    }

    private var probingCount: Int {
        rows.filter { $0.state == .probing }.count
    }

    private var progressFraction: Double {
        let total = Double(max(1, rows.count))
        let partial = Double(completedSteps) + Double(probingCount) * 0.35
        return min(1.0, max(0.16, partial / total))
    }

    var body: some View {
        SLMercuryCard(cornerRadius: 22, progress: progressFraction) {
            VStack(alignment: .leading, spacing: 0) {
                headerSection
                    .padding(.horizontal, 20)
                    .padding(.top, 20)
                    .padding(.bottom, 16)

                mercuryDivider(inset: 0)

                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                        SLMercuryProbeRow(row: row)
                        if idx < rows.count - 1 {
                            mercuryDivider(inset: 20)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var headerSection: some View {
        let routeReady = rows.prefix(2).contains { $0.state == .connected }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("Secure Link")
                    .font(.system(.caption, design: .serif).italic())
                    .foregroundStyle(Color.white.opacity(0.56))
                Spacer(minLength: 8)
                if !host.isEmpty {
                    Text(verbatim: host)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.50))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            HStack(spacing: 8) {
                Circle()
                    .fill(routeReady ? Color(red: 0.28, green: 0.86, blue: 0.57) : Color(white: 0.88))
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.obsidianText)
                Spacer(minLength: 6)
                if !footer.isEmpty {
                    Text(footer)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.56))
                        .lineLimit(1)
                }
            }

            GeometryReader { geo in
                let barWidth = max(24.0, geo.size.width * CGFloat(progressFraction))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.72), Color.white],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: barWidth)
                        .animation(SLMistMotion.animation(reduceMotion: reduceMotion), value: progressFraction)
                }
            }
            .frame(height: 2.5)
        }
    }

    private func mercuryDivider(inset: CGFloat) -> some View {
        Rectangle()
            .fill(Color.white.opacity(0.085))
            .frame(height: 1.0 / max(1.0, displayScale))
            .padding(.horizontal, inset)
    }
}

private struct SLMercuryProbeRow: View {
    let row: SLProbeRow

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(
                        row.state == .disabled
                            ? Color.white.opacity(0.42)
                            : SLMistPalette.obsidianText.opacity(0.94)
                    )
                if !row.detail.isEmpty {
                    Text(verbatim: row.detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.44))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                if row.state == .probing {
                    ProgressView()
                        .tint(Color(white: 0.85))
                        .controlSize(.mini)
                } else {
                    Circle()
                        .fill(row.state.mercuryDotColor)
                        .frame(width: 6, height: 6)
                }
                Text(row.state.label)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(row.state.mercuryTextColor)
            }
        }
        .padding(.horizontal, 20)
        .frame(minHeight: 54)
    }
}

// MARK: - 5. Subpage 3: Session Ended Frosted Receipt & Transient Cards

/// Real session telemetry captured at disconnect/failure.
struct SLSessionSummary: Equatable {
    let host: String
    let modeLabel: String
    let routeLabel: String
    let durationSeconds: Int
    let lastRttMs: Int?
    let lastTargetName: String
    let endedAt: Date

    var formattedDuration: String {
        if durationSeconds <= 0 { return "刚建立" }
        let m = durationSeconds / 60
        let s = durationSeconds % 60
        if m >= 60 {
            let h = m / 60
            return "\(h) 小时 \(m % 60) 分"
        }
        return m > 0 ? "\(m) 分 \(s) 秒" : "\(s) 秒"
    }

    var formattedRoute: String {
        let base = routeLabel.isEmpty ? "自动路由" : routeLabel
        if let rtt = lastRttMs, rtt > 0 {
            return "\(base) · \(rtt) ms"
        }
        return base
    }

    var formattedTime: String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt.string(from: endedAt)
    }
}

/// Centered soft frosted `SLCeramicPanel` embedding `SLCeramicInsetGroup` with only core captured receipt rows (zero bloated 2x2 grid).
struct SLSessionReceiptCard: View {
    let reason: String
    let summary: SLSessionSummary?
    let fallbackHost: String?

    var body: some View {
        let hostText: String = {
            if let summary, !summary.host.isEmpty { return summary.host }
            return fallbackHost ?? "未记录主机"
        }()
        let durationText = summary?.formattedDuration ?? "—"
        let routeText = summary?.formattedRoute ?? "双路径待命"
        let focusText = summary.map { "\($0.modeLabel) · \($0.lastTargetName)" } ?? "SL 工作室"

        return SLCeramicPanel(cornerRadius: 28, padding: 16) {
            VStack(spacing: 14) {
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(SLMistPalette.tertiaryInk)
                            .frame(width: 5.5, height: 5.5)
                        Text(summary.map { "Session Closed · \($0.formattedTime)" } ?? "Session Closed")
                            .font(.system(.caption, design: .serif).italic().monospacedDigit())
                            .foregroundStyle(SLMistPalette.tertiaryInk)
                    }
                    .padding(.top, 4)

                    Text("本次连接已结束")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)

                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .padding(.horizontal, 8)
                }

                SLCeramicInsetGroup(cornerRadius: 20) {
                    VStack(spacing: 0) {
                        receiptRow(label: "主机", value: hostText, mono: true)
                        SLCeramicInsetDivider()
                        receiptRow(label: "时长", value: durationText, mono: true)
                        SLCeramicInsetDivider()
                        receiptRow(label: "通道与延迟", value: routeText, mono: true)
                        SLCeramicInsetDivider()
                        receiptRow(label: "最后焦点", value: focusText, mono: false)
                    }
                }
            }
        }
    }

    private func receiptRow(label: String, value: String, mono: Bool) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(SLMistPalette.secondaryInk)
            Spacer(minLength: 10)
            Text(verbatim: value)
                .font(mono ? .footnote.weight(.medium).monospacedDigit() : .footnote.weight(.medium))
                .foregroundStyle(SLMistPalette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }
}

/// Frosted ceramic card for Waiting / Locked / Failed / Keychain transient states.
struct SLTransientHeroCard: View {
    let symbol: String
    let accent: Color
    let badge: String
    let title: String
    let subtitle: String
    var highlightCode: String? = nil

    var body: some View {
        SLCeramicPanel(cornerRadius: 28, padding: 22) {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(SLMistPalette.ceramicGrey)
                        .frame(width: 56, height: 56)
                    Image(systemName: symbol)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(accent)
                }

                HStack(spacing: 6) {
                    Circle()
                        .fill(accent)
                        .frame(width: 6, height: 6)
                    Text(badge)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLMistPalette.secondaryInk)
                }

                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(SLMistPalette.ink)
                    .multilineTextAlignment(.center)

                if let code = highlightCode, !code.isEmpty {
                    Text(verbatim: code)
                        .font(.system(size: 26, weight: .semibold, design: .monospaced))
                        .tracking(5)
                        .foregroundStyle(SLMistPalette.ink)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(SLMistPalette.insetFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineSpacing(3.5)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 6. Subpage 5: SL Studio Sliding Companion Segmented Rail & Quiet Empty State

/// Sliding ceramic-grey / obsidian capsule roster rail for the 5 Studio companions.
struct SLStudioAgentRosterBar: View {
    let selected: StudioAgentID
    let states: [StudioAgentID: StudioAgentWorkState]
    let statusLabel: (StudioAgentID) -> String
    let onSelect: (StudioAgentID) -> Void

    @Namespace private var rosterNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(StudioAgentID.allCases) { id in
                    let isSelected = id == selected
                    let state = states[id] ?? .idle
                    SLStudioRosterSegmentButton(
                        title: id.title,
                        duty: shortDuty(for: state, fallback: statusLabel(id)),
                        dotColor: dotColor(for: state),
                        selected: isSelected,
                        namespace: rosterNS
                    ) {
                        withAnimation(SLMistMotion.animation(reduceMotion: reduceMotion)) {
                            onSelect(id)
                        }
                    }
                }
            }
            .padding(4)
            .background(SLMistPalette.insetFill, in: Capsule())
        }
    }

    private func dotColor(for state: StudioAgentWorkState) -> Color {
        switch state {
        case .thinking, .streaming: SLMistPalette.working
        case .waiting: SLMistPalette.ink
        case .completed: SLMistPalette.online
        case .overworked: SLMistPalette.danger
        case .idle, .resting: SLMistPalette.tertiaryInk.opacity(0.65)
        }
    }

    private func shortDuty(for state: StudioAgentWorkState, fallback: String) -> String {
        switch state {
        case .thinking, .streaming: "在岗"
        case .waiting: "待回"
        case .overworked: "过劳"
        case .completed: "完成"
        case .resting: "漫游"
        case .idle: fallback.isEmpty ? "待命" : "漫游"
        }
    }
}

private struct SLStudioRosterSegmentButton: View {
    let title: String
    let duty: String
    let dotColor: Color
    let selected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5.5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                Text(title)
                    .font(.footnote.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? SLMistPalette.obsidianText : SLMistPalette.ink)
                Text(duty)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? SLMistPalette.obsidianText.opacity(0.68) : SLMistPalette.tertiaryInk)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                if selected {
                    Capsule()
                        .fill(SLMistPalette.obsidian)
                        .matchedGeometryEffect(id: "sl-studio-roster-pill", in: namespace)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Quiet frosted inset empty-conversation state for SL Studio.
struct SLStudioEmptyState: View {
    let agentTitle: String
    let seatLabel: String
    let dutyLabel: String
    let onInspect: () -> Void
    let onOpenBoard: () -> Void

    var body: some View {
        SLCeramicInsetGroup(cornerRadius: 20, padding: 18) {
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Text("\(agentTitle) · \(dutyLabel)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)
                    Text("暂无对话记录 · 工位「\(seatLabel)」，轻点上方舞台角色或连接在线窗口即可沟通")
                        .font(.caption)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                }

                HStack(spacing: 8) {
                    Button(action: onInspect) {
                        Label("伙伴详情", systemImage: "person.text.rectangle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SLMistPalette.ink)
                            .padding(.horizontal, 13)
                            .frame(minHeight: 34)
                            .background(SLMistPalette.hairlineCapsuleFill, in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(SLMistPalette.hairlineCapsuleStroke, lineWidth: 1)
                            }
                    }
                    Button(action: onOpenBoard) {
                        Label("白板工单", systemImage: "list.bullet.rectangle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SLMistPalette.ink)
                            .padding(.horizontal, 13)
                            .frame(minHeight: 34)
                            .background(SLMistPalette.hairlineCapsuleFill, in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(SLMistPalette.hairlineCapsuleStroke, lineWidth: 1)
                            }
                    }
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
    }
}
