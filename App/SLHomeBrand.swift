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

private struct SkylineSignature: View {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.slSkyInk) private var skyInk
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var frame: CGRect = .zero

    private var live: Bool { tyndall?.running == true && !reduceMotion }
    private var ink: Color {
        skyInk.light ? Color(red: 0.94, green: 0.93, blue: 0.90) : Color(red: 0.075, green: 0.115, blue: 0.14)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: tyndall?.field.interval ?? 1.0 / 60, paused: !live)) { tick in
            signature(at: tick.date.timeIntervalSinceReferenceDate)
        }
        .onAppear {
            if let field = tyndall?.field, field.signatureStart == nil {
                field.signatureStart = reduceMotion ? 0 : Date.timeIntervalSinceReferenceDate
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
            frame = value
            tyndall?.field.register("signature", frame: value)
        }
        .onDisappear { tyndall?.field.register("signature", frame: nil) }
        .accessibilityHidden(true)
    }

    private func signature(at time: TimeInterval) -> some View {
        let field: SLTyndallField? = reduceMotion ? nil : tyndall?.field
        if live { field?.step(time) }
        let start: TimeInterval = field?.signatureStart ?? time
        let t: Double = live ? min(1, max(0, (time - start) / 0.82)) : 1
        let progress: CGFloat = CGFloat(t * (1.6 - 0.6 * t))
        let beam: Double = live ? (field?.light(on: frame).amount ?? 0) : 0
        // The button opens Spaces immediately, pausing the clock during the foreground fade.
        let press: Double = field?.target == "signature" ? (field?.flash ?? 0) : 0
        let light: Double = beam + (1 - beam) * press
        let phase: Double = reduceMotion ? 0 : time.truncatingRemainder(dividingBy: 28) / 28
        let color: Color = ink
        return Canvas { context, size in
            Self.draw(in: &context, size: size, progress: progress, ink: color)
        }
        .colorEffect(mist(phase: phase, light: light), isEnabled: !reduceTransparency && !frame.isEmpty)
    }

    private func mist(phase: Double, light: Double) -> Shader {
        let opacity: Double = contrast == .increased ? 0.45 : 1
        return ShaderLibrary.slSignatureMist(
            .float2(frame.width, frame.height), .float(phase), .float(light),
            .float(skyInk.light ? 1.0 : 0.0), .float(opacity)
        )
    }

    private static func draw(in context: inout GraphicsContext, size: CGSize, progress: CGFloat, ink: Color) {
        let scale: CGFloat = min(size.width / 240, size.height / 106)
        let dy: CGFloat = (size.height - 106 * scale) * 0.5
        context.translateBy(x: 0, y: dy)
        context.scaleBy(x: scale * nib, y: scale)
        let mark: Path = progress < 1 ? strokes.trimmedPath(from: 0, to: progress) : strokes
        let pen = StrokeStyle(lineWidth: 2.12, lineCap: .round, lineJoin: .round)
        context.stroke(mark, with: .color(ink), style: pen)
    }

    // The nib is wider across downstrokes. Compress before stroking and restore at draw time.
    private static let nib: CGFloat = 1.42
    private static let strokes: Path = {
        var path = Path()
        func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
        func curve(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            let first = CGPoint(x: ax, y: ay)
            let second = CGPoint(x: bx, y: by)
            path.addCurve(to: CGPoint(x: x, y: y), control1: first, control2: second)
        }

        // Sky
        move(47, 24)
        curve(57, 13, 57, 2, 45, 4)
        curve(31, 5, 8, 19, 9, 29)
        curve(10, 38, 41, 45, 40, 60)
        curve(39, 70, 21, 79, 9, 79)
        curve(-8, 79, 19, 54, 59, 44)

        move(73, 9)
        curve(66, 23, 57, 46, 52, 63)
        curve(55, 51, 68, 35, 76, 36)
        curve(82, 37, 72, 47, 61, 49)
        curve(65, 63, 79, 60, 91, 41)
        curve(85, 51, 82, 63, 92, 58)
        curve(99, 54, 104, 45, 108, 40)
        curve(103, 61, 93, 98, 77, 101)
        curve(65, 102, 77, 76, 99, 63)
        curve(111, 56, 121, 49, 128, 41)

        // Line
        move(144, 5)
        curve(136, 22, 124, 51, 116, 74)
        curve(124, 72, 149, 65, 161, 68)

        move(157, 39)
        curve(148, 54, 147, 66, 161, 56)
        curve(166, 52, 172, 46, 177, 40)
        curve(175, 45, 171, 53, 170, 59)
        curve(176, 50, 185, 40, 189, 41)
        curve(196, 43, 183, 61, 197, 56)
        curve(207, 52, 220, 45, 217, 39)
        curve(214, 34, 201, 48, 204, 55)
        curve(207, 64, 225, 55, 234, 46)

        move(160, 32)
        curve(160, 31, 161, 30, 161, 30)
        return path.applying(CGAffineTransform(scaleX: 1 / nib, y: 1))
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
        HStack(spacing: 8) {
            spaceButton
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 4) {
                shortcuts
                statusButton
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
    }

    private var spaceButton: some View {
        Button(action: onSpaceTap) {
            VStack(alignment: .trailing, spacing: 0) {
                SkylineSignature().frame(height: 62)
                ViewThatFits(in: .horizontal) {
                    spaceLabel.fixedSize().padding(.leading, 64).offset(y: -13)
                    spaceLabel
                }
            }
            .frame(maxWidth: 138)
            .frame(height: 96, alignment: .top)
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress(fade: false))
        .layoutPriority(1)
        .accessibilityIdentifier("spaces")
        .accessibilityLabel("SkyLine · " + spaceName)
        .accessibilityValue(stage.connectionLabel)
        .accessibilityHint("切换或新建空间")
        .accessibilityAddTraits(.isHeader)
    }

    private var spaceLabel: some View {
        HStack(spacing: 5) {
            Circle().frame(width: 2.5, height: 2.5)
            Text(spaceName)
                .font(.footnote.weight(.medium))
                .tracking(0.45)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .medium))
        }
        .foregroundStyle(skyInk.opacity(0.88))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.trailing, 7)
        .frame(height: 24)
    }

    private var shortcuts: some View {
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

    private var statusButton: some View {
        Button(action: onRemoteTap) {
            HStack(spacing: 6) {
                connectionDot
                Text(statusText)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .foregroundStyle(ink)
            .shadow(color: halo, radius: 1.6, y: 0.5)
            .slLightCatch("status-pill", in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityIdentifier("home-status")
        .accessibilityLabel("远程电脑")
        .accessibilityValue(stage.connectionLabel)
    }

    private var connectionDot: some View {
        Image(systemName: "circle.fill")
            .font(.system(size: 6))
            .foregroundStyle(connectionDotColor)
            .shadow(color: connectionDotGlow, radius: 4)
            .symbolEffect(.pulse, options: .repeating, isActive: connectionIsPulsing)
            .accessibilityLabel(stage.connectionLabel)
            .accessibilityIdentifier("home-connection")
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

struct SLVerseFrames: PreferenceKey {
    static let defaultValue: [CGRect] = []

    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) {
        let frames = nextValue()
        if !frames.isEmpty { value = frames }
    }
}

private struct SLVerseLock {
    private(set) var active: Int?
    private var availableAt: TimeInterval = 0
    private var lastChange: [Int: TimeInterval] = [:]

    func ready(at time: TimeInterval) -> Bool {
        active == nil && time >= availableAt
    }

    mutating func begin(_ index: Int, at time: TimeInterval, manual: Bool) {
        guard ready(at: time) else { return }
        if !manual, let last = lastChange[index], time - last < 8 { return }
        active = index
        lastChange[index] = time
    }

    mutating func finish(at time: TimeInterval) {
        active = nil
        availableAt = time + 0.35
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
    @State private var change = SLVerseLock()
    @State private var ghost: String?
    @State private var reveal = 1.0
    @State private var frames = Array(repeating: CGRect.zero, count: SLCloudVerse.vocabulary.count)

    private let glow = Color(red: 1, green: 0.93, blue: 0.78)

    var body: some View {
        TimelineView(.animation(minimumInterval: tyndall?.field.interval ?? 1.0 / 60,
                                paused: tyndall?.running != true)) { tick in
            verse(at: tick.date.timeIntervalSinceReferenceDate)
        }
        .preference(key: SLVerseFrames.self, value: frames)
        .onChange(of: tyndall?.running) { _, running in
            if running != true, let index = change.active { finish(index) }
        }
        .task(id: change.active) {
            if let index = change.active { await replace(index) }
        }
    }

    private func verse(at time: TimeInterval) -> some View {
        let field: SLTyndallField? = tyndall?.running == true ? tyndall?.field : nil
        field?.step(time)
        let candidate: Int? = change.ready(at: time) ? field?.settledWord : nil
        return lines(field, at: time)
            .onChange(of: candidate) { _, index in
                if let index, let field {
                    change.begin(index, at: time, manual: field.manuallyAimed)
                }
            }
    }

    private func lines(_ field: SLTyndallField?, at time: TimeInterval) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                word(0, field: field, at: time)
                word(1, field: field, at: time)
            }
            .font(.custom("Palatino-Roman", fixedSize: 42))
            word(2, field: field, at: time)
                .font(.custom("Palatino-Italic", fixedSize: 48))
            HStack(spacing: 8) {
                word(3, field: field, at: time)
                word(4, field: field, at: time)
                word(5, field: field, at: time)
            }
            .font(.custom("Palatino-Roman", fixedSize: 34))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.78)
        .buttonStyle(.plain)
        .shadow(color: skyInk.halo, radius: 1.8, y: 1)
    }

    @MainActor
    private func replace(_ index: Int) async {
        let choices = Self.vocabulary[index].filter { $0 != words[index] }
        guard let replacement = choices.randomElement() else { return finish(index) }
        tyndall?.field.noteMorph(until: Date.timeIntervalSinceReferenceDate + 1.7)
        if #available(iOS 18.0, *), !reduceMotion {
            var quiet = Transaction()
            quiet.disablesAnimations = true
            withTransaction(quiet) {
                ghost = words[index]
                reveal = 0
            }
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 1.3, bounce: 0.1), completionCriteria: .removed) {
                words[index] = replacement
                reveal = 1
            } completion: {
                finish(index)
            }
        } else {
            withAnimation(.easeInOut(duration: reduceMotion ? 0.2 : 1.05), completionCriteria: .removed) {
                words[index] = replacement
            } completion: {
                finish(index)
            }
        }
    }

    private func finish(_ index: Int) {
        guard change.active == index else { return }
        ghost = nil
        reveal = 1
        change.finish(at: Date.timeIntervalSinceReferenceDate)
    }

    @ViewBuilder
    private func face(_ index: Int) -> some View {
        if #available(iOS 18.0, *) {
            let progress: Double = change.active == index ? reveal : 1
            Text(words[index])
                .textRenderer(SLMistRenderer(progress: progress, dissolving: false))
                .overlay(alignment: .leading) {
                    if change.active == index, let ghost {
                        Text(ghost)
                            .textRenderer(SLMistRenderer(progress: progress, dissolving: true))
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

    private func word(_ index: Int, field: SLTyndallField?, at time: TimeInterval) -> some View {
        let id = "sky-word-\(index)"
        return Button {
            if let field {
                field.attract(id, frame: frames[index], at: Date.timeIntervalSinceReferenceDate)
            } else {
                change.begin(index, at: Date.timeIntervalSinceReferenceDate, manual: true)
            }
        } label: {
            wordLabel(index, field: field, at: time)
        }
        .accessibilityIdentifier(id)
        .accessibilityHint("让光照向这个词并换词")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
            frames[index] = value
        }
    }

    private func wordLabel(_ index: Int, field: SLTyndallField?, at time: TimeInterval) -> some View {
        let aimed: Bool = field?.focusedWord == index && (change.active == nil || change.active == index)
        let amount: Double = field?.light(on: frames[index]).amount ?? 0
        let weight: Double = aimed ? (field?.wordLight ?? 0) : 0
        let exposure: Double = amount * (0.06 + 0.94 * weight)
        let breath: Double = weight * amount * (0.9 + 0.1 * sin(time * 1.7 + Double(index)))
        let bloom: Double = weight * (field?.bloom ?? 0)
        let glowOpacity: Double = 0.26 * breath + 0.16 * bloom
        let shadowRadius: CGFloat = 4 + 10 * CGFloat(breath) + 8 * CGFloat(bloom)
        let wordScale: CGFloat = 1 + 0.014 * CGFloat(breath)
        return face(index)
            .tracking(0.24)
            .foregroundStyle(ink(exposure))
            .shadow(color: glow.opacity(glowOpacity), radius: shadowRadius)
            .scaleEffect(wordScale)
            .padding(.vertical, 1)
            .contentShape(Rectangle())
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
        let tickPath = Path(CGRect(x: x, y: 0, width: width, height: height))
        context.fill(tickPath, with: .color(brandInk.opacity(0.55)))
        if lit > 0.005 {
            context.fill(tickPath, with: .color(litInk.opacity(litValue)))
            let dotRect = CGRect(x: x - 3, y: height - 3, width: 6.75, height: 6)
            let dotPath = Path(ellipseIn: dotRect)
            let dotColors: [Color] = [litInk.opacity(0.5 * litValue), .clear]
            let dotGradient = Gradient(colors: dotColors)
            let dotCenter = CGPoint(x: x + 0.4, y: height)
            context.fill(dotPath, with: .radialGradient(dotGradient, center: dotCenter, startRadius: 0, endRadius: 3.4))
        }
    }
}
