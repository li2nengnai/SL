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
    let darkSky: Bool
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

    // The home controls inherit a forced dark appearance even over the daytime film.
    private var skyInk: Color { darkSky ? .white : Color(red: 0.055, green: 0.115, blue: 0.16) }
    private var ink: Color { reduceTransparency ? .white : skyInk }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Text("SkyLine")
                    .font(.custom("Baskerville-SemiBold", fixedSize: 35))
                    .tracking(-0.55)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(skyInk)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, 6)

                Spacer(minLength: 0)

                HStack(spacing: 0) {
                    shortcut("SL 工作室", "sparkles", "quick-studio", onStudioTap)
                    shortcut("远程电脑", "desktopcomputer", "quick-remote", onRemoteTap)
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
                .slLightCatch("top-shortcuts", in: Capsule())
            }

            HStack(spacing: 8) {
                Button(action: onSpaceTap) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.on.square")
                            .font(.system(size: 12, weight: .semibold))
                        Text(spaceName)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .foregroundStyle(ink)
                    .contentShape(Capsule())
                }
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
                            .foregroundStyle(stage.isConnected ? Color.green : stage.isConnecting ? .orange : ink.opacity(0.8))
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
                    .foregroundStyle(ink)
                    .contentShape(Capsule())
                }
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
                .symbolRenderingMode(.monochrome)
                .font(.system(size: min(23, iconSize), weight: .medium))
                .frame(width: 44, height: 48)
                .foregroundStyle(ink)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

struct SLCloudVerse: View {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let vocabulary = [
        ["The", "Pale", "Soft", "Still", "Warm"],
        ["light", "dawn", "mist", "rain", "dusk"],
        ["drifts,", "lingers,", "settles,", "unfolds,", "returns,"],
        ["while", "when", "as"],
        ["you", "we", "birds", "stars"],
        ["dream.", "rest.", "sleep.", "wake.", "wait."]
    ]

    @State private var words = SLCloudVerse.vocabulary.map { $0[0] }
    @State private var frames = Array(repeating: CGRect.zero, count: SLCloudVerse.vocabulary.count)
    @State private var lastChange = Array(repeating: 0.0, count: SLCloudVerse.vocabulary.count)
    @State private var warming: Int?
    @State private var nextSweep = 0.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: tyndall?.running != true)) { tick in
            let _ = tyndall?.field.step(tick.date.timeIntervalSinceReferenceDate)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 9) { word(0); word(1) }
                    .font(.custom("Baskerville", fixedSize: 43))
                word(2)
                    .font(.custom("Baskerville-Italic", fixedSize: 52))
                HStack(spacing: 8) { word(3); word(4); word(5) }
                    .font(.custom("Baskerville", fixedSize: 35))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .buttonStyle(.plain)
            .shadow(color: .black.opacity(0.55), radius: 3, y: 1.5)
        }
        .task(id: warming) {
            guard let index = warming else { return }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 560))
            guard !Task.isCancelled else { return }
            let choices = Self.vocabulary[index].filter { $0 != words[index] }
            guard let replacement = choices.randomElement() else { return }
            withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 1.05)) {
                words[index] = replacement
                warming = nil
            }
        }
    }

    private func word(_ index: Int) -> some View {
        let id = "sky-word-\(index)"
        let aimed = tyndall?.running == true && tyndall?.field.target == id
        let amount = tyndall?.running == true ? (tyndall?.field.light(on: frames[index]).amount ?? 0) : 0
        let glow = warming == index ? 1.0 : amount
        return Button {
            if let tyndall, tyndall.running {
                tyndall.field.attract(id)
            }
            illuminate(index, tapped: true)
        } label: {
            ZStack(alignment: .leading) {
                Text(words[index])
                    .id(words[index])
                    .transition(.blurReplace)
            }
            .foregroundStyle(Color.white.opacity(0.9 + 0.1 * glow))
            .shadow(color: .black.opacity(0.52 * glow), radius: 1.6, y: 1)
            .shadow(color: Color(red: 1, green: 0.89, blue: 0.59).opacity(0.94 * glow), radius: 8)
            .scaleEffect(reduceMotion ? 1 : 1 + 0.035 * glow)
            .offset(y: reduceMotion ? 0 : -1.8 * glow)
            .padding(.vertical, 1)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(id)
        .accessibilityHint("让光照向这个词并换词")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
            frames[index] = value
            tyndall?.field.register(id, frame: value)
        }
        .onDisappear { tyndall?.field.register(id, frame: nil) }
        .onChange(of: aimed && amount > 0.68) { _, lit in
            if lit { illuminate(index, tapped: false) }
            else if warming == index && tyndall?.field.target != id { warming = nil }
        }
    }

    private func illuminate(_ index: Int, tapped: Bool) {
        let now = Date.timeIntervalSinceReferenceDate
        guard tapped || (now >= nextSweep && now - lastChange[index] >= 8) else { return }
        lastChange[index] = now
        nextSweep = now + 1.5
        withAnimation(.easeOut(duration: 0.34)) { warming = index }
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
