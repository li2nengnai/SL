import SwiftUI

// MARK: - 1. Optical Alabaster & Instrument Graphite Design System

/// Crisp iOS 26 gallery-grade palette shared across Remote, Connection, Ended, Screen, and Studio subpages.
/// Clean neutral-cool alabaster surfaces, luminous ceramic layers, and surgical telemetry accents — zero muddy yellow tints.
enum SLMistPalette {
    static let canvas = Color(red: 0.957, green: 0.961, blue: 0.971)
    static let canvasDeep = Color(red: 0.922, green: 0.931, blue: 0.949)
    static let surface = Color.white.opacity(0.86)
    static let elevated = Color.white
    static let ceramic = Color.white.opacity(0.94)
    static let recessed = Color(red: 0.929, green: 0.936, blue: 0.949)

    static let ink = Color(red: 0.067, green: 0.078, blue: 0.098)
    static let secondaryInk = Color(red: 0.345, green: 0.376, blue: 0.427)
    static let tertiaryInk = Color(red: 0.525, green: 0.557, blue: 0.608)

    static let hairline = Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.085)
    static let strongHairline = Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.135)
    static let warmHairline = Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.11)
    static let pillBorder = Color(red: 0.07, green: 0.09, blue: 0.13).opacity(0.11)

    static let charcoal = Color(red: 0.078, green: 0.090, blue: 0.114)
    static let charcoalRaised = Color(red: 0.125, green: 0.141, blue: 0.173)
    static let charcoalBorder = Color.white.opacity(0.13)

    static let online = Color(red: 0.063, green: 0.635, blue: 0.396)
    static let working = Color(red: 0.851, green: 0.510, blue: 0.094)
    static let danger = Color(red: 0.839, green: 0.231, blue: 0.220)
    static let cyan = Color(red: 0.118, green: 0.431, blue: 0.910)

    static let shadowKey = Color(red: 0.06, green: 0.08, blue: 0.14).opacity(0.065)
    static let shadowAmbient = Color(red: 0.06, green: 0.08, blue: 0.14).opacity(0.032)
}

/// Atmospheric daylight backdrop mode tuned specifically for each subpage (zero oblique homepage Tyndall rays).
enum SLRemoteLightStyle {
    /// Subpage 1 (Remote Home): luminous zenith daylight mist with crisp cool horizon falloff.
    case morningDiffuse
    /// Subpage 2 (Connecting): focused cobalt-silver optical aura centered behind the live link bridge.
    case sundialGlow
    /// Subpage 3 (SL Studio): clean gallery alabaster that lets the hand-drawn 16:9 studio illustration breathe.
    case studioPaper
    /// Subpage 4 (Remote Screen): ultra-clean studio slate-mist maximizing contrast around the dark desktop stream.
    case viewportEdge
    /// Subpage 5 (Ended / Summary): calm silver-daylight receipt backdrop.
    case sessionSummary
}

private struct SLRemoteSky: View {
    let style: SLRemoteLightStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.976, green: 0.980, blue: 0.988), location: 0.0),
                    .init(color: SLMistPalette.canvas, location: 0.48),
                    .init(color: SLMistPalette.canvasDeep.opacity(0.72), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            if !reduceTransparency {
                atmosphericGlow
            }
        }
        .ignoresSafeArea(.container)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var atmosphericGlow: some View {
        let strength: Double = contrast == .increased ? 0.35 : 1.0
        switch style {
        case .morningDiffuse:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.92 * strength), location: 0.0),
                        .init(color: Color(red: 0.90, green: 0.94, blue: 0.99).opacity(0.42 * strength), location: 0.48),
                        .init(color: .clear, location: 1.0)
                    ],
                    center: UnitPoint(x: 0.50, y: 0.14),
                    startRadius: 16,
                    endRadius: 340
                )
                RadialGradient(
                    stops: [
                        .init(color: SLMistPalette.online.opacity(0.055 * strength), location: 0.0),
                        .init(color: .clear, location: 1.0)
                    ],
                    center: UnitPoint(x: 0.86, y: 0.24),
                    startRadius: 10,
                    endRadius: 240
                )
            }

        case .sundialGlow:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: SLMistPalette.cyan.opacity(0.085 * strength), location: 0.0),
                        .init(color: Color.white.opacity(0.55 * strength), location: 0.46),
                        .init(color: .clear, location: 1.0)
                    ],
                    center: UnitPoint(x: 0.50, y: 0.25),
                    startRadius: 16,
                    endRadius: 320
                )
            }

        case .studioPaper:
            RadialGradient(
                stops: [
                    .init(color: Color.white.opacity(0.75 * strength), location: 0.0),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.50, y: 0.18),
                startRadius: 10,
                endRadius: 340
            )

        case .viewportEdge:
            RadialGradient(
                stops: [
                    .init(color: Color.white.opacity(0.65 * strength), location: 0.0),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.50, y: 0.06),
                startRadius: 10,
                endRadius: 280
            )

        case .sessionSummary:
            RadialGradient(
                stops: [
                    .init(color: Color.white.opacity(0.88 * strength), location: 0.0),
                    .init(color: SLMistPalette.online.opacity(0.05 * strength), location: 0.42),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.50, y: 0.18),
                startRadius: 14,
                endRadius: 320
            )
        }
    }
}

extension View {
    func slRemoteSky(_ style: SLRemoteLightStyle = .morningDiffuse) -> some View {
        background { SLRemoteSky(style: style) }
            .preferredColorScheme(.light)
            .tint(SLMistPalette.ink)
    }
}

// MARK: - 2. Shared Ceramic Card, Glass Controls & Precision Primitives

/// Luminous specular ceramic card surface with top highlight bevel and two-stage ambient shadow.
struct SLCeramicCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .background {
                shape
                    .fill(SLMistPalette.ceramic)
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(0.95), location: 0.0),
                                    .init(color: SLMistPalette.hairline, location: 0.35),
                                    .init(color: SLMistPalette.strongHairline, location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.75
                        )
                    }
                    .shadow(color: SLMistPalette.shadowKey, radius: 16, y: 6)
                    .shadow(color: SLMistPalette.shadowAmbient, radius: 3, y: 1)
            }
    }
}

/// Primary sculpted obsidian-graphite capsule action (or crisp ceramic secondary pill).
struct SLRemoteAction: View {
    let title: String
    let symbol: String
    var prominent: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .tracking(0.15)
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(prominent ? Color.white : SLMistPalette.ink)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(pillBackground)
            .contentShape(Capsule())
        }
        .buttonStyle(SoftPress(fade: false))
    }

    @ViewBuilder
    private var pillBackground: some View {
        if prominent {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [SLMistPalette.charcoalRaised, SLMistPalette.charcoal],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    Capsule().strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.24), Color.white.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                }
                .shadow(color: SLMistPalette.charcoal.opacity(0.24), radius: 14, y: 7)
        } else {
            Capsule()
                .fill(SLMistPalette.ceramic)
                .overlay { Capsule().strokeBorder(SLMistPalette.strongHairline, lineWidth: 0.65) }
                .shadow(color: SLMistPalette.shadowAmbient, radius: 6, y: 2)
        }
    }
}

/// Tactile iOS 26 glass-ceramic selector pill for window, host, and quick navigation menus.
struct SLMistPill<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.footnote.weight(.medium))
            .foregroundStyle(SLMistPalette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background {
                Capsule()
                    .fill(SLMistPalette.ceramic)
                    .overlay {
                        Capsule().strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.9), SLMistPalette.strongHairline],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.65
                        )
                    }
                    .shadow(color: SLMistPalette.shadowKey.opacity(0.75), radius: 6, y: 2)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Circular iOS 26 chrome button for navigation bars (44x44 hit target).
struct SLChromeIconButton: View {
    let symbol: String
    let label: String
    var tint: Color = SLMistPalette.ink
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 38, height: 38)
                .background {
                    Circle()
                        .fill(SLMistPalette.ceramic)
                        .overlay { Circle().strokeBorder(SLMistPalette.hairline, lineWidth: 0.6) }
                        .shadow(color: SLMistPalette.shadowAmbient, radius: 5, y: 2)
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress(fade: false))
        .accessibilityLabel(label)
    }
}

/// Reusable compact status pill with optical dot indicator.
struct SLStatusCapsule: View {
    let text: String
    let tint: Color
    var pulsing: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                if pulsing && !reduceMotion {
                    Circle()
                        .fill(tint.opacity(0.28))
                        .frame(width: 12, height: 12)
                        .scaleEffect(pulse ? 1.25 : 0.72)
                        .opacity(pulse ? 0.15 : 0.75)
                }
                Circle()
                    .fill(tint)
                    .frame(width: 6, height: 6)
            }
            Text(text)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(SLMistPalette.ink.opacity(0.86))
                .lineLimit(1)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(tint.opacity(0.09))
                .overlay { Capsule().strokeBorder(tint.opacity(0.20), lineWidth: 0.6) }
        }
        .onAppear {
            guard pulsing && !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - 3. Subpage 1: Remote Host Console Hero & Dual-Route Telemetry Deck

/// Precision optical host showcase card for Subpage 1 (Remote Home).
struct SLHostHeroCard: View {
    let paired: Bool
    let hostName: String
    let subtitle: String
    let statusBadgeText: String
    let statusTint: Color
    let isProbing: Bool
    let keyError: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweep = false

    var body: some View {
        SLCeramicCard(cornerRadius: 28) {
            VStack(spacing: 0) {
                ZStack {
                    SLOpticalRingsCanvas(accent: statusTint, active: paired)
                        .frame(height: 146)

                    emblemCore
                }
                .padding(.top, 10)

                VStack(spacing: 8) {
                    Text(hostName)
                        .font(.title3.weight(.bold))
                        .tracking(0.2)
                        .foregroundStyle(SLMistPalette.ink)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    SLStatusCapsule(text: statusBadgeText, tint: statusTint, pulsing: isProbing)

                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundStyle(SLMistPalette.secondaryInk)
                            .lineSpacing(3)
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)
                    }

                    if let keyError, !keyError.isEmpty {
                        Text(keyError)
                            .font(.caption)
                            .foregroundStyle(SLMistPalette.danger)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)

                if paired {
                    Rectangle()
                        .fill(SLMistPalette.hairline)
                        .frame(height: 0.5)
                    trustSpecStrip
                }
            }
        }
    }

    private var emblemCore: some View {
        ZStack {
            Circle()
                .strokeBorder(SLMistPalette.strongHairline, lineWidth: 0.75)
                .frame(width: 86, height: 86)

            if paired {
                Circle()
                    .trim(from: 0.0, to: isProbing ? 0.28 : 0.42)
                    .stroke(
                        AngularGradient(
                            colors: [statusTint.opacity(0.05), statusTint, statusTint.opacity(0.25)],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                    )
                    .frame(width: 86, height: 86)
                    .rotationEffect(.degrees(sweep ? 360 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: isProbing ? 1.8 : 9.0).repeatForever(autoreverses: false)) {
                            sweep = true
                        }
                    }
            }

            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.white, SLMistPalette.recessed.opacity(0.75)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(0.95), lineWidth: 1.0)
                }
                .shadow(color: SLMistPalette.shadowKey, radius: 10, y: 4)
                .frame(width: 68, height: 68)

            Image(systemName: paired ? "desktopcomputer" : "qrcode.viewfinder")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(SLMistPalette.ink)
        }
        .accessibilityHidden(true)
    }

    private var trustSpecStrip: some View {
        HStack(spacing: 0) {
            specItem(icon: "lock.shield", text: "Ed25519")
            divider
            specItem(icon: "checkmark.seal", text: "证书指纹锁定")
            divider
            specItem(icon: "arrow.triangle.branch", text: "双路径容灾")
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 10)
        .background(SLMistPalette.recessed.opacity(0.45))
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 28,
                bottomTrailingRadius: 28,
                topTrailingRadius: 0,
                style: .continuous
            )
        )
    }

    private var divider: some View {
        Rectangle()
            .fill(SLMistPalette.hairline)
            .frame(width: 0.5, height: 14)
    }

    private func specItem(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(SLMistPalette.secondaryInk)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(SLMistPalette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Subtle geometric optical reticle behind the host emblem (zero doodles).
private struct SLOpticalRingsCanvas: View {
    let accent: Color
    let active: Bool

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            for (idx, radius) in [CGFloat(56), 76, 98].enumerated() {
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                let opacity = (active ? 0.085 : 0.055) - Double(idx) * 0.02
                context.stroke(
                    Path(ellipseIn: rect),
                    with: .color(SLMistPalette.ink.opacity(max(0.02, opacity))),
                    style: StrokeStyle(lineWidth: 0.6, dash: idx == 1 ? [3, 4] : [])
                )
            }

            // Crisp horizon & zenith hairlines framing the emblem
            var cross = Path()
            cross.move(to: CGPoint(x: center.x - 118, y: center.y))
            cross.addLine(to: CGPoint(x: center.x - 52, y: center.y))
            cross.move(to: CGPoint(x: center.x + 52, y: center.y))
            cross.addLine(to: CGPoint(x: center.x + 118, y: center.y))
            context.stroke(cross, with: .color(SLMistPalette.ink.opacity(0.06)), lineWidth: 0.6)

            // Soft optical glow bloom centered behind emblem
            let glowRect = CGRect(x: center.x - 74, y: center.y - 74, width: 148, height: 148)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [accent.opacity(active ? 0.11 : 0.04), .clear]),
                    center: center,
                    startRadius: 12,
                    endRadius: 74
                )
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Side-by-side 2-column dual-route telemetry deck with live latency & signal quality bars.
struct SLRouteTelemetryDeck: View {
    let directHost: String
    let relayHost: String
    let directLatencyMs: Int?
    let relayLatencyMs: Int?
    let isProbing: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                SLRouteMetricTile(
                    role: "主路径",
                    isPrimary: true,
                    title: "Tailscale 直连",
                    host: directHost,
                    latencyMs: directLatencyMs,
                    isProbing: isProbing
                )
                SLRouteMetricTile(
                    role: "备选中转",
                    isPrimary: false,
                    title: "香港 ECS",
                    host: relayHost,
                    latencyMs: relayLatencyMs,
                    isProbing: isProbing
                )
            }
        }
        .buttonStyle(SoftPress(fade: false))
    }
}

private struct SLRouteMetricTile: View {
    let role: String
    let isPrimary: Bool
    let title: String
    let host: String
    let latencyMs: Int?
    let isProbing: Bool

    private var signalTint: Color {
        guard let ms = latencyMs else { return SLMistPalette.tertiaryInk }
        if ms < 0 { return SLMistPalette.tertiaryInk }
        if ms <= 60 { return SLMistPalette.online }
        if ms <= 160 { return SLMistPalette.working }
        return SLMistPalette.danger
    }

    private var activeBars: Int {
        guard let ms = latencyMs, ms > 0 else { return 0 }
        if ms <= 40 { return 4 }
        if ms <= 100 { return 3 }
        if ms <= 180 { return 2 }
        return 1
    }

    private var latencyText: String {
        if let ms = latencyMs {
            return ms < 0 ? "未连通" : "\(ms) ms"
        }
        return isProbing ? "测速中" : "待测"
    }

    var body: some View {
        SLCeramicCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text(role)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isPrimary ? SLMistPalette.cyan : SLMistPalette.secondaryInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            (isPrimary ? SLMistPalette.cyan.opacity(0.10) : SLMistPalette.recessed),
                            in: Capsule()
                        )
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)
                        .lineLimit(1)
                    Text(verbatim: host)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                HStack(alignment: .bottom, spacing: 6) {
                    Text(latencyText)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle((latencyMs ?? -1) > 0 ? signalTint : SLMistPalette.tertiaryInk)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    signalBars
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var signalBars: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(1...4, id: \.self) { level in
                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                    .fill(level <= activeBars ? signalTint : SLMistPalette.ink.opacity(0.10))
                    .frame(width: 3.5, height: CGFloat(4 + level * 2.5))
            }
        }
        .accessibilityHidden(true)
    }
}

/// Compact 3-step guide shown on Subpage 1 when no computer is paired yet.
struct SLUnpairedStepsCard: View {
    var body: some View {
        SLCeramicCard(cornerRadius: 20) {
            HStack(spacing: 8) {
                step("01", "开启电脑伴随端")
                arrow
                step("02", "扫码锁定指纹")
                arrow
                step("03", "随时一键直连")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
        }
    }

    private var arrow: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(SLMistPalette.tertiaryInk.opacity(0.65))
    }

    private func step(_ num: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Text(num)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(SLMistPalette.cyan)
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(SLMistPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 4. Subpage 2: Precision Optical Handshake Visualizer & Pipeline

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

    var dotColor: Color {
        switch self {
        case .pending: SLMistPalette.tertiaryInk.opacity(0.45)
        case .probing: SLMistPalette.working
        case .connected: SLMistPalette.online
        case .failed: SLMistPalette.danger
        case .disabled: SLMistPalette.tertiaryInk.opacity(0.28)
        }
    }

    var textColor: Color {
        switch self {
        case .pending, .disabled: SLMistPalette.tertiaryInk
        case .probing: SLMistPalette.working
        case .connected: SLMistPalette.online
        case .failed: SLMistPalette.danger
        }
    }
}

struct SLProbeRow: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let state: SLProbeState
}

/// Modern optical handshake deck for Subpage 2 (Connecting) — luminous ceramic & liquid waveguide, zero black card.
struct SLOpticalConnectingDeck: View {
    let title: String
    let host: String
    let rows: [SLProbeRow]
    let footer: String

    private var completedSteps: Int {
        rows.filter { $0.state == .connected }.count
    }

    private var hasConnectedRoute: Bool {
        rows.prefix(2).contains { $0.state == .connected }
    }

    private var progressFraction: CGFloat {
        let base: CGFloat = 0.18
        let done = CGFloat(completedSteps) / CGFloat(max(1, rows.count))
        return min(1.0, max(base, done))
    }

    var body: some View {
        VStack(spacing: 14) {
            heroBridgeCard
            pipelineCard
        }
        .accessibilityElement(children: .contain)
    }

    private var heroBridgeCard: some View {
        SLCeramicCard(cornerRadius: 28) {
            VStack(spacing: 16) {
                HStack(alignment: .center, spacing: 0) {
                    endpointNode(symbol: "iphone", title: "iPhone", active: true)
                    SLWaveguideCanvas(connected: hasConnectedRoute)
                        .frame(maxWidth: .infinity)
                        .frame(height: 76)
                    endpointNode(symbol: "desktopcomputer", title: host.isEmpty ? "电脑" : host, active: hasConnectedRoute)
                }
                .padding(.horizontal, 14)
                .padding(.top, 20)

                VStack(spacing: 6) {
                    Text(title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SLMistPalette.ink)
                    if !footer.isEmpty {
                        SLStatusCapsule(
                            text: footer,
                            tint: hasConnectedRoute ? SLMistPalette.online : SLMistPalette.cyan,
                            pulsing: true
                        )
                    }
                }

                // Precision optical progress bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(SLMistPalette.ink.opacity(0.07))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        SLMistPalette.cyan,
                                        hasConnectedRoute ? SLMistPalette.online : SLMistPalette.cyan.opacity(0.75)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(24, geo.size.width * progressFraction))
                            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: completedSteps)
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 22)
                .padding(.bottom, 20)
            }
        }
    }

    private func endpointNode(symbol: String, title: String, active: Bool) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(SLMistPalette.recessed.opacity(0.75))
                    .overlay {
                        Circle().strokeBorder(
                            active ? SLMistPalette.cyan.opacity(0.32) : SLMistPalette.hairline,
                            lineWidth: 0.9
                        )
                    }
                    .frame(width: 54, height: 54)
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(SLMistPalette.ink)
            }
            Text(title)
                .font(.caption2.weight(.medium).monospaced())
                .foregroundStyle(SLMistPalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 72)
        }
    }

    private var pipelineCard: some View {
        SLCeramicCard(cornerRadius: 22) {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    SLProbeStepRow(row: rows[index], index: index + 1)
                    if index < rows.count - 1 {
                        Rectangle()
                            .fill(SLMistPalette.hairline)
                            .frame(height: 0.5)
                            .padding(.leading, 54)
                            .padding(.trailing, 16)
                    }
                }
            }
            .padding(.vertical, 6)
        }
    }
}

private struct SLWaveguideCanvas: View {
    let connected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { tick in
            let t = reduceMotion ? 0.5 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.0) / 2.0
            Canvas { context, size in
                let w = size.width
                let cy = size.height * 0.44
                let p0 = CGPoint(x: 6, y: cy)
                let p2 = CGPoint(x: w - 6, y: cy)
                let upperCtrl = CGPoint(x: w * 0.5, y: 10)
                let lowerCtrl = CGPoint(x: w * 0.5, y: size.height - 12)

                // Secondary relay curve (subtle dashed baseline)
                var lowerArc = Path()
                lowerArc.move(to: p0)
                lowerArc.addQuadCurve(to: p2, control: lowerCtrl)
                context.stroke(
                    lowerArc,
                    with: .color(SLMistPalette.ink.opacity(0.10)),
                    style: StrokeStyle(lineWidth: 0.85, dash: [3, 4])
                )

                // Primary optical channel arc
                var upperArc = Path()
                upperArc.move(to: p0)
                upperArc.addQuadCurve(to: p2, control: upperCtrl)
                let channelTint = connected ? SLMistPalette.online : SLMistPalette.cyan
                context.stroke(
                    upperArc,
                    with: .color(channelTint.opacity(connected ? 0.42 : 0.24)),
                    style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
                )

                // Central verification node lens
                let mid = CGPoint(x: w * 0.5, y: cy)
                let lensRect = CGRect(x: mid.x - 10, y: mid.y - 10, width: 20, height: 20)
                context.fill(Path(ellipseIn: lensRect), with: .color(Color.white))
                context.stroke(
                    Path(ellipseIn: lensRect),
                    with: .color(channelTint.opacity(0.35)),
                    lineWidth: 0.9
                )
                context.fill(
                    Path(ellipseIn: CGRect(x: mid.x - 3, y: mid.y - 3, width: 6, height: 6)),
                    with: .color(channelTint)
                )

                // Gliding photonic packets along the primary arc
                for offset in [0.0, 0.5] {
                    let frac = (t + offset).truncatingRemainder(dividingBy: 1.0)
                    let pt = quadPoint(t: CGFloat(frac), p0: p0, p1: upperCtrl, p2: p2)
                    let edgeFade = sin(frac * .pi)
                    let halo = CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)
                    context.fill(
                        Path(ellipseIn: halo),
                        with: .radialGradient(
                            Gradient(colors: [channelTint.opacity(0.42 * edgeFade), .clear]),
                            center: pt,
                            startRadius: 1,
                            endRadius: 8
                        )
                    )
                    context.fill(
                        Path(ellipseIn: CGRect(x: pt.x - 2.6, y: pt.y - 2.6, width: 5.2, height: 5.2)),
                        with: .color(channelTint.opacity(0.95 * edgeFade))
                    )
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func quadPoint(t: CGFloat, p0: CGPoint, p1: CGPoint, p2: CGPoint) -> CGPoint {
        let mt = 1 - t
        return CGPoint(
            x: mt * mt * p0.x + 2 * mt * t * p1.x + t * t * p2.x,
            y: mt * mt * p0.y + 2 * mt * t * p1.y + t * t * p2.y
        )
    }
}

private struct SLProbeStepRow: View {
    let row: SLProbeRow
    let index: Int

    var body: some View {
        HStack(spacing: 12) {
            stepBadge

            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(row.state == .disabled ? SLMistPalette.tertiaryInk : SLMistPalette.ink)
                if !row.detail.isEmpty {
                    Text(verbatim: row.detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }

            Spacer(minLength: 8)

            Text(row.state.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(row.state.textColor)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(row.state.dotColor.opacity(0.11), in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var stepBadge: some View {
        ZStack {
            Circle()
                .fill(row.state.dotColor.opacity(0.12))
                .frame(width: 28, height: 28)
            switch row.state {
            case .probing:
                ProgressView()
                    .tint(row.state.dotColor)
                    .controlSize(.mini)
            case .connected:
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(row.state.dotColor)
            case .failed:
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(row.state.dotColor)
            case .pending, .disabled:
                Text("\(index)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(SLMistPalette.tertiaryInk)
            }
        }
    }
}

// MARK: - 5. Subpage 3: Session Ended Receipt & Transient State Cards

/// Real session telemetry captured at disconnect/failure so the Ended screen shows genuine session facts.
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

/// Complete, structured ceramic receipt deck for Subpage 3 (Ended / Disconnected) — zero lifeless blank expanse.
struct SLSessionReceiptCard: View {
    let reason: String
    let summary: SLSessionSummary?
    let fallbackHost: String?

    var body: some View {
        SLCeramicCard(cornerRadius: 28) {
            VStack(spacing: 0) {
                VStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .strokeBorder(SLMistPalette.online.opacity(0.24), lineWidth: 1.0)
                            .frame(width: 72, height: 72)
                        Circle()
                            .fill(SLMistPalette.online.opacity(0.09))
                            .frame(width: 56, height: 56)
                        Image(systemName: "checkmark")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(SLMistPalette.online)
                    }
                    .padding(.top, 22)

                    Text("本次连接已结束")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SLMistPalette.ink)

                    Text(reason)
                        .font(.footnote)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .padding(.horizontal, 18)

                    if let summary {
                        SLStatusCapsule(text: "结束于 \(summary.formattedTime)", tint: SLMistPalette.secondaryInk)
                    }
                }
                .padding(.bottom, 18)

                Rectangle()
                    .fill(SLMistPalette.hairline)
                    .frame(height: 0.5)

                telemetryGrid
                    .padding(14)
            }
        }
    }

    private var telemetryGrid: some View {
        let hostText: String = {
            if let summary, !summary.host.isEmpty { return summary.host }
            return fallbackHost ?? "未记录主机"
        }()
        let durationText = summary?.formattedDuration ?? "—"
        let routeText = summary?.formattedRoute ?? "双路径就绪"
        let focusText = summary.map { "\($0.modeLabel) · \($0.lastTargetName)" } ?? "SL 工作室"

        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                receiptMetric(icon: "desktopcomputer", label: "目标主机", value: hostText, mono: true)
                receiptMetric(icon: "clock", label: "连接时长", value: durationText, mono: true)
            }
            HStack(spacing: 8) {
                receiptMetric(icon: "bolt.horizontal", label: "通道与延迟", value: routeText, mono: true)
                receiptMetric(icon: "macwindow", label: "最后焦点", value: focusText, mono: false)
            }
        }
    }

    private func receiptMetric(icon: String, label: String, value: String, mono: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(SLMistPalette.tertiaryInk)
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(SLMistPalette.tertiaryInk)
            }
            Text(verbatim: value)
                .font(mono ? .caption.weight(.semibold).monospacedDigit() : .caption.weight(.semibold))
                .foregroundStyle(SLMistPalette.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SLMistPalette.recessed.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Side-by-side quick mode resume cards shown on the Ended screen when a paired host is ready.
struct SLQuickReentryDeck: View {
    let preferredVideo: Bool
    let onOpenStudio: () -> Void
    let onOpenVideo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            reentryTile(
                symbol: "sparkles",
                tint: SLMistPalette.cyan,
                title: "SL 工作室",
                subtitle: "轻量化对话与伙伴舞台",
                highlighted: !preferredVideo,
                action: onOpenStudio
            )
            reentryTile(
                symbol: "macwindow",
                tint: SLMistPalette.ink,
                title: "远程屏幕",
                subtitle: "实时桌面与精准触控",
                highlighted: preferredVideo,
                action: onOpenVideo
            )
        }
    }

    private func reentryTile(
        symbol: String,
        tint: Color,
        title: String,
        subtitle: String,
        highlighted: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            SLCeramicCard(cornerRadius: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: symbol)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(tint)
                            .frame(width: 32, height: 32)
                            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Spacer()
                        if highlighted {
                            Text("上次")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(SLMistPalette.secondaryInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(SLMistPalette.recessed, in: Capsule())
                        }
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .buttonStyle(SoftPress(fade: false))
    }
}

/// Sculpted ceramic hero card for Waiting / Locked / Failed / Keychain transient states.
struct SLTransientHeroCard: View {
    let symbol: String
    let accent: Color
    let badge: String
    let title: String
    let subtitle: String
    var highlightCode: String? = nil

    var body: some View {
        SLCeramicCard(cornerRadius: 28) {
            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .strokeBorder(accent.opacity(0.24), lineWidth: 1.0)
                        .frame(width: 74, height: 74)
                    Circle()
                        .fill(accent.opacity(0.10))
                        .frame(width: 58, height: 58)
                    Image(systemName: symbol)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(accent)
                }

                SLStatusCapsule(text: badge, tint: accent)

                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(SLMistPalette.ink)
                    .multilineTextAlignment(.center)

                if let code = highlightCode, !code.isEmpty {
                    Text(verbatim: code)
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .tracking(5)
                        .foregroundStyle(SLMistPalette.ink)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(SLMistPalette.recessed, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineSpacing(4)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - 6. Subpage 5: SL Studio Roster Rail & Empty Workspace Deck

/// Interactive 5-companion live roster strip directly beneath the hand-drawn Studio stage.
struct SLStudioAgentRosterBar: View {
    let selected: StudioAgentID
    let states: [StudioAgentID: StudioAgentWorkState]
    let statusLabel: (StudioAgentID) -> String
    let onSelect: (StudioAgentID) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(StudioAgentID.allCases) { id in
                    let isSelected = id == selected
                    let state = states[id] ?? .idle
                    SLStudioRosterChip(
                        title: id.title,
                        duty: shortDuty(for: state, fallback: statusLabel(id)),
                        dotColor: dotColor(for: state),
                        selected: isSelected
                    ) {
                        onSelect(id)
                    }
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    private func dotColor(for state: StudioAgentWorkState) -> Color {
        switch state {
        case .thinking, .streaming: SLMistPalette.working
        case .waiting: SLMistPalette.cyan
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

private struct SLStudioRosterChip: View {
    let title: String
    let duty: String
    let dotColor: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6.5, height: 6.5)
                Text(title)
                    .font(.footnote.weight(selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.white : SLMistPalette.ink)
                Text(duty)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selected ? Color.white.opacity(0.72) : SLMistPalette.tertiaryInk)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background {
                if selected {
                    Capsule()
                        .fill(SLMistPalette.charcoal)
                        .shadow(color: SLMistPalette.charcoal.opacity(0.20), radius: 8, y: 3)
                } else {
                    Capsule()
                        .fill(SLMistPalette.ceramic)
                        .overlay { Capsule().strokeBorder(SLMistPalette.hairline, lineWidth: 0.65) }
                }
            }
            .frame(minHeight: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress(fade: false))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Refined gallery empty-conversation card for SL Studio (zero cartoon doodles).
struct SLStudioEmptyState: View {
    let agentTitle: String
    let seatLabel: String
    let dutyLabel: String
    let onInspect: () -> Void
    let onOpenBoard: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(SLMistPalette.recessed)
                    .frame(width: 48, height: 48)
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(SLMistPalette.secondaryInk)
            }

            VStack(spacing: 5) {
                Text("\(agentTitle) · \(dutyLabel)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.ink)
                Text("暂无对话记录 · 工位「\(seatLabel)」，轻点上方舞台角色或连接在线窗口即可沟通")
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, 18)
            }

            HStack(spacing: 8) {
                Button(action: onInspect) {
                    Label("伙伴详情", systemImage: "person.text.rectangle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLMistPalette.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(SLMistPalette.recessed, in: Capsule())
                }
                Button(action: onOpenBoard) {
                    Label("白板工单", systemImage: "list.bullet.rectangle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLMistPalette.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(SLMistPalette.recessed, in: Capsule())
                }
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 12)
    }
}
