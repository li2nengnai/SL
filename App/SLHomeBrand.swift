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

struct SLTopFloatingIsland: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let spaceName: String
    let isMakeActive: Bool
    let stage: RemoteStage
    let onStudio: () -> Void
    let onSpaces: () -> Void
    let onMake: () -> Void
    let onRemote: () -> Void
    let onOptions: () -> Void
    let onRecent: () -> Void
    let onEdit: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            SLGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    HStack(spacing: 7) {
                        Text("SL").font(.custom("Georgia-BoldItalic", size: 27))
                        Image(systemName: "circle.fill")
                            .font(.system(size: 6))
                            .foregroundStyle(stage.isConnected ? Color.green : stage.isConnecting ? Color.orange : Color.secondary)
                            .symbolEffect(.pulse, options: .repeating,
                                          isActive: stage.isConnected && !reduceMotion && scenePhase == .active)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("SL · " + stage.connectionLabel)
                    .accessibilityIdentifier("home-connection")
                    Spacer(minLength: 0)
                    HStack(spacing: 0) {
                        Button(action: onStudio) {
                            Text("工作室").frame(minWidth: 68, minHeight: 44).contentShape(Rectangle())
                        }
                            .accessibilityIdentifier("quick-studio")
                        Divider().frame(height: 16)
                        Button(action: onRemote) {
                            Text("远程").frame(minWidth: 56, minHeight: 44).contentShape(Rectangle())
                        }
                            .accessibilityIdentifier("quick-remote")
                    }
                    .font(.subheadline.weight(.medium))
                    .slGlass(in: Capsule(), style: .home, interactive: true)
                    Button(action: onOptions) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 17, weight: .medium))
                            .frame(width: 44, height: 44)
                            .slGlass(in: Circle(), style: .home, interactive: true)
                    }
                    .accessibilityLabel("空间设置")
                    .accessibilityIdentifier("options")
                    .contextMenu {
                        Button("最近打开", systemImage: "clock.arrow.circlepath", action: onRecent)
                        Button("布置桌面", systemImage: "rectangle.3.group", action: onEdit)
                    }
                }
            }
            HStack {
                Button(action: onSpaces) {
                    HStack(spacing: 6) {
                        Text(spaceName).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("spaces")
                .accessibilityHint("切换或新建空间")
                Spacer()
                Button(action: onMake) {
                    Label("创作", systemImage: "plus")
                        .fontWeight(isMakeActive ? .semibold : .regular)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityIdentifier("quick-make")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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

            ZStack(alignment: .leading) {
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
            .frame(width: rulerWidth, height: rulerHeight, alignment: .leading)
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
                .frame(width: rulerWidth, height: rulerHeight)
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
