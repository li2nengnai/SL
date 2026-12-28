import SwiftUI

/// Porcelain-mist architectural design tokens shared across Remote, Connection, Studio, and Screen views.
enum SLMistPalette {
    static let canvas = Color(red: 0.968, green: 0.965, blue: 0.955)
    static let surface = Color.white.opacity(0.84)
    static let elevated = Color.white.opacity(0.95)
    static let paperCard = Color.white.opacity(0.56)
    static let paperRecessed = Color(red: 0.945, green: 0.939, blue: 0.924).opacity(0.72)

    static let ink = Color(red: 0.085, green: 0.095, blue: 0.115)
    static let secondaryInk = Color(red: 0.37, green: 0.40, blue: 0.44)
    static let tertiaryInk = Color(red: 0.55, green: 0.58, blue: 0.62)

    static let hairline = Color(red: 0.085, green: 0.095, blue: 0.115).opacity(0.09)
    static let warmHairline = Color(red: 0.25, green: 0.22, blue: 0.18).opacity(0.16)
    static let softHairline = Color(red: 0.25, green: 0.22, blue: 0.18).opacity(0.09)
    static let pillBorder = Color(red: 0.22, green: 0.20, blue: 0.17).opacity(0.14)

    static let charcoal = Color(red: 0.098, green: 0.106, blue: 0.122)
    static let charcoalBorder = Color.white.opacity(0.10)

    static let online = Color(red: 0.14, green: 0.58, blue: 0.37)
    static let working = Color(red: 0.80, green: 0.50, blue: 0.12)
    static let danger = Color(red: 0.78, green: 0.24, blue: 0.23)
    static let cyan = Color(red: 0.10, green: 0.48, blue: 0.68)

    static let sunlightWarm = Color(red: 1.00, green: 0.945, blue: 0.835)
    static let sunlightGold = Color(red: 0.87, green: 0.66, blue: 0.28)
    static let botanical = Color(red: 0.34, green: 0.47, blue: 0.34)
    static let botanicalSoft = Color(red: 0.48, green: 0.60, blue: 0.45)
    static let paperShadow = Color(red: 0.18, green: 0.15, blue: 0.11).opacity(0.055)
}

/// Differentiated natural sunlight mood per subpage — never oblique outdoor Tyndall beams.
enum SLRemoteLightStyle {
    /// Subpage 1 (Remote Home): ultra-soft diffuse morning window halo in the top-leading corner.
    case morningDiffuse
    /// Subpage 2 (Connecting): calm zenith sundial luminance centered behind the Signal Bridge.
    case sundialGlow
    /// Subpage 3 (SL Studio): subtle afternoon paper warmth from top-trailing echoing studio window light.
    case studioPaper
    /// Subpage 4 (Remote Screen): whisper-light top horizon wash preserving video contrast.
    case viewportEdge
}

/// Calm porcelain-mist paper canvas with page-differentiated ambient light and zero per-frame cost.
private struct SLRemoteSky: View {
    let style: SLRemoteLightStyle
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            SLMistPalette.canvas
            if !reduceTransparency {
                GeometryReader { bounds in
                    Image("Still.jpg")
                        .resizable()
                        .scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .clipped()
                        .opacity(contrast == .increased ? 0.018 : 0.045)
                }
                ambientWash
            }
        }
        .ignoresSafeArea(.container)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var ambientWash: some View {
        let strength: Double = contrast == .increased ? 0.45 : 1.0
        switch style {
        case .morningDiffuse:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: SLMistPalette.sunlightWarm.opacity(0.62 * strength), location: 0.0),
                        .init(color: Color(red: 0.995, green: 0.975, blue: 0.935).opacity(0.36 * strength), location: 0.42),
                        .init(color: .clear, location: 1.0)
                    ],
                    center: UnitPoint(x: 0.08, y: 0.03),
                    startRadius: 12,
                    endRadius: 360
                )
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.30 * strength), location: 0),
                        .init(color: .clear, location: 0.55),
                        .init(color: Color(red: 0.925, green: 0.922, blue: 0.910).opacity(0.24 * strength), location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

        case .sundialGlow:
            RadialGradient(
                stops: [
                    .init(color: SLMistPalette.sunlightWarm.opacity(0.56 * strength), location: 0.0),
                    .init(color: Color(red: 0.99, green: 0.968, blue: 0.918).opacity(0.24 * strength), location: 0.48),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.50, y: 0.27),
                startRadius: 18,
                endRadius: 310
            )

        case .studioPaper:
            RadialGradient(
                stops: [
                    .init(color: SLMistPalette.sunlightWarm.opacity(0.42 * strength), location: 0.0),
                    .init(color: Color(red: 0.99, green: 0.97, blue: 0.93).opacity(0.18 * strength), location: 0.50),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.88, y: 0.08),
                startRadius: 10,
                endRadius: 310
            )

        case .viewportEdge:
            RadialGradient(
                stops: [
                    .init(color: SLMistPalette.sunlightWarm.opacity(0.32 * strength), location: 0.0),
                    .init(color: .clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.50, y: 0.04),
                startRadius: 10,
                endRadius: 270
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

// MARK: - Delicate Hand-Drawn Single Grass / Sprout Micro-Accent

enum SLSproutVariant {
    /// Fine curving single blade with tiny companion shoot (for Remote Home action/frame edge).
    case cornerBlade
    /// Minimal twin-leaf sprout resting quietly at a hairline baseline (for Signal Bridge / Trackpad).
    case twinSprout
    /// Slender ink-drawn reed sprig (for Studio empty paper state).
    case reedSprig
}

/// Ultra-restrained hand-drawn botanical micro-mark (never a full meadow strip).
struct SLSproutAccent: View {
    let variant: SLSproutVariant
    var swaying: Bool = false
    var tint: Color = SLMistPalette.botanical
    var secondaryTint: Color = SLMistPalette.botanicalSoft

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swayPhase = false

    private var size: CGSize {
        switch variant {
        case .cornerBlade: CGSize(width: 18, height: 20)
        case .twinSprout:  CGSize(width: 16, height: 15)
        case .reedSprig:   CGSize(width: 24, height: 22)
        }
    }

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width
            let h = canvasSize.height
            let stroke = StrokeStyle(lineWidth: 0.95, lineCap: .round, lineJoin: .round)
            let fine = StrokeStyle(lineWidth: 0.78, lineCap: .round, lineJoin: .round)

            switch variant {
            case .cornerBlade:
                var mainBlade = Path()
                mainBlade.move(to: CGPoint(x: w * 0.36, y: h * 0.95))
                mainBlade.addQuadCurve(
                    to: CGPoint(x: w * 0.78, y: h * 0.14),
                    control: CGPoint(x: w * 0.34, y: h * 0.42)
                )
                context.stroke(mainBlade, with: .color(tint), style: stroke)

                var sideShoot = Path()
                sideShoot.move(to: CGPoint(x: w * 0.38, y: h * 0.95))
                sideShoot.addQuadCurve(
                    to: CGPoint(x: w * 0.14, y: h * 0.42),
                    control: CGPoint(x: w * 0.30, y: h * 0.65)
                )
                context.stroke(sideShoot, with: .color(secondaryTint), style: fine)

                var bud = Path()
                bud.move(to: CGPoint(x: w * 0.48, y: h * 0.62))
                bud.addQuadCurve(
                    to: CGPoint(x: w * 0.86, y: h * 0.48),
                    control: CGPoint(x: w * 0.66, y: h * 0.48)
                )
                context.stroke(bud, with: .color(secondaryTint.opacity(0.85)), style: fine)

            case .twinSprout:
                var stem = Path()
                stem.move(to: CGPoint(x: w * 0.50, y: h * 0.94))
                stem.addQuadCurve(
                    to: CGPoint(x: w * 0.52, y: h * 0.42),
                    control: CGPoint(x: w * 0.46, y: h * 0.66)
                )
                context.stroke(stem, with: .color(tint), style: fine)

                var leftLeaf = Path()
                leftLeaf.move(to: CGPoint(x: w * 0.50, y: h * 0.52))
                leftLeaf.addQuadCurve(
                    to: CGPoint(x: w * 0.16, y: h * 0.24),
                    control: CGPoint(x: w * 0.34, y: h * 0.22)
                )
                leftLeaf.addQuadCurve(
                    to: CGPoint(x: w * 0.50, y: h * 0.52),
                    control: CGPoint(x: w * 0.28, y: h * 0.48)
                )
                context.stroke(leftLeaf, with: .color(tint.opacity(0.9)), style: fine)

                var rightLeaf = Path()
                rightLeaf.move(to: CGPoint(x: w * 0.52, y: h * 0.48))
                rightLeaf.addQuadCurve(
                    to: CGPoint(x: w * 0.86, y: h * 0.20),
                    control: CGPoint(x: w * 0.68, y: h * 0.18)
                )
                rightLeaf.addQuadCurve(
                    to: CGPoint(x: w * 0.52, y: h * 0.48),
                    control: CGPoint(x: w * 0.74, y: h * 0.44)
                )
                context.stroke(rightLeaf, with: .color(secondaryTint), style: fine)

            case .reedSprig:
                var stem = Path()
                stem.move(to: CGPoint(x: w * 0.42, y: h * 0.94))
                stem.addCurve(
                    to: CGPoint(x: w * 0.74, y: h * 0.12),
                    control1: CGPoint(x: w * 0.40, y: h * 0.60),
                    control2: CGPoint(x: w * 0.56, y: h * 0.26)
                )
                context.stroke(stem, with: .color(tint.opacity(0.82)), style: stroke)

                var bladeL = Path()
                bladeL.move(to: CGPoint(x: w * 0.44, y: h * 0.80))
                bladeL.addQuadCurve(
                    to: CGPoint(x: w * 0.14, y: h * 0.34),
                    control: CGPoint(x: w * 0.30, y: h * 0.52)
                )
                context.stroke(bladeL, with: .color(secondaryTint.opacity(0.75)), style: fine)

                var bladeR = Path()
                bladeR.move(to: CGPoint(x: w * 0.52, y: h * 0.56))
                bladeR.addQuadCurve(
                    to: CGPoint(x: w * 0.86, y: h * 0.42),
                    control: CGPoint(x: w * 0.68, y: h * 0.42)
                )
                context.stroke(bladeR, with: .color(secondaryTint.opacity(0.72)), style: fine)
            }
        }
        .frame(width: size.width, height: size.height)
        .rotationEffect(
            .degrees((swaying && !reduceMotion) ? (swayPhase ? 3.0 : -2.2) : 0),
            anchor: .bottom
        )
        .onAppear {
            guard swaying && !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                swayPhase = true
            }
        }
        .onChange(of: swaying) { _, active in
            if active && !reduceMotion {
                withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                    swayPhase = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.35)) {
                    swayPhase = false
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Primary Deep-Ink Action & Architectural Pill

/// Primary deep-ink capsule action (or restrained hairline secondary pill when `prominent == false`).
struct SLRemoteAction: View {
    let title: String
    let symbol: String
    var prominent: Bool = true
    var showSprout: Bool = false
    var sproutReady: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(prominent ? Color.white : SLMistPalette.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(pillBackground)
                .contentShape(Capsule())
        }
        .buttonStyle(SoftPress(fade: false))
        .overlay(alignment: .topTrailing) {
            if showSprout {
                SLSproutAccent(variant: .cornerBlade, swaying: sproutReady)
                    .offset(x: -22, y: -15)
            }
        }
    }

    @ViewBuilder
    private var pillBackground: some View {
        if prominent {
            Capsule()
                .fill(SLMistPalette.charcoal)
                .overlay { Capsule().strokeBorder(SLMistPalette.charcoalBorder, lineWidth: 0.5) }
                .shadow(color: Color.black.opacity(0.12), radius: 12, y: 5)
        } else {
            Capsule()
                .fill(SLMistPalette.paperCard)
                .overlay { Capsule().strokeBorder(SLMistPalette.warmHairline, lineWidth: 0.5) }
        }
    }
}

/// Lightweight architectural paper pill reserved for interactive selectors (screen/window, host, agent).
struct SLMistPill<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.footnote.weight(.medium))
            .foregroundStyle(SLMistPalette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                Capsule()
                    .fill(SLMistPalette.paperCard)
                    .overlay { Capsule().strokeBorder(SLMistPalette.warmHairline, lineWidth: 0.5) }
                    .shadow(color: SLMistPalette.paperShadow, radius: 4, y: 1.5)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

// MARK: - Subpage 1: Architectural Device Emblem & Compact Dual-Route Latency Bar

/// Minimalist architectural heading with an outer hairline status ring on warm porcelain paper.
struct SLConnectionHeading: View {
    let symbol: String
    let accent: Color
    let title: String
    let subtitle: String
    let connecting: Bool
    var readyRing: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringSweep = false

    var body: some View {
        VStack(spacing: 12) {
            emblem.padding(.bottom, 6)
            Text(title)
                .font(.title3.weight(.semibold))
                .tracking(0.2)
                .foregroundStyle(SLMistPalette.ink)
                .textSelection(.enabled)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(SLMistPalette.secondaryInk)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var emblem: some View {
        ZStack {
            // Outer architectural 0.5pt warm-stone status ring with delicate cardinal ticks
            Circle()
                .strokeBorder(SLMistPalette.warmHairline, lineWidth: 0.6)
                .frame(width: 84, height: 84)

            if readyRing && !connecting {
                Circle()
                    .trim(from: 0.08, to: 0.30)
                    .stroke(
                        SLMistPalette.online.opacity(0.65),
                        style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 84, height: 84)
            }

            if connecting {
                Circle()
                    .trim(from: 0.0, to: 0.24)
                    .stroke(
                        SLMistPalette.sunlightGold,
                        style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
                    )
                    .frame(width: 84, height: 84)
                    .rotationEffect(.degrees(ringSweep ? 360 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) {
                            ringSweep = true
                        }
                    }
            }

            // Inner warm translucent paper medallion (zero puffy drop shadow)
            Circle()
                .fill(SLMistPalette.paperCard)
                .overlay { Circle().strokeBorder(SLMistPalette.softHairline, lineWidth: 0.5) }
                .frame(width: 66, height: 66)

            Image(systemName: symbol)
                .font(.system(size: 25, weight: .light))
                .foregroundStyle(accent)
        }
        .overlay(alignment: .topTrailing) {
            if readyRing && !connecting {
                Circle()
                    .fill(SLMistPalette.online)
                    .frame(width: 6, height: 6)
                    .padding(3)
                    .background(SLMistPalette.canvas, in: Circle())
                    .offset(x: -5, y: 5)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Compact two-row architectural route strip showing primary/backup badges and live latency preview.
struct SLRouteLatencyBar: View {
    let directHost: String
    let relayHost: String
    /// Live TCP preview latency in ms (`nil` = probing/idle, `-1` = unreachable, `>= 1` = ms).
    let directLatencyMs: Int?
    let relayLatencyMs: Int?
    let isProbing: Bool
    let onTap: () -> Void

    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                routeRow(
                    badge: "主",
                    primary: true,
                    label: "直连",
                    host: directHost,
                    latencyMs: directLatencyMs
                )
                Rectangle()
                    .fill(SLMistPalette.softHairline)
                    .frame(height: 0.5)
                    .padding(.horizontal, 12)
                routeRow(
                    badge: "备",
                    primary: false,
                    label: "香港 ECS",
                    host: relayHost,
                    latencyMs: relayLatencyMs
                )
            }
            .background {
                shape
                    .fill(SLMistPalette.paperCard)
                    .overlay { shape.strokeBorder(SLMistPalette.warmHairline, lineWidth: 0.5) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    private func routeRow(
        badge: String,
        primary: Bool,
        label: String,
        host: String,
        latencyMs: Int?
    ) -> some View {
        HStack(spacing: 8) {
            Text(badge)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(primary ? SLMistPalette.ink : SLMistPalette.secondaryInk)
                .frame(width: 18, height: 18)
                .background {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(primary ? SLMistPalette.ink.opacity(0.07) : Color.clear)
                        .overlay {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(SLMistPalette.warmHairline, lineWidth: 0.5)
                        }
                }

            Text(label)
                .font(.footnote.weight(.medium))
                .foregroundStyle(SLMistPalette.ink)
                .lineLimit(1)

            Text(verbatim: host)
                .font(.caption.monospacedDigit())
                .foregroundStyle(SLMistPalette.secondaryInk)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 6)

            latencyBadge(latencyMs)

            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(SLMistPalette.tertiaryInk)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
    }

    @ViewBuilder
    private func latencyBadge(_ ms: Int?) -> some View {
        if let ms {
            if ms < 0 {
                HStack(spacing: 4) {
                    Circle().fill(SLMistPalette.tertiaryInk.opacity(0.45)).frame(width: 4.5, height: 4.5)
                    Text("未通")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                }
            } else {
                let tint: Color = ms <= 80 ? SLMistPalette.online : (ms <= 180 ? SLMistPalette.working : SLMistPalette.danger)
                HStack(spacing: 4) {
                    Circle().fill(tint).frame(width: 4.5, height: 4.5)
                    Text("\(ms) ms")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(tint)
                }
            }
        } else if isProbing {
            Text("测速")
                .font(.caption2)
                .foregroundStyle(SLMistPalette.tertiaryInk)
        } else {
            Text("待测")
                .font(.caption2)
                .foregroundStyle(SLMistPalette.tertiaryInk.opacity(0.8))
        }
    }
}

// MARK: - Subpage 2: Light-Paper Sundial Signal Bridge (Zero Black Sharkode Card)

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

/// Warm-paper "Sundial Signal Bridge" replacing the heavy dark diagnostic card during connection.
struct SLSignalBridgeView: View {
    let title: String
    let host: String
    let rows: [SLProbeRow]
    let footer: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let ledgerShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    private var hasConnectedLink: Bool {
        rows.contains { $0.state == .connected }
    }

    var body: some View {
        VStack(spacing: 22) {
            bridgeStage
            titleBlock
            probeLedger
        }
        .accessibilityElement(children: .contain)
    }

    private var bridgeStage: some View {
        VStack(spacing: 10) {
            HStack(alignment: .bottom, spacing: 0) {
                phoneLineArt
                sundialArc
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                pcLineArt
            }
            .padding(.horizontal, 6)

            HStack {
                Text("iPhone")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .frame(width: 56, alignment: .center)
                Spacer(minLength: 8)
                Text(host.isEmpty ? "我的电脑" : host)
                    .font(.caption2.monospaced())
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: 56, maxWidth: 148, alignment: .center)
            }
        }
    }

    private var phoneLineArt: some View {
        Canvas { context, size in
            let rect = CGRect(x: 15, y: 12, width: 26, height: 46)
            let frame = Path(roundedRect: rect, cornerRadius: 5.5)
            context.fill(frame, with: .color(SLMistPalette.paperCard))
            context.stroke(frame, with: .color(SLMistPalette.ink.opacity(0.84)), lineWidth: 1.0)

            // Tiny Dynamic Island hairline pill
            let island = Path(roundedRect: CGRect(x: 24, y: 16.5, width: 8, height: 2.2), cornerRadius: 1.1)
            context.fill(island, with: .color(SLMistPalette.ink.opacity(0.75)))

            // Subtle home bar hairline
            let bar = Path(roundedRect: CGRect(x: 23, y: 53.5, width: 10, height: 1.1), cornerRadius: 0.55)
            context.fill(bar, with: .color(SLMistPalette.ink.opacity(0.32)))
        }
        .frame(width: 56, height: 62)
        .accessibilityHidden(true)
    }

    private var pcLineArt: some View {
        Canvas { context, size in
            let screen = Path(roundedRect: CGRect(x: 6, y: 14, width: 44, height: 30), cornerRadius: 4)
            context.fill(screen, with: .color(SLMistPalette.paperCard))
            context.stroke(screen, with: .color(SLMistPalette.ink.opacity(0.84)), lineWidth: 1.0)

            let inner = Path(roundedRect: CGRect(x: 9.5, y: 17.5, width: 37, height: 22), cornerRadius: 1.8)
            context.stroke(inner, with: .color(SLMistPalette.warmHairline), lineWidth: 0.5)

            var stand = Path()
            stand.move(to: CGPoint(x: 28, y: 44))
            stand.addLine(to: CGPoint(x: 28, y: 53))
            stand.move(to: CGPoint(x: 19, y: 53))
            stand.addLine(to: CGPoint(x: 37, y: 53))
            context.stroke(
                stand,
                with: .color(SLMistPalette.ink.opacity(0.78)),
                style: StrokeStyle(lineWidth: 1.0, lineCap: .round)
            )
        }
        .frame(width: 56, height: 62)
        .accessibilityHidden(true)
    }

    private var sundialArc: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { tick in
            let raw = tick.date.timeIntervalSinceReferenceDate * 0.42
            let frac = reduceMotion ? 0.5 : (raw - floor(raw))
            let pulseT = 0.5 - 0.5 * cos(frac * .pi * 2)

            ZStack(alignment: .bottom) {
                Canvas { context, size in
                    let w = size.width
                    let h = size.height
                    let left = CGPoint(x: 8, y: h - 11)
                    let right = CGPoint(x: w - 8, y: h - 11)
                    let ctrl = CGPoint(x: w * 0.5, y: 4)

                    // Soft projected sundial light shadow resting on the warm paper baseline
                    let shadowRect = CGRect(x: w * 0.16, y: h - 14.5, width: w * 0.68, height: 7)
                    context.fill(
                        Path(ellipseIn: shadowRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                SLMistPalette.sunlightGold.opacity(hasConnectedLink ? 0.24 : 0.18),
                                .clear
                            ]),
                            center: CGPoint(x: w * 0.5, y: h - 11),
                            startRadius: 2,
                            endRadius: w * 0.36
                        )
                    )

                    // Paper horizon baseline
                    var base = Path()
                    base.move(to: left)
                    base.addLine(to: right)
                    context.stroke(base, with: .color(SLMistPalette.warmHairline), lineWidth: 0.6)

                    // Sundial arc track
                    var arc = Path()
                    arc.move(to: left)
                    arc.addQuadCurve(to: right, control: ctrl)
                    context.stroke(
                        arc,
                        with: .color(SLMistPalette.ink.opacity(0.22)),
                        style: StrokeStyle(lineWidth: 0.75, lineCap: .round, dash: [2.5, 3.5])
                    )

                    // Fine sundial degree ticks along the bridge arc
                    for step in 1...7 {
                        let t = CGFloat(step) / 8.0
                        let p = quadPoint(t: t, p0: left, p1: ctrl, p2: right)
                        var tickPath = Path()
                        tickPath.move(to: CGPoint(x: p.x, y: p.y - 2.2))
                        tickPath.addLine(to: CGPoint(x: p.x, y: p.y + 2.2))
                        context.stroke(tickPath, with: .color(SLMistPalette.warmHairline), lineWidth: 0.55)
                    }

                    // Active illuminated signal span & gliding sundial pulse bead
                    let t = CGFloat(pulseT)
                    let bead = quadPoint(t: t, p0: left, p1: ctrl, p2: right)
                    let beadColor = hasConnectedLink ? SLMistPalette.online : SLMistPalette.sunlightGold

                    let haloRect = CGRect(x: bead.x - 9, y: bead.y - 9, width: 18, height: 18)
                    context.fill(
                        Path(ellipseIn: haloRect),
                        with: .radialGradient(
                            Gradient(colors: [beadColor.opacity(0.36), .clear]),
                            center: bead,
                            startRadius: 1,
                            endRadius: 9
                        )
                    )
                    context.fill(
                        Path(ellipseIn: CGRect(x: bead.x - 3.2, y: bead.y - 3.2, width: 6.4, height: 6.4)),
                        with: .color(beadColor)
                    )

                    // Projected shadow needle drop directly beneath the gliding sun bead
                    var gnomon = Path()
                    gnomon.move(to: CGPoint(x: bead.x, y: bead.y + 4.5))
                    gnomon.addLine(to: CGPoint(x: bead.x, y: h - 11))
                    context.stroke(gnomon, with: .color(beadColor.opacity(0.22)), lineWidth: 0.5)
                }

                // Minuscule restrained hand-drawn twin sprout beside the sundial baseline
                SLSproutAccent(variant: .twinSprout, swaying: hasConnectedLink)
                    .opacity(0.75)
                    .offset(x: -24, y: -9)
            }
        }
        .accessibilityHidden(true)
    }

    private func quadPoint(t: CGFloat, p0: CGPoint, p1: CGPoint, p2: CGPoint) -> CGPoint {
        let mt = 1 - t
        let x = mt * mt * p0.x + 2 * mt * t * p1.x + t * t * p2.x
        let y = mt * mt * p0.y + 2 * mt * t * p1.y + t * t * p2.y
        return CGPoint(x: x, y: y)
    }

    private var titleBlock: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.headline)
                .foregroundStyle(SLMistPalette.ink)
            if !footer.isEmpty {
                HStack(spacing: 6) {
                    ProgressView()
                        .tint(SLMistPalette.secondaryInk)
                        .controlSize(.mini)
                    Text(footer)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .multilineTextAlignment(.center)
    }

    private var probeLedger: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                probeItem(rows[index])
                if index < rows.count - 1 {
                    Rectangle()
                        .fill(SLMistPalette.softHairline)
                        .frame(height: 0.5)
                        .padding(.horizontal, 16)
                }
            }
        }
        .padding(.vertical, 4)
        .background {
            ledgerShape
                .fill(SLMistPalette.paperCard)
                .overlay { ledgerShape.strokeBorder(SLMistPalette.warmHairline, lineWidth: 0.5) }
        }
    }

    private func probeItem(_ row: SLProbeRow) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.subheadline.weight(.medium))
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
            HStack(spacing: 6) {
                if row.state == .probing {
                    ProgressView()
                        .tint(row.state.dotColor)
                        .controlSize(.mini)
                } else {
                    Circle()
                        .fill(row.state.dotColor)
                        .frame(width: 6, height: 6)
                }
                Text(row.state.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(row.state.textColor)
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

// MARK: - Subpage 3: Studio Calm Architectural Paper Empty State

struct SLStudioEmptyState: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            SLSproutAccent(variant: .reedSprig)
                .opacity(0.82)
            Rectangle()
                .fill(SLMistPalette.warmHairline)
                .frame(width: 32, height: 0.5)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(SLMistPalette.secondaryInk)
            if !detail.isEmpty {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.tertiaryInk)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}
