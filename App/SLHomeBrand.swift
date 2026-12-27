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
