import SwiftUI
import UIKit
import CoreMotion
import Observation

/// Shared light field for the home Tyndall beam. Only `fast` and `lowPower` are observed: they pick
/// the one frame interval every consumer uses. Everything else is read inside each consumer's own
/// TimelineView, so the moving beam never invalidates the home layout.
/// All coordinates are global points (the beam layer ignores safe areas and starts at the screen origin).
@MainActor
@Observable
final class SLTyndallField {
    struct Light {
        var amount: Double
        var toSun: CGVector
        var offset: Double
    }

    private(set) var fast = true
    var lowPower = false

    @ObservationIgnored private var canvas: CGSize = .zero
    @ObservationIgnored private var anchors: [String: CGRect] = [:]
    @ObservationIgnored private(set) var focus: CGPoint = .zero
    @ObservationIgnored private var guide: CGPoint = .zero
    @ObservationIgnored private(set) var slope: CGFloat = 0.4
    @ObservationIgnored private(set) var target = "sky-word-1"
    @ObservationIgnored private var lastStep: TimeInterval = 0
    @ObservationIgnored private var nextCruise: TimeInterval = 0
    @ObservationIgnored private var heldUntil: TimeInterval = 0
    @ObservationIgnored private var cruiseIndex = 0
    @ObservationIgnored private var landingX: CGFloat = 0.8
    @ObservationIgnored private var shortcutX: CGFloat = 0.5
    @ObservationIgnored private(set) var flash = 0.0
    @ObservationIgnored private(set) var bloom = 0.0
    @ObservationIgnored private var pendingLanding = false
    @ObservationIgnored private var morphUntil: TimeInterval = 0
    @ObservationIgnored private var calmSince: TimeInterval = 0
    @ObservationIgnored private var requestedFast = true
    @ObservationIgnored private(set) var meadowLight = 0.0
    @ObservationIgnored private(set) var meadowX: CGFloat = 0
    @ObservationIgnored private(set) var tilt = CGVector.zero
    /// Written by the tilt sensor; eased into `tilt` on every step.
    @ObservationIgnored var tiltTarget = CGVector.zero
    private let haptic = UIImpactFeedbackGenerator(style: .soft)

    /// The cloud opening sits just beyond the top-right corner, so the beam falls on the golden diagonal.
    var sun: CGPoint {
        CGPoint(x: canvas.width * (1.04 + 0.02 * tilt.dx), y: canvas.height * (-0.02 + 0.02 * tilt.dy))
    }

    /// 120 Hz while anything moves, 60 Hz while the beam rests, 30 Hz in Low Power Mode.
    var interval: Double { lowPower ? 1.0 / 30 : (fast ? 1.0 / 120 : 1.0 / 60) }

    func resize(_ size: CGSize) {
        if canvas == .zero {
            focus = CGPoint(x: size.width * 0.33, y: size.height * 0.65)
            guide = focus
        }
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
        if target != nearest.key {
            pendingLanding = true
            haptic.prepare()
        }
        if target != nearest.key || heldUntil != .infinity { flash = 1 }
        target = nearest.key
        heldUntil = .infinity
        let x = (point.x - nearest.value.minX) / nearest.value.width
        if target == "main-action" { landingX = min(0.88, max(0.12, x)) }
        if target == "top-shortcuts" { shortcutX = (min(2, max(0, floor(x * 3))) + 0.5) / 3 }
        wakeFast()
    }

    func release() {
        heldUntil = lastStep + 3.5
        nextCruise = heldUntil
    }

    func attract(_ id: String) {
        target = id
        flash = 1
        pendingLanding = true
        haptic.prepare()
        release()
        wakeFast()
    }

    /// Keeps the shared clock at full rate while a word dissolves.
    func noteMorph(until time: TimeInterval) {
        morphUntil = max(morphUntil, time)
        wakeFast()
    }

    private func wakeFast() {
        calmSince = max(calmSince, lastStep)
        if !requestedFast {
            requestedFast = true
            fast = true
        }
    }

    func step(_ time: TimeInterval) {
        guard canvas.width > 0, canvas.height > 0 else { return }
        let dt = min(0.05, time - lastStep)
        guard dt > 0.0005 else { return }
        lastStep = time
        let ease = 1 - exp(-dt * 4)
        tilt = CGVector(dx: tilt.dx + (tiltTarget.dx - tilt.dx) * ease, dy: tilt.dy + (tiltTarget.dy - tilt.dy) * ease)
        flash *= exp(-dt * 2.2)
        bloom *= exp(-dt * 2.4)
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
        // Two short eases keep the landing responsive without snapping when the nearest word changes.
        let previous = focus
        let blend = CGFloat(1 - exp(-dt * (manual ? 17.5 : 4.3)))
        guide.x += (aim.x - guide.x) * blend
        guide.y += (aim.y - guide.y) * blend
        focus.x += (guide.x - focus.x) * blend
        focus.y += (guide.y - focus.y) * blend

        // The high veil follows a narrower arc than the pool of light on the foreground.
        let aspect = canvas.width / canvas.height
        let run = (sun.x - focus.x) / max(canvas.height * 0.52, focus.y - sun.y) / aspect
        let slant = aspect * (0.84 + 0.46 * tanh(2.1 * (run - 0.825)))
        slope += (slant - slope) * CGFloat(1 - exp(-dt * (manual ? 4.2 : 2.55)))
        let speed = Double(hypot(focus.x - previous.x, focus.y - previous.y)) / dt

        if pendingLanding, manual, hypot(aim.x - focus.x, aim.y - focus.y) < 6 {
            pendingLanding = false
            bloom = 1
            Task { @MainActor [weak self] in self?.haptic.impactOccurred(intensity: 0.45) }
        }

        let meadowRate = updateMeadow(dt)
        if manual || speed > 14 || time < morphUntil || meadowRate > 0.02 || bloom > 0.05 { calmSince = time }
        let wantFast = time - calmSince < 1.5
        if wantFast != requestedFast {
            requestedFast = wantFast
            Task { @MainActor [weak self] in self?.fast = wantFast }
        }
    }

    /// Meadow light eases in over ~0.6 s and out over ~0.9 s; the lit spot glides with the beam.
    private func updateMeadow(_ dt: Double) -> Double {
        var raw = 0.0
        if let frame = anchors["main-action"], frame.width > 0 {
            let x = focus.x - frame.minX
            let y = (focus.y - frame.minY + 4) / 64
            let dx = max(0, abs(x - frame.width / 2) - frame.width / 2) / 42
            let amount = max(0, 1 - dx * dx - y * y)
            raw = Double(amount * amount)
            meadowX += (x - meadowX) * CGFloat(1 - exp(-dt * 9))
        }
        let before = meadowLight
        meadowLight += (raw - meadowLight) * (1 - exp(-dt * (raw > meadowLight ? 5.0 : 3.3)))
        return abs(meadowLight - before) / dt
    }

    private func pickCruise(_ time: TimeInterval) {
        guard let first = anchors.keys.first else { return }
        pendingLanding = false
        let words = anchors.keys.filter { $0.hasPrefix("sky-word-") && $0 != target }
        // Walk the diagonal: corner glass, verse, motto ruler, meadow, library.
        let route = ["top-shortcuts", "motto", "main-action", "library", "main-action", "status-pill", "motto", "space-pill"]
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
        var amount = Double(falloff * falloff)
        var offset = Double(delta * 2 / frame.width)
        var aimPoint = focus
        if glass {
            // Glass near the opening keeps a soft corner glow on the side facing the sun.
            let glow = exp(-Double(hypot(source.x - frame.midX, source.y - frame.midY)) / 140) * 0.5
            if glow > amount {
                amount = glow
                offset = min(0.72, max(-0.72, Double((source.x - frame.midX) * 2 / frame.width)))
                aimPoint = CGPoint(x: frame.midX, y: frame.midY)
            }
            offset += Double(tilt.dx) * 0.28
        }
        let length = max(1, hypot(source.x - aimPoint.x, source.y - aimPoint.y))
        return Light(amount: min(1, amount * (1 + 0.3 * bloom)),
                     toSun: CGVector(dx: (source.x - aimPoint.x) / length, dy: (source.y - aimPoint.y) / length),
                     offset: min(1, max(-1, offset)))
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
        precondition(field.meadowLight > 0.5)
        let shortcuts = CGRect(x: 235, y: 70, width: 141, height: 48)
        field.register("top-shortcuts", frame: shortcuts)
        field.steer(to: CGPoint(x: 360, y: 90))
        for tick in 211...270 { field.step(Double(tick) / 60) }
        precondition(field.light(on: shortcuts, glass: true).offset > 0.6)
        field.register("library", frame: CGRect(x: 318, y: 752, width: 54, height: 54))
        field.steer(to: CGPoint(x: 345, y: 779))
        for tick in 271...336 { field.step(Double(tick) / 60) }
        precondition(abs(field.focus.x - 345) < 1 && abs(field.focus.y - 779) < 1)
        precondition(origin.x - (field.focus.y - origin.y) * field.slope < 393 * 0.72)
        precondition(field.sun == origin && origin.x > 393)
    }
    #endif
}

/// Device tilt nudges the cloud opening by up to 2 %. Runs only while the home beam runs.
@MainActor
final class SLTiltSensor {
    private let manager = CMMotionManager()
    private var reference: CMAcceleration?

    func start(_ field: SLTyndallField) {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        reference = nil
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates(to: .main) { [weak self, weak field] motion, _ in
            guard let g = motion?.gravity else { return }
            MainActor.assumeIsolated {
                guard let self, let field else { return }
                // Slowly re-centre so a held angle drifts back to neutral.
                let base = self.reference ?? g
                let next = CMAcceleration(x: base.x * 0.995 + g.x * 0.005, y: base.y * 0.995 + g.y * 0.005, z: g.z)
                self.reference = next
                field.tiltTarget = CGVector(dx: max(-1, min(1, (g.x - next.x) * 3)),
                                            dy: max(-1, min(1, (g.y - next.y) * 3)))
            }
        }
    }

    func stop(_ field: SLTyndallField) {
        manager.stopDeviceMotionUpdates()
        reference = nil
        field.tiltTarget = .zero
    }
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
/// `contrast` (0 morning mist … 1 descent) presses the sky down and lifts the beam together.
struct SLTyndallLayer: View {
    @Environment(\.colorScheme) private var scheme
    let field: SLTyndallField
    let running: Bool
    var preview = false
    var contrast = 0.65

    var body: some View {
        GeometryReader { geo in
            if (running || preview) && geo.size.width > 0 && geo.size.height > 0 {
                TimelineView(.animation(minimumInterval: field.interval, paused: !running)) { context in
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
        let c = min(1, max(0, contrast))
        let warm = Color(red: 1.0, green: 0.975, blue: 0.91)
        let shade = dark ? Color(red: 0.01, green: 0.016, blue: 0.02) : Color(red: 0.07, green: 0.1, blue: 0.12)
        let sun = field.sun
        let focus = field.focus
        return Rectangle()
            .fill(.black.opacity(0.005))
            .colorEffect(ShaderLibrary.slTyndallBeam(
                .float2(size.width, size.height),
                .float(time.truncatingRemainder(dividingBy: 10_000)),
                .float2(sun.x, sun.y),
                .float2(focus.x, focus.y),
                .float(field.slope),
                .float(0.10 * field.flash + 0.28 * field.bloom),
                .float((dark ? 0.93 : 1.08) * (0.82 + 0.5 * c)),
                .color(warm),
                .color(shade),
                .float((dark ? 1.2 : 1.65) * (0.75 + 0.6 * c)),
                .float((dark ? 0.45 : 1.0) * (0.55 + 0.9 * c)),
                .float((dark ? 0.28 : 0.68) * c)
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
                    TimelineView(.animation(minimumInterval: tyndall?.field.interval ?? 1.0 / 60,
                                            paused: tyndall?.running != true)) { tick in
                        let time = tick.date.timeIntervalSinceReferenceDate
                        let running = tyndall?.running == true
                        let _ = running ? tyndall?.field.step(time) : nil
                        meadow(time: running ? time : 0,
                               x: tyndall?.field.meadowX ?? frame.width / 2,
                               amount: running ? CGFloat(tyndall?.field.meadowLight ?? 0) : 0,
                               bloom: running && tyndall?.field.target == "main-action" ? CGFloat(tyndall?.field.bloom ?? 0) : 0)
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

    // Flower centres in the middle 1024 × 160 crop. Warp the glints with the petals.
    private static let flowers = [
        CGPoint(x: 138, y: 68), CGPoint(x: 157, y: 31), CGPoint(x: 317, y: 47),
        CGPoint(x: 430, y: 53), CGPoint(x: 459, y: 31), CGPoint(x: 531, y: 45),
        CGPoint(x: 681, y: 73), CGPoint(x: 745, y: 52), CGPoint(x: 840, y: 31), CGPoint(x: 871, y: 67)
    ]

    private func dew(time: TimeInterval, x: CGFloat, amount: CGFloat) -> some View {
        Canvas { context, size in
            for (index, flower) in Self.flowers.enumerated() {
                let center = CGPoint(x: flower.x * size.width / 1024, y: flower.y * size.height / 160)
                let distance = Double((center.x - x) / 61)
                let pulse = sin(time * (0.9 + 0.18 * Double(index % 4)) + Double(index) * 2.1)
                let glint = Double(amount) * exp(-distance * distance) * (0.55 + 0.45 * pulse)
                guard glint > 0.04 else { continue }
                let radius = 2.8 - flower.y / 80
                let bounds = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
                let tint = Gradient(colors: [.white.opacity(0.84 * glint),
                                             Color(red: 1, green: 0.95, blue: 0.84).opacity(0.21 * glint), .clear])
                context.fill(Path(ellipseIn: bounds), with: .radialGradient(tint, center: center, startRadius: 0, endRadius: radius))
            }
        }
    }

    private func meadow(time: TimeInterval, x: CGFloat, amount: CGFloat, bloom: CGFloat) -> some View {
        let entry = UnitPoint(x: x / frame.width, y: 0)
        let gold = Color(red: 1, green: 0.89, blue: 0.59)
        return ZStack(alignment: .top) {
            if amount > 0.003 {
                Capsule().fill(RadialGradient(colors: [gold.opacity(0.23 + 0.12 * Double(bloom)), .clear],
                                               center: entry, startRadius: 0, endRadius: 55 + 18 * bloom))
                    .opacity(Double(amount))
                Capsule().strokeBorder(RadialGradient(colors: [.white, gold, .clear],
                                                       center: entry, startRadius: 2, endRadius: 90 + 22 * bloom), lineWidth: 1.4)
                    .shadow(color: gold, radius: 5 + 4 * bloom)
                    .opacity(Double(amount))
            }
            ZStack {
                ForEach(Self.foliage.indices, id: \.self) { layer in
                    let pair = Self.foliage[layer]
                    let depth = CGFloat(layer)
                    pair.shade.resizable()
                        .overlay {
                            if amount > 0.003 {
                                let source = UnitPoint(x: entry.x + (1 - depth) * 5 / frame.width, y: 0.16 + 0.08 * depth)
                                pair.sun.resizable()
                                    .mask(RadialGradient(colors: [.white, .white.opacity(0.66), .clear],
                                                         center: source, startRadius: 2, endRadius: 100 - 18 * depth))
                                    .opacity(Double(amount * (0.96 - 0.12 * depth)))
                            }
                            if layer == 1 && amount > 0.02 {
                                dew(time: time, x: x, amount: amount)
                            }
                        }
                        .frame(width: frame.width, height: 40)
                        .distortionEffect(ShaderLibrary.slMeadow(
                            .float2(frame.width, 40),
                            .float(time.truncatingRemainder(dividingBy: 72) / 72),
                            .float(x), .float(amount), .float(Float(layer))
                        ), maxSampleOffset: CGSize(width: 14, height: 19), isEnabled: tyndall?.running == true)
                }
            }
            .offset(y: -27)
            .shadow(color: .black.opacity(0.36), radius: 1.2, y: 1.4)
        }
        .frame(width: frame.width, height: frame.height, alignment: .top)
    }
}

/// Optical response of a clear-glass control to the beam: light-facing rim highlight, a soft entry
/// glow that follows the beam axis (and device tilt) across the glass, and a caustic focus on the far edge.
/// Everything scales with the light amount, so an unlit control is pure native glass.
private struct SLLightCatch<S: InsettableShape>: ViewModifier {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let id: String
    let shape: S
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: tyndall?.field.interval ?? 1.0 / 60,
                                paused: tyndall?.running != true || reduceTransparency)) { tick in
            let live = !reduceTransparency && tyndall?.running == true
            let _ = live ? tyndall?.field.step(tick.date.timeIntervalSinceReferenceDate) : nil
            let light = live ? tyndall?.field.light(on: frame, glass: true) : nil
            let amount = light?.amount ?? 0
            let bloom = live ? (tyndall?.field.bloom ?? 0) : 0
            content
                .shadow(color: silver.opacity(0.68 * amount), radius: 3.5 + 5 * bloom * amount)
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
