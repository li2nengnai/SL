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

/// A 131 × 34 optical grid. The oblique cuts echo the opening in the sky.
private struct SkylineWordmark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 131, rect.height / 34)
        return Self.outline.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                                       tx: rect.minX, ty: rect.midY - 16 * scale))
    }

    private static let outline: Path = {
        var path = Path()
        func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
        func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
        func curve(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: ax, y: ay), control2: CGPoint(x: bx, y: by))
        }

        // Sky
        move(19.2, 6.2)
        curve(17.9, 2.4, 14.4, 0.5, 9.8, 0.5)
        curve(4.7, 0.5, 0.9, 3.4, 0.9, 7.9)
        curve(0.9, 16.9, 15.9, 13.1, 15.9, 19.1)
        curve(15.9, 21.6, 13.5, 23, 10.2, 23)
        curve(6.8, 23, 4.4, 21.6, 3.5, 18.5)
        line(0, 20)
        curve(1.3, 24.4, 5.1, 26.5, 10.1, 26.5)
        curve(15.8, 26.5, 19.9, 23.6, 19.9, 18.9)
        curve(19.9, 9.4, 4.9, 13.1, 4.9, 7.6)
        curve(4.9, 5.3, 7.1, 4, 9.8, 4)
        curve(12.7, 4, 14.8, 5.1, 15.7, 7.7)
        path.closeSubpath()

        move(23.4, 1.6)
        line(27.2, 0)
        line(27.2, 15.1)
        line(34.6, 7.8)
        line(39.5, 7.8)
        line(31.6, 15.5)
        line(40.1, 26)
        line(35.2, 26)
        line(28.9, 18)
        line(27.2, 19.7)
        line(27.2, 26)
        line(23.4, 26)
        path.closeSubpath()

        move(40.9, 7.8)
        line(45.1, 7.8)
        line(50.8, 21.6)
        line(56.1, 7.8)
        line(60.2, 7.8)
        line(49.7, 33.3)
        line(45.6, 33.3)
        line(48.8, 26)
        path.closeSubpath()

        // Line
        move(63.2, 1)
        line(66.5, 1)
        line(66.5, 23)
        line(81.5, 23)
        line(80.2, 26)
        line(63.2, 26)
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: 84.2, y: 0.9, width: 3.8, height: 3.8))
        path.addRect(CGRect(x: 84.7, y: 7.8, width: 2.8, height: 18.2))

        move(92.5, 7.8)
        line(95.3, 7.8)
        line(95.3, 10.6)
        curve(96.6, 8.5, 98.7, 7.4, 101.8, 7.4)
        curve(106.2, 7.4, 109, 10.4, 109, 15.3)
        line(109, 26)
        line(106.1, 26)
        line(106.1, 15.5)
        curve(106.1, 12, 104.3, 10, 101.2, 10)
        curve(97.7, 10, 95.4, 12.5, 95.4, 16.4)
        line(95.4, 26)
        line(92.5, 26)
        path.closeSubpath()

        move(130.5, 17.9)
        line(115.5, 17.9)
        curve(115.9, 21.7, 118.5, 23.9, 122.1, 23.9)
        curve(124.8, 23.9, 126.6, 22.8, 127.9, 20.7)
        line(130.1, 22)
        curve(128.5, 24.9, 125.6, 26.4, 122, 26.4)
        curve(116.3, 26.4, 112.5, 22.5, 112.5, 16.9)
        curve(112.5, 11.4, 116.4, 7.4, 121.7, 7.4)
        curve(127.4, 7.4, 131, 11.6, 130.5, 17.9)
        path.closeSubpath()
        move(115.6, 15.5)
        line(127.6, 15.5)
        curve(127.2, 12.1, 125, 9.9, 121.7, 9.9)
        curve(118.5, 9.9, 116.2, 12.2, 115.6, 15.5)
        path.closeSubpath()
        return path
    }()
}

struct SLGlassTopBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.slTyndall) private var tyndall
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
    /// Glyph-only halo so labels stay crisp on any contrast setting.
    private var halo: Color { darkSky ? .black.opacity(0.38) : .white.opacity(0.6) }

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                SkylineWordmark()
                    .fill(darkSky ? Color(red: 0.94, green: 0.93, blue: 0.90) : skyInk,
                          style: FillStyle(eoFill: true))
                    .frame(maxWidth: 134)
                    .frame(height: 38)
                    .shadow(color: halo, radius: 1.4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("SkyLine")
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, 6)
                    .layoutPriority(1)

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
                    .shadow(color: halo, radius: 1.6, y: 0.5)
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
                            .foregroundStyle(connectionDotColor)
                            .shadow(color: connectionDotGlow, radius: 4)
                            .symbolEffect(.pulse, options: .repeating, isActive: connectionIsPulsing)
                            .accessibilityLabel(stage.connectionLabel)
                            .accessibilityIdentifier("home-connection")
                        Text(statusText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .foregroundStyle(ink)
                    .shadow(color: halo, radius: 1.6, y: 0.5)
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

    private var connectionDotColor: Color {
        if stage.isConnected { return Color.green }
        if stage.isConnecting { return Color.orange }
        return ink.opacity(0.8)
    }

    private var connectionDotGlow: Color {
        stage.isConnected ? Color.green.opacity(0.7) : Color.clear
    }

    private var connectionIsPulsing: Bool {
        tyndall?.running == true && !reduceMotion && (stage.isConnecting || stage.isConnected)
    }

    private func shortcut(_ title: String, _ symbol: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: min(23, iconSize), weight: .medium))
                .frame(width: 44, height: 48)
                .foregroundStyle(ink)
                .shadow(color: halo, radius: 1.6, y: 0.5)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Foreground ink for the home sky: light ink over a pressed-down sky, deep ink over morning mist.
struct SLSkyInk: Equatable {
    var light = true
    var halo: Color { light ? .black.opacity(0.42) : .white.opacity(0.55) }
}

private struct SLSkyInkKey: EnvironmentKey {
    static let defaultValue = SLSkyInk()
}

extension EnvironmentValues {
    var slSkyInk: SLSkyInk {
        get { self[SLSkyInkKey.self] }
        set { self[SLSkyInkKey.self] = newValue }
    }
}

/// Per-glyph "dissolve into light mist": old glyphs rise into mist while new glyphs condense.
@available(iOS 18.0, *)
private struct SLMistRenderer: TextRenderer, Animatable {
    var progress: Double
    var dissolving: Bool

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    // Room for the blur and drift outside the glyph bounds.
    var displayPadding: EdgeInsets { EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if !dissolving && progress >= 0.999 {
            for line in layout { context.draw(line) }
            return
        }
        if dissolving && progress >= 0.999 { return }
        var count = 0
        for line in layout { for run in line { count += run.count } }
        let total = Double(max(1, count))
        var index = 0
        for line in layout {
            for run in line {
                for slice in run {
                    let frac = Double(index) / total
                    var glyph = context
                    if dissolving {
                        let start = frac * 0.24
                        let local = min(1, max(0, (progress - start) / 0.38))
                        let t = local * local * (3 - 2 * local)
                        let opacity = 1 - t
                        if opacity > 0.005 {
                            glyph.opacity = opacity
                            if t > 0.001 { glyph.addFilter(.blur(radius: t * 6.5)) }
                            glyph.translateBy(x: 0, y: -t * 7.5)
                            glyph.draw(slice)
                        }
                    } else {
                        let start = 0.24 + frac * 0.30
                        let local = min(1, max(0, (progress - start) / 0.46))
                        let t = local * local * (3 - 2 * local)
                        if t > 0.005 {
                            glyph.opacity = t
                            if t < 0.999 { glyph.addFilter(.blur(radius: (1 - t) * 6)) }
                            glyph.translateBy(x: 0, y: (1 - t) * 5.5)
                            glyph.draw(slice)
                        }
                    }
                    index += 1
                }
            }
        }
    }
}

struct SLCloudVerse: View {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.slSkyInk) private var skyInk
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
    @State private var ghosts = [String?](repeating: nil, count: SLCloudVerse.vocabulary.count)
    @State private var reveal = Array(repeating: 1.0, count: SLCloudVerse.vocabulary.count)
    @State private var frames = Array(repeating: CGRect.zero, count: SLCloudVerse.vocabulary.count)
    @State private var lastChange = Array(repeating: 0.0, count: SLCloudVerse.vocabulary.count)
    @State private var warming: Int?
    @State private var nextSweep = 0.0

    private let glow = Color(red: 1, green: 0.93, blue: 0.78)

    var body: some View {
        TimelineView(.animation(minimumInterval: tyndall?.field.interval ?? 1.0 / 60,
                                paused: tyndall?.running != true)) { tick in
            let time = tick.date.timeIntervalSinceReferenceDate
            let running = tyndall?.running == true
            let _ = running ? tyndall?.field.step(time) : nil
            let amounts = frames.map { running ? (tyndall?.field.light(on: $0).amount ?? 0) : 0 }
            let focus = amounts.max() ?? 0
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 10) { word(0, amounts, focus, time); word(1, amounts, focus, time) }
                    .font(.custom("Palatino-Roman", fixedSize: 42))
                word(2, amounts, focus, time)
                    .font(.custom("Palatino-Italic", fixedSize: 48))
                HStack(spacing: 8) {
                    word(3, amounts, focus, time); word(4, amounts, focus, time); word(5, amounts, focus, time)
                }
                .font(.custom("Palatino-Roman", fixedSize: 34))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .buttonStyle(.plain)
            .shadow(color: skyInk.halo, radius: 1.8, y: 1)
        }
        .onChange(of: tyndall?.running) { _, running in
            if running != true {
                warming = nil
                for i in reveal.indices where reveal[i] < 1 || ghosts[i] != nil {
                    reveal[i] = 1
                    ghosts[i] = nil
                }
            }
        }
        .task(id: warming) {
            guard let index = warming else { return }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 260))
            guard !Task.isCancelled else { return }
            let choices = Self.vocabulary[index].filter { $0 != words[index] }
            guard let replacement = choices.randomElement() else { return }
            tyndall?.field.noteMorph(until: Date.timeIntervalSinceReferenceDate + 1.7)
            if #available(iOS 18.0, *), !reduceMotion {
                // Hand the old word to a ghost overlay, then let the new one condense while
                // the line re-flows on a spring, so neighbours glide instead of jumping.
                var quiet = Transaction()
                quiet.disablesAnimations = true
                withTransaction(quiet) {
                    ghosts[index] = words[index]
                    reveal[index] = 0
                }
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled else {
                    withTransaction(quiet) {
                        reveal[index] = 1
                        ghosts[index] = nil
                    }
                    return
                }
                withAnimation(.spring(duration: 1.3, bounce: 0.1)) {
                    words[index] = replacement
                    reveal[index] = 1
                    warming = nil
                } completion: {
                    if reveal[index] >= 1 { ghosts[index] = nil }
                }
            } else {
                withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 1.05)) {
                    words[index] = replacement
                    warming = nil
                }
            }
        }
    }

    @ViewBuilder
    private func face(_ index: Int) -> some View {
        if #available(iOS 18.0, *) {
            Text(words[index])
                .textRenderer(SLMistRenderer(progress: reveal[index], dissolving: false))
                .overlay(alignment: .leading) {
                    if let ghost = ghosts[index] {
                        Text(ghost)
                            .textRenderer(SLMistRenderer(progress: reveal[index], dissolving: true))
                            .fixedSize()
                            .allowsHitTesting(false)
                    }
                }
        } else {
            ZStack(alignment: .leading) {
                Text(words[index])
                    .id(words[index])
                    .transition(.blurReplace)
            }
        }
    }

    private func ink(_ exposure: Double) -> Color {
        skyInk.light
            ? Color(red: 0.91 + 0.05 * exposure, green: 0.90 + 0.05 * exposure, blue: 0.87 + 0.05 * exposure)
            : Color(red: 0.06 + 0.05 * exposure, green: 0.11 + 0.04 * exposure, blue: 0.15 + 0.02 * exposure)
    }

    private func word(_ index: Int, _ amounts: [Double], _ focus: Double, _ time: TimeInterval) -> some View {
        let id: String = "sky-word-\(index)"
        let aimed: Bool = tyndall?.running == true && tyndall?.field.target == id
        let amount: Double = amounts[index]
        let exposure: Double = warming == index ? 1.0 : amount
        // Lit words breathe softly; the rest of the verse falls slightly out of focus.
        let breath: Double = exposure * (0.9 + 0.1 * sin(time * 1.7 + Double(index)))
        let bloom: Double = aimed ? (tyndall?.field.bloom ?? 0) : 0
        let soft: CGFloat = reduceMotion ? 0 : CGFloat((1 - exposure) * 1.1 * focus)
        let glowOpacity: Double = 0.5 * breath + 0.3 * bloom
        let shadowRadius: CGFloat = 4 + 10 * CGFloat(breath) + 8 * CGFloat(bloom)
        let wordScale: CGFloat = 1 + 0.014 * CGFloat(breath)
        return Button {
            if let tyndall, tyndall.running {
                tyndall.field.attract(id)
            }
            illuminate(index, tapped: true)
        } label: {
            face(index)
                .tracking(0.24)
                .foregroundStyle(ink(exposure))
                .shadow(color: glow.opacity(glowOpacity), radius: shadowRadius)
                .scaleEffect(wordScale, anchor: .leading)
                .blur(radius: soft)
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
    @Environment(\.slSkyInk) private var skyInk
    @Environment(\.slTyndall) private var tyndall
    @AppStorage("sl.homeMotto") private var homeMotto = "云端常明"
    @ScaledMetric(relativeTo: .title2) private var scaledCapSize: CGFloat = 23
    @ScaledMetric(relativeTo: .caption) private var scaledMottoSize: CGFloat = 12
    @State private var rulerFrame: CGRect = .zero
    var maxWidth: CGFloat = 226

    private let baseRulerWidth: CGFloat = 226
    private let rulerHeight: CGFloat = 0.75
    private let litInk = Color(red: 1, green: 0.95, blue: 0.82)

    private var capSize: CGFloat {
        min(max(scaledCapSize, 20), 28)
    }

    private var mottoSize: CGFloat {
        min(max(scaledMottoSize, 11), 15)
    }

    private var rulerWidth: CGFloat {
        max(0, min(baseRulerWidth, maxWidth))
    }

    private var brandInk: Color {
        skyInk.light
            ? Color(red: 0.89, green: 0.88, blue: 0.84)
            : Color(red: 0.15, green: 0.17, blue: 0.18)
    }

    private var secondaryInk: Color {
        brandInk.opacity(skyInk.light ? 0.78 : 0.72)
    }

    private var trimmedMotto: String {
        homeMotto.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text("SkyLine")
                    .font(.custom("Palatino-Roman", fixedSize: capSize * 0.82))
                    .tracking(0.25)
                    .foregroundStyle(brandInk)
                    .fixedSize(horizontal: true, vertical: false)

                Circle().fill(secondaryInk).frame(width: 4, height: 4)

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
                        .init(color: brandInk.opacity(skyInk.light ? 0.56 : 0.44), location: 0.0),
                        .init(color: brandInk.opacity(skyInk.light ? 0.26 : 0.18), location: 0.58),
                        .init(color: brandInk.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: rulerWidth, height: rulerHeight)

                TimelineView(.animation(minimumInterval: tyndall?.field.interval ?? 1.0 / 60,
                                        paused: tyndall?.running != true)) { tick in
                    let running = tyndall?.running == true
                    let _ = running ? tyndall?.field.step(tick.date.timeIntervalSinceReferenceDate) : nil
                    ticks(running ? tyndall?.field.focus : nil)
                }
                .frame(width: rulerWidth, height: 9)
            }
            .frame(width: rulerWidth, height: 9, alignment: .leading)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
                rulerFrame = value
            }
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
                .frame(width: rulerWidth, height: 9)
            )
        }
        .frame(maxWidth: maxWidth, alignment: .leading)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
            tyndall?.field.register("motto", frame: value)
        }
        .onDisappear { tyndall?.field.register("motto", frame: nil) }
        .accessibilityHidden(true)
    }

    /// Ticks light up one after another as the beam passes over the ruler.
    private func ticks(_ focus: CGPoint?) -> some View {
        Canvas { context, size in
            drawTicks(context: &context, size: size, focus: focus)
        }
    }

    private func drawTicks(context: inout GraphicsContext, size: CGSize, focus: CGPoint?) {
        var near: CGFloat = 0
        if let focus, rulerFrame.width > 0 {
            let k: CGFloat = (focus.y - rulerFrame.midY) / 90
            near = exp(-k * k)
        }
        let tickDivisor: CGFloat = 20
        for tick in 0...20 {
            let x: CGFloat = size.width * CGFloat(tick) / tickDivisor
            var lit: CGFloat = 0
            if let focus, near > 0.01 {
                let k: CGFloat = (rulerFrame.minX + x - focus.x) / 26
                lit = near * exp(-k * k)
            }
            drawTick(context: &context, x: x, lit: lit, tick: tick)
        }
    }

    private func drawTick(context: inout GraphicsContext, x: CGFloat, lit: CGFloat, tick: Int) {
        let baseHeight: CGFloat = tick.isMultiple(of: 5) ? 6 : 3
        let height: CGFloat = baseHeight + 2.5 * lit
        let width: CGFloat = 0.75 + 0.45 * lit
        let litValue: Double = Double(lit)
        let fillColor: Color = lit > 0.02 ? litInk.opacity(0.55 + 0.45 * litValue) : brandInk.opacity(0.55)
        let tickPath = Path(CGRect(x: x, y: 0, width: width, height: height))
        context.fill(tickPath, with: .color(fillColor))
        if lit > 0.05 {
            let dotRect = CGRect(x: x - 3, y: height - 3, width: 6.75, height: 6)
            let dotPath = Path(ellipseIn: dotRect)
            let dotColors: [Color] = [litInk.opacity(0.5 * litValue), .clear]
            let dotGradient = Gradient(colors: dotColors)
            let dotCenter = CGPoint(x: x + 0.4, y: height)
            context.fill(dotPath, with: .radialGradient(dotGradient, center: dotCenter, startRadius: 0, endRadius: 3.4))
        }
    }
}
