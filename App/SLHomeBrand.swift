import SwiftUI

extension RemoteStage {
    var isConnected: Bool {
        switch self {
        case .hostStatus, .viewOnly, .requestingControl, .controllable: true
        default: false
        }
    }

    var isConnecting: Bool {
        switch self {
        case .connecting, .waiting, .scanning: true
        default: false
        }
    }

    var connectionLabel: String {
        isConnected ? "已连接" : isConnecting ? "连接中" : "未连接"
    }
}

struct SLGlassTopBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let spaceName: String
    let stage: RemoteStage
    let onSpaceTap: () -> Void
    let onStudioTap: () -> Void
    let onRemoteTap: () -> Void
    let onSettingsTap: () -> Void
    let onRecentTap: () -> Void
    let onEditDesktopTap: () -> Void

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 19

    private var ink: Color { reduceTransparency ? .white : .primary }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                SLSkyLineWordmark()
                    .padding(.leading, 6)

                Spacer(minLength: 0)

                HStack(spacing: 0) {
                    shortcut("SL 工作室", "sparkles", "quick-studio", onStudioTap)
                    shortcut("远程电脑", "desktopcomputer", "quick-remote", onRemoteTap)
                        .foregroundStyle(stage.isConnected ? Color.accentColor : ink)
                        .accessibilityValue(stage.connectionLabel)
                    Capsule().fill(ink.opacity(0.18)).frame(width: 1, height: 17)
                        .accessibilityHidden(true)
                    shortcut("空间设置", "gearshape", "options", onSettingsTap)
                        .contextMenu {
                            Button("最近打开", systemImage: "clock", action: onRecentTap)
                            Button("布置桌面", systemImage: "square.grid.2x2", action: onEditDesktopTap)
                        }
                }
                .padding(.horizontal, 4)
                .fixedSize()
                .slGlass(in: Capsule(), style: .clear, interactive: true)
                .slLightCatch("top-shortcuts", in: Capsule())
            }

            HStack(spacing: 8) {
                Button(action: onSpaceTap) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.on.square")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ink.opacity(0.75))
                        Text(spaceName)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(ink.opacity(0.6))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
                    .contentShape(Capsule())
                }
                .slGlass(in: Capsule(), style: .clear, interactive: true)
                .slLightCatch("space-pill", in: Capsule())
                .accessibilityIdentifier("spaces")
                .accessibilityLabel("SkyLine · " + spaceName)
                .accessibilityValue(stage.connectionLabel)
                .accessibilityHint("切换或新建空间")

                Spacer(minLength: 0)

                Button(action: onRemoteTap) {
                    HStack(spacing: 7) {
                        Image(systemName: "circle.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(stage.isConnected ? Color.green : stage.isConnecting ? .orange : ink.opacity(0.45))
                            .shadow(color: stage.isConnected ? .green.opacity(0.7) : .clear, radius: 4)
                            .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion && (stage.isConnecting || stage.isConnected))
                            .accessibilityLabel(stage.connectionLabel)
                            .accessibilityIdentifier("home-connection")
                        Text(statusText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
                    .contentShape(Capsule())
                }
                .slGlass(in: Capsule(), style: .clear, interactive: true)
                .slLightCatch("status-pill", in: Capsule())
                .accessibilityIdentifier("home-status")
                .accessibilityLabel("远程电脑")
                .accessibilityValue(stage.connectionLabel)
            }
            .font(.subheadline.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
    }

    private var statusText: String {
        stage.isConnected ? "电脑在线" : stage.isConnecting ? "正在连接" : "电脑离线"
    }

    private func shortcut(_ title: String, _ symbol: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: min(23, iconSize), weight: .medium))
                .frame(width: 44, height: 48)
                .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Floating SkyLine wordmark: full serif italic with depth, a cloud swash, and a sheen that tracks the beam.
struct SLSkyLineWordmark: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.slTyndall) private var tyndall
    @State private var frame: CGRect = .zero

    private var dark: Bool { scheme == .dark }

    private var face: some View {
        Text("SkyLine")
            .font(.system(size: 31, weight: .bold, design: .serif).italic())
            .tracking(-0.2)
            .lineLimit(1)
            .fixedSize()
    }

    private var fill: LinearGradient {
        LinearGradient(
            colors: dark
                ? [.white, Color(red: 0.80, green: 0.87, blue: 0.94)]
                : [Color(red: 0.13, green: 0.21, blue: 0.26), Color(red: 0.27, green: 0.39, blue: 0.45)],
            startPoint: .top, endPoint: .bottom
        )
    }

    private var swashInk: Color {
        dark ? .white : Color(red: 0.2, green: 0.31, blue: 0.36)
    }

    var body: some View {
        face
            .foregroundStyle(fill)
            .shadow(color: dark ? .black.opacity(0.45) : .white.opacity(0.75), radius: 0, x: 0, y: 1.2)
            .shadow(color: .black.opacity(dark ? 0.32 : 0.12), radius: 9, x: 0, y: 4)
            .overlay {
                if let tyndall {
                    TimelineView(.animation(minimumInterval: nil, paused: !tyndall.running)) { context in
                        let _ = tyndall.field.step(context.date.timeIntervalSinceReferenceDate)
                        let light = tyndall.field.light(on: frame)
                        LinearGradient(stops: [
                            .init(color: .white.opacity(0), location: 0),
                            .init(color: .white.opacity(0.95 * light.amount), location: 0.5),
                            .init(color: .white.opacity(0), location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 64)
                        .offset(x: CGFloat(light.offset) * frame.width / 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .mask { face }
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                SLSwash()
                    .stroke(
                        LinearGradient(stops: [
                            .init(color: swashInk.opacity(0), location: 0),
                            .init(color: swashInk.opacity(0.8), location: 0.35),
                            .init(color: swashInk.opacity(0.25), location: 0.75),
                            .init(color: swashInk.opacity(0), location: 1)
                        ], startPoint: .leading, endPoint: .trailing),
                        style: StrokeStyle(lineWidth: 1.1, lineCap: .round)
                    )
                    .frame(height: 9)
                    .padding(.leading, 4)
                    .padding(.trailing, -22)
                    .offset(y: 8)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                Image(systemName: "sparkle")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(swashInk.opacity(0.85))
                    .offset(x: 11, y: 1)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in frame = value }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("SkyLine")
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SLSwash: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.25))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control1: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.maxY + rect.height * 0.3),
            control2: CGPoint(x: rect.minX + rect.width * 0.62, y: rect.minY - rect.height * 0.4)
        )
        return path
    }
}

struct SLHorizonBrandView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("sl.homeMotto") private var homeMotto = "云端常明"
    @ScaledMetric(relativeTo: .title2) private var scaledCapSize: CGFloat = 23
    @ScaledMetric(relativeTo: .caption) private var scaledMottoSize: CGFloat = 12
    @State private var breathing = false
    @State private var sweepProgress: CGFloat = 0

    var active: Bool = true
    var maxWidth: CGFloat = 226

    private let baseRulerWidth: CGFloat = 226
    private let rulerHeight: CGFloat = 0.75
    private let sweepBandWidth: CGFloat = 56

    private var capSize: CGFloat {
        min(max(scaledCapSize, 20), 28)
    }

    private var bodySize: CGFloat {
        capSize * (14.0 / 23.0)
    }

    private var mottoSize: CGFloat {
        min(max(scaledMottoSize, 11), 15)
    }

    private var rulerWidth: CGFloat {
        max(0, min(baseRulerWidth, maxWidth))
    }

    private var shouldAnimate: Bool {
        active && scenePhase == .active && !reduceMotion
    }

    private var brandInk: Color {
        scheme == .dark
            ? Color(red: 0.722, green: 0.831, blue: 0.847)
            : Color(red: 0.176, green: 0.278, blue: 0.294)
    }

    private var secondaryInk: Color {
        brandInk.opacity(scheme == .dark ? 0.78 : 0.72)
    }

    private var sweepHighlight: Color {
        scheme == .dark ? .white.opacity(0.88) : .white.opacity(0.95)
    }

    private var trimmedMotto: String {
        homeMotto.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("S")
                        .font(.custom("Georgia-BoldItalic", fixedSize: capSize))
                        .foregroundStyle(brandInk)
                    Text("ky")
                        .font(.system(size: bodySize, weight: .light))
                        .foregroundStyle(secondaryInk)
                    Text("L")
                        .font(.custom("Georgia-BoldItalic", fixedSize: capSize))
                        .foregroundStyle(brandInk)
                        .padding(.leading, 1)
                    Text("ine")
                        .font(.system(size: bodySize, weight: .light))
                        .foregroundStyle(secondaryInk)
                }
                .fixedSize(horizontal: true, vertical: false)

                Circle()
                    .fill(brandInk)
                    .frame(width: 6, height: 6)
                    .scaleEffect(shouldAnimate ? (breathing ? 1.16 : 0.84) : 1.0)
                    .opacity(shouldAnimate ? (breathing ? 1.0 : 0.42) : 0.84)
                    .shadow(color: brandInk.opacity(shouldAnimate ? (breathing ? 0.45 : 0.1) : 0.2), radius: 4, x: 0, y: 0)

                if !trimmedMotto.isEmpty {
                    Text(trimmedMotto)
                        .font(.system(size: mottoSize, weight: .medium))
                        .tracking(1.2)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .minimumScaleFactor(0.85)
                }
            }

            ZStack(alignment: .topLeading) {
                LinearGradient(
                    stops: [
                        .init(color: brandInk.opacity(scheme == .dark ? 0.56 : 0.44), location: 0.0),
                        .init(color: brandInk.opacity(scheme == .dark ? 0.26 : 0.18), location: 0.58),
                        .init(color: brandInk.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: rulerWidth, height: rulerHeight)

                Canvas { context, size in
                    for tick in 0...20 {
                        let x = size.width * CGFloat(tick) / 20
                        let height: CGFloat = tick.isMultiple(of: 5) ? 6 : 3
                        context.fill(Path(CGRect(x: x, y: 0, width: 0.75, height: height)),
                                     with: .color(brandInk.opacity(0.55)))
                    }
                }
                .frame(width: rulerWidth, height: 6)

                if shouldAnimate {
                    LinearGradient(
                        colors: [.clear, sweepHighlight, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: sweepBandWidth, height: rulerHeight)
                    .offset(x: -sweepBandWidth + sweepProgress * (rulerWidth + sweepBandWidth))
                }
            }
            .frame(width: rulerWidth, height: 6, alignment: .leading)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0.0),
                        .init(color: .white.opacity(0.75), location: 0.65),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: rulerWidth, height: 6)
            )
        }
        .frame(maxWidth: maxWidth, alignment: .leading)
        .id(shouldAnimate)
        .task(id: shouldAnimate) {
            breathing = false
            sweepProgress = 0
            guard shouldAnimate else { return }
            await Task.yield()
            guard !Task.isCancelled, shouldAnimate else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                breathing = true
            }
            withAnimation(.linear(duration: 4.4).repeatForever(autoreverses: false)) {
                sweepProgress = 1
            }
        }
        .accessibilityHidden(true)
    }
}
