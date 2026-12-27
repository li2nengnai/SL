import SwiftUI
import UIKit

/// Shared light field for the home Tyndall beam. Deliberately not observable: every consumer
/// reads it inside its own TimelineView, so the moving beam never invalidates the home layout.
/// All coordinates are global points (the beam layer ignores safe areas and starts at the screen origin).
final class SLTyndallField {
    struct Light {
        var amount: Double
        var toSun: CGVector
        var offset: Double
    }

    private var canvas: CGSize = .zero
    private var anchors: [String: CGRect] = [:]
    private(set) var focus: CGPoint = .zero
    private(set) var target = "sky-word-1"
    private var lastStep: TimeInterval = 0
    private var nextCruise: TimeInterval = 0
    private var heldUntil: TimeInterval = 0
    private var cruiseIndex = 0
    private var landingX: CGFloat = 0.8
    private var shortcutX: CGFloat = 0.5
    private(set) var flash = 0.0

    var sun: CGPoint { CGPoint(x: canvas.width * 0.68, y: canvas.height * 0.045) }

    func resize(_ size: CGSize) {
        if canvas == .zero { focus = CGPoint(x: size.width * 0.33, y: size.height * 0.65) }
        canvas = size
    }

    func register(_ id: String, frame: CGRect?) {
        anchors[id] = frame?.isEmpty == false ? frame : nil
    }

    func steer(to point: CGPoint) {
        // Use distance to the outlines so even a short word between two long ones is easy to pick.
        func distance(_ rect: CGRect) -> CGFloat {
            let dx = max(0, abs(point.x - rect.midX) - rect.width / 2)
            let dy = max(0, abs(point.y - rect.midY) - rect.height / 2)
            return dx * dx + dy * dy
        }
        guard let nearest = anchors.min(by: { distance($0.value) < distance($1.value) }) else { return }
        if target != nearest.key || heldUntil != .infinity { flash = 1 }
        target = nearest.key
        heldUntil = .infinity
        let x = (point.x - nearest.value.minX) / nearest.value.width
        if target == "main-action" { landingX = min(0.88, max(0.12, x)) }
        if target == "top-shortcuts" { shortcutX = (min(2, max(0, floor(x * 3))) + 0.5) / 3 }
    }

    func release() {
        heldUntil = lastStep + 3.5
        nextCruise = heldUntil
    }

    func attract(_ id: String) {
        target = id
        flash = 1
        release()
    }

    func step(_ time: TimeInterval) {
        guard canvas.width > 0, canvas.height > 0 else { return }
        let dt = min(0.05, time - lastStep)
        guard dt > 0.0005 else { return }
        lastStep = time
        let manual = time < heldUntil
        if nextCruise == 0 { nextCruise = time + 4.6 }
        if !manual && (time >= nextCruise || anchors[target] == nil) { pickCruise(time) }
        guard let frame = anchors[target] else { return }

        // Follow the live glyph bounds even as a replacement changes the line's layout.
        var aim = CGPoint(x: frame.midX, y: frame.midY)
        if target == "main-action" {
            aim = CGPoint(x: frame.minX + landingX * frame.width, y: frame.minY - 4)
        } else if target == "top-shortcuts" {
            aim.x = frame.minX + shortcutX * frame.width
        }
        let blend: CGFloat = 1 - exp(-dt * (manual ? 13 : 2.65))
        // Sweep about the fixed cloud opening, changing throw and angle independently.
        let origin = sun
        let dx = focus.x - origin.x, dy = focus.y - origin.y
        let ax = aim.x - origin.x, ay = aim.y - origin.y
        let angle = atan2(dx, dy)
        let turn = atan2(ax, ay) - angle
        let bearing = angle + atan2(sin(turn), cos(turn)) * blend
        let distance = hypot(dx, dy) * (1 - blend) + hypot(ax, ay) * blend
        focus = CGPoint(x: origin.x + sin(bearing) * distance, y: origin.y + cos(bearing) * distance)
        flash *= exp(-dt * 2.2)
    }

    private func pickCruise(_ time: TimeInterval) {
        guard let first = anchors.keys.first else { return }
        let words = anchors.keys.filter { $0.hasPrefix("sky-word-") && $0 != target }
        let route = ["main-action", "library", "main-action", "space-pill", "main-action", "status-pill", "top-shortcuts"]
        if !target.hasPrefix("sky-word-"), let word = words.randomElement() {
            target = word
        } else {
            let stop = route[cruiseIndex % route.count]
            cruiseIndex += 1
            if stop == "main-action" { landingX = landingX > 0.5 ? 0.18 : 0.77 }
            target = anchors[stop] == nil ? (words.randomElement() ?? first) : stop
        }
        nextCruise = time + Double.random(in: 4.6...6.2)
    }

    func light(on frame: CGRect, glass: Bool = false) -> Light {
        guard frame.width > 0, canvas.width > 0 else {
            return Light(amount: 0, toSun: CGVector(dx: 0, dy: -1), offset: 0)
        }
        let delta = focus.x - frame.midX
        let dx = glass ? max(0, abs(delta) - frame.width * 0.46) / 48 : delta / min(48, frame.width / 2 + 10)
        let dy = (focus.y - frame.midY) / (glass ? 44 : 32)
        let falloff = max(0, 1 - dx * dx - dy * dy)
        let source = sun
        let length = max(1, hypot(source.x - focus.x, source.y - focus.y))
        return Light(amount: Double(falloff * falloff),
                     toSun: CGVector(dx: (source.x - focus.x) / length, dy: (source.y - focus.y) / length),
                     offset: Double(min(1, max(-1, delta * 2 / frame.width))))
    }

    #if DEBUG && targetEnvironment(simulator)
    static func checkLight() {
        let field = SLTyndallField()
        field.resize(CGSize(width: 393, height: 852))
        let origin = field.sun
        let word = CGRect(x: 24, y: 590, width: 52, height: 32)
        let next = word.offsetBy(dx: 60, dy: 0)
        let button = CGRect(x: 21, y: 752, width: 285, height: 54)
        field.register("sky-word-0", frame: word)
        field.register("sky-word-1", frame: next)
        field.register("main-action", frame: button)
        for tick in 1...120 { field.step(Double(tick) / 60) }
        precondition(field.light(on: next).amount > 0.95 && field.light(on: word).amount == 0)
        field.attract("sky-word-0")
        for tick in 121...160 { field.step(Double(tick) / 60) }
        precondition(field.light(on: word).amount > 0.95 && field.light(on: next).amount == 0)
        field.steer(to: CGPoint(x: button.maxX - 52, y: button.minY))
        for tick in 161...210 { field.step(Double(tick) / 60) }
        precondition(abs(field.focus.x - button.maxX + 52) < 1 && abs(field.focus.y - button.minY + 4) < 1)
        let shortcuts = CGRect(x: 235, y: 70, width: 141, height: 48)
        field.register("top-shortcuts", frame: shortcuts)
        field.steer(to: CGPoint(x: 360, y: 90))
        for tick in 211...270 { field.step(Double(tick) / 60) }
        precondition(field.light(on: shortcuts, glass: true).offset > 0.6)
        precondition(field.sun == origin)
    }
    #endif
}

struct SLTyndallContext {
    let field: SLTyndallField
    let running: Bool
}

private struct SLTyndallKey: EnvironmentKey {
    static let defaultValue: SLTyndallContext? = nil
}

extension EnvironmentValues {
    var slTyndall: SLTyndallContext? {
        get { self[SLTyndallKey.self] }
        set { self[SLTyndallKey.self] = newValue }
    }
}

/// Cloud-gap spotlight and dusk grade drawn between the cloud film and the home foreground.
struct SLTyndallLayer: View {
    @Environment(\.colorScheme) private var scheme
    let field: SLTyndallField
    let running: Bool
    let steering: Bool

    var body: some View {
        GeometryReader { geo in
            if running && geo.size.width > 0 && geo.size.height > 0 {
                TimelineView(.animation(minimumInterval: steering ? 1.0 / 60 : 1.0 / 30)) { context in
                    let time = context.date.timeIntervalSinceReferenceDate
                    let _ = field.resize(geo.size)
                    let _ = field.step(time)
                    beam(time: time, size: geo.size)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func beam(time: TimeInterval, size: CGSize) -> some View {
        let dark = scheme == .dark
        let warm = Color(red: 1.0, green: 0.975, blue: 0.91)
        let shade = dark ? Color(red: 0.01, green: 0.016, blue: 0.02) : Color(red: 0.08, green: 0.11, blue: 0.13)
        let sun = field.sun
        let focus = field.focus
        return Rectangle()
            .fill(.black.opacity(0.005))
            .colorEffect(ShaderLibrary.slTyndallBeam(
                .float2(size.width, size.height),
                .float(time.truncatingRemainder(dividingBy: 10_000)),
                .float2(sun.x, sun.y),
                .float2(focus.x, focus.y),
                .float((dark ? 0.93 : 1.08) * (1 + 0.18 * field.flash)),
                .color(warm),
                .color(shade),
                .float(dark ? 1.2 : 1.65),
                .float(dark ? 0.45 : 1.0)
            ))
    }
}

struct SLMeadowAction: ViewModifier {
    @Environment(\.slTyndall) private var tyndall
    @State private var frame: CGRect = .zero
    let editing: Bool

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .background {
                Capsule()
                    .fill(LinearGradient(colors: [Color(red: 0.14, green: 0.17, blue: 0.18),
                                                  Color(red: 0.035, green: 0.052, blue: 0.065)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay { Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.6) }
                    .shadow(color: .black.opacity(0.28), radius: 8, y: 5)
            }
            .overlay(alignment: .top) {
                if !editing, frame.width > 0 {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: tyndall?.running != true)) { tick in
                        let time = tick.date.timeIntervalSinceReferenceDate
                        let focus = tyndall?.field.focus ?? .zero
                        let x = focus.x - frame.minX
                        let y = (focus.y - frame.minY + 4) / 64
                        let dx = max(0, abs(x - frame.width / 2) - frame.width / 2) / 42
                        let amount = tyndall?.running == true ? max(0, 1 - dx * dx - y * y) : 0
                        meadow(time: tyndall?.running == true ? time : 0, x: x, amount: amount * amount)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
                frame = value
                tyndall?.field.register("main-action", frame: value)
            }
            .onDisappear { tyndall?.field.register("main-action", frame: nil) }
    }

    // Each row has the same silhouette under sky light and under the spotlight.
    // Use a real RGBA source even when an effect is skipped by the compositor.
    static let foliage: [(shade: Image, sun: Image)] = {
        guard let path = Bundle.main.path(forResource: "Meadow", ofType: "png"),
              let atlas = UIImage(contentsOfFile: path)?.cgImage else { return [] }
        let w = CGFloat(atlas.width / 2), h = CGFloat(atlas.height / 3)
        return (0..<3).compactMap { row in
            let rect = CGRect(x: 0, y: CGFloat(row) * h, width: w, height: h)
            guard let shade = atlas.cropping(to: rect),
                  let sun = atlas.cropping(to: rect.offsetBy(dx: w, dy: 0)) else { return nil }
            return (Image(decorative: shade, scale: 1), Image(decorative: sun, scale: 1))
        }
    }()

    private func meadow(time: TimeInterval, x: CGFloat, amount: CGFloat) -> some View {
        let entry = UnitPoint(x: x / frame.width, y: 0)
        let gold = Color(red: 1, green: 0.89, blue: 0.59)
        return ZStack(alignment: .top) {
            if amount > 0 {
                Capsule().fill(RadialGradient(colors: [gold.opacity(0.23), .clear],
                                               center: entry, startRadius: 0, endRadius: 55))
                    .opacity(amount)
                Capsule().strokeBorder(RadialGradient(colors: [.white, gold, .clear],
                                                       center: entry, startRadius: 2, endRadius: 90), lineWidth: 1.4)
                    .shadow(color: gold, radius: 5)
                    .opacity(amount)
            }
            ZStack {
                ForEach(Self.foliage.indices, id: \.self) { layer in
                    let pair = Self.foliage[layer]
                    pair.shade.resizable()
                        .overlay {
                            if amount > 0 {
                                pair.sun.resizable()
                                    .mask(RadialGradient(colors: [.white, .white.opacity(0.54), .clear],
                                                         center: UnitPoint(x: entry.x, y: 0.36),
                                                         startRadius: 4, endRadius: 92))
                                    .opacity(amount * 0.76)
                            }
                        }
                        .frame(width: frame.width, height: 40)
                        .distortionEffect(ShaderLibrary.slMeadow(
                            .float2(frame.width, 40),
                            .float(time.truncatingRemainder(dividingBy: 72) / 72),
                            .float(x), .float(amount), .float(Float(layer))
                        ), maxSampleOffset: CGSize(width: 7, height: 17), isEnabled: tyndall?.running == true)
                }
            }
            .offset(y: -27)
            .shadow(color: .black.opacity(0.36), radius: 1.2, y: 1.4)
        }
        .frame(width: frame.width, height: frame.height, alignment: .top)
    }
}

/// Optical response of a clear-glass control to the beam: light-facing rim highlight, a soft entry
/// glow that follows the beam axis across the glass, and a caustic focus on the far edge.
/// Everything scales with the light amount, so an unlit control is pure native glass.
private struct SLLightCatch<S: InsettableShape>: ViewModifier {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let id: String
    let shape: S
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: tyndall?.running != true || reduceTransparency)) { _ in
            let light = reduceTransparency || tyndall?.running != true ? nil : tyndall?.field.light(on: frame, glass: true)
            let amount = light?.amount ?? 0
            content
                .shadow(color: silver.opacity(0.68 * amount), radius: 3.5)
                .slGlass(in: shape, style: .clear, interactive: true)
                .overlay {
                    if let light, amount > 0.01 {
                        glint(light).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .scaleEffect(1 + 0.011 * amount)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
            frame = value
            tyndall?.field.register(id, frame: value)
        }
        .onDisappear { tyndall?.field.register(id, frame: nil) }
    }

    private let silver = Color(red: 1, green: 0.96, blue: 0.84)

    private func glint(_ light: SLTyndallField.Light) -> some View {
        let amount = light.amount
        let x = 0.5 + 0.45 * light.offset
        let edge = light.toSun.dy < 0 ? 0.0 : 1.0
        let entry = UnitPoint(x: x, y: edge)
        let exit = UnitPoint(x: x - light.toSun.dx * 0.19, y: 1 - edge)
        let radius = min(76, max(30, frame.width * 0.32))
        return ZStack {
            shape.fill(RadialGradient(colors: [silver.opacity(0.31 * amount), .clear],
                                      center: entry, startRadius: 0, endRadius: radius * 0.8))
            shape.fill(RadialGradient(colors: [.white.opacity(0.54 * amount), silver.opacity(0.12 * amount), .clear],
                                      center: exit, startRadius: 0, endRadius: 17))
            shape.strokeBorder(RadialGradient(colors: [.white, silver.opacity(0.8), .clear],
                                               center: entry, startRadius: 3, endRadius: radius), lineWidth: 1.35)
                .opacity(amount)
            shape.strokeBorder(RadialGradient(colors: [silver, .clear], center: exit,
                                               startRadius: 1, endRadius: 26), lineWidth: 0.85)
                .opacity(0.82 * amount)
        }
    }
}

extension View {
    func slLightCatch<S: InsettableShape>(_ id: String, in shape: S) -> some View {
        modifier(SLLightCatch(id: id, shape: shape))
    }
}
