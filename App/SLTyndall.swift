import SwiftUI
import UIKit
import CoreMotion
import Observation

/// Shared light field for the home Tyndall beam. Only `fast` and `lowPower` are observed: they pick
/// the one frame interval every consumer uses. Everything else is read inside each consumer's own
/// TimelineView, so the moving beam never invalidates the home layout.
/// Anchors, touch points and focus stay global. Only the shader takes canvas-local points.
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

    @ObservationIgnored private var canvas: CGRect = .zero
    @ObservationIgnored private var anchors: [String: CGRect] = [:]
    @ObservationIgnored private(set) var focus: CGPoint = .zero
    @ObservationIgnored private var guide: CGPoint = .zero
    @ObservationIgnored private(set) var slope: CGFloat = 0.4
    @ObservationIgnored private(set) var target = "sky-word-1"
    @ObservationIgnored private var lastStep: TimeInterval = 0
    @ObservationIgnored private var nextCruise: TimeInterval = 0
    @ObservationIgnored private var visited: Set<String> = []
    @ObservationIgnored private var heldUntil: TimeInterval = 0
    @ObservationIgnored var signatureStart: TimeInterval?
    @ObservationIgnored private(set) var focusedWord: Int?
    @ObservationIgnored private var wordDwell: TimeInterval = 0
    @ObservationIgnored private var wordConsumed = false
    @ObservationIgnored private var landingX: CGFloat = 0.8
    @ObservationIgnored private var shortcutX: CGFloat = 0.5
    @ObservationIgnored private(set) var flash = 0.0
    @ObservationIgnored private(set) var bloom = 0.0
    @ObservationIgnored private var pendingLanding = false
    @ObservationIgnored private var landingEnergy = 0.0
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
        CGPoint(x: canvas.minX + canvas.width * (1.04 + 0.02 * tilt.dx),
                y: canvas.minY + canvas.height * (-0.02 + 0.02 * tilt.dy))
    }

    /// 120 Hz while anything moves, 60 Hz while the beam rests, 30 Hz in Low Power Mode.
    var interval: Double { lowPower ? 1.0 / 30 : (fast ? 1.0 / 120 : 1.0 / 60) }

    func resize(_ bounds: CGRect) {
        if canvas.isEmpty {
            focus = CGPoint(x: bounds.minX + bounds.width * 0.33, y: bounds.minY + bounds.height * 0.65)
            guide = focus
        }
        canvas = bounds
    }

    func projected(_ point: CGPoint, into size: CGSize) -> CGPoint {
        let x = (point.x - canvas.minX) * size.width / canvas.width
        let y = (point.y - canvas.minY) * size.height / canvas.height
        return CGPoint(x: x, y: y)
    }

    // A retiring space must not unregister the new verse's identically named words.
    func registerVerse(_ frames: [CGRect]) {
        anchors = anchors.filter { !$0.key.hasPrefix("sky-word-") }
        for (index, frame) in frames.enumerated() {
            register("sky-word-\(index)", frame: frame)
        }
    }

    func register(_ id: String, frame: CGRect?) {
        anchors[id] = frame?.isEmpty == false ? frame : nil
    }

    func steer(to point: CGPoint, at time: TimeInterval) {
        // Use distance to the outlines so even a short word between two long ones is easy to pick.
        func distance(_ rect: CGRect) -> CGFloat {
            let dx = max(0, abs(point.x - rect.midX) - rect.width / 2)
            let dy = max(0, abs(point.y - rect.midY) - rect.height / 2)
            return dx * dx + dy * dy
        }
        guard let nearest = anchors.min(by: { distance($0.value) < distance($1.value) }) else { return }
        if target != nearest.key {
            wordConsumed = false
            pendingLanding = true
            haptic.prepare()
        }
        if target != nearest.key || time >= heldUntil { flash = 1 }
        target = nearest.key
        hold(at: time)
        let x = (point.x - nearest.value.minX) / nearest.value.width
        if target == "main-action" { landingX = min(0.88, max(0.12, x)) }
        if target == "top-shortcuts" { shortcutX = (min(2, max(0, floor(x * 3))) + 0.5) / 3 }
        wakeFast()
    }

    // Cancelled drags can miss onEnded. Only a live touch may extend the hold.
    func hold(at time: TimeInterval) {
        heldUntil = time + 3.5
        nextCruise = heldUntil
    }

    func attract(_ id: String, frame: CGRect, at time: TimeInterval) {
        if !frame.isEmpty { anchors[id] = frame }
        wordDwell = 0
        wordConsumed = false
        target = id
        flash = 1
        pendingLanding = true
        haptic.prepare()
        hold(at: time)
        wakeFast()
    }

    /// Keeps the shared clock at full rate while a word dissolves.
    func noteMorph(until time: TimeInterval) {
        wordConsumed = true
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
        landingEnergy *= exp(-dt * 2.4)
        bloom += (landingEnergy - bloom) * (1 - exp(-dt * 18))
        let manual = time < heldUntil
        if nextCruise == 0 { nextCruise = time + Double.random(in: 4.3...5.8) }
        if !manual && (time >= nextCruise || anchors[target] == nil) { pickCruise(time) }
        guard let frame = anchors[target] else {
            focusedWord = nil
            wordDwell = 0
            return
        }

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
        let remaining = hypot(aim.x - focus.x, aim.y - focus.y)
        // Finish sub-pixel motion before a word can resize itself during the dissolve.
        if remaining < 0.25 {
            focus = aim
            guide = aim
        }

        // The high veil follows a narrower arc than the pool of light on the foreground.
        let aspect = canvas.width / canvas.height
        let run = (sun.x - focus.x) / max(canvas.height * 0.52, focus.y - sun.y) / aspect
        let slant = aspect * (0.84 + 0.46 * tanh(2.1 * (run - 0.825)))
        slope += (slant - slope) * CGFloat(1 - exp(-dt * (manual ? 4.2 : 2.55)))
        let speed = Double(hypot(focus.x - previous.x, focus.y - previous.y)) / dt

        if pendingLanding, remaining < 6 {
            pendingLanding = false
            landingEnergy = manual ? 1 : 0.48
            if manual {
                Task { @MainActor [weak self] in self?.haptic.impactOccurred(intensity: 0.45) }
            }
        }

        let hit = wordAtFocus(frame)
        wordDwell = hit != nil && hit == focusedWord ? wordDwell + dt : 0
        focusedWord = hit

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
        let choices = anchors.keys.filter { $0 != target && $0 != "motto" }
        guard !choices.isEmpty else { return }
        visited.insert(target)
        let fresh = choices.filter { !visited.contains($0) }
        if fresh.isEmpty { visited = [target] }
        guard let next = (fresh.isEmpty ? choices : fresh).randomElement() else { return }
        pendingLanding = true
        target = next
        wordConsumed = false
        if next == "main-action" { landingX = CGFloat.random(in: 0.14...0.86) }
        if next == "top-shortcuts" { shortcutX = (CGFloat(Int.random(in: 0...2)) + 0.5) / 3 }
        nextCruise = time + Double.random(in: 4.2...6.5)
    }

    var settledWord: Int? {
        guard !wordConsumed, wordDwell >= 0.28, let frame = anchors[target],
              focus == CGPoint(x: frame.midX, y: frame.midY) else { return nil }
        return focusedWord
    }
    var manuallyAimed: Bool { lastStep < heldUntil }

    var wordLight: Double {
        let t = min(1, wordDwell / 0.22)
        return t * t * (3 - 2 * t)
    }

    // Passing over a neighbour en route to the target must never start its dissolve.
    private func wordAtFocus(_ frame: CGRect) -> Int? {
        let prefix = "sky-word-"
        guard target.hasPrefix(prefix), frame.contains(focus) else { return nil }
        func distanceSquared(_ rect: CGRect) -> CGFloat {
            let x = focus.x - rect.midX
            let y = focus.y - rect.midY
            return x * x + y * y
        }
        let distance = distanceSquared(frame)
        guard distance <= 100 else { return nil }
        for (id, other) in anchors where id != target && id.hasPrefix(prefix) {
            if distanceSquared(other) <= distance { return nil }
        }
        return Int(target.dropFirst(prefix.count))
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
            let t = min(1, amount / max(0.01, 2 * glow))
            let weight = t * t * (3 - 2 * t)
            let corner = min(0.72, max(-0.72, Double((source.x - frame.midX) * 2 / frame.width)))
            offset = corner + (offset - corner) * weight + Double(tilt.dx) * 0.28
            aimPoint.x = frame.midX + delta * CGFloat(weight)
            aimPoint.y = frame.midY + (focus.y - frame.midY) * CGFloat(weight)
            amount += glow * (1 - amount)
        }
        let length = max(1, hypot(source.x - aimPoint.x, source.y - aimPoint.y))
        return Light(amount: min(1, amount * (1 + 0.3 * bloom)),
                     toSun: CGVector(dx: (source.x - aimPoint.x) / length, dy: (source.y - aimPoint.y) / length),
                     offset: min(1, max(-1, offset)))
    }

    #if DEBUG && targetEnvironment(simulator)
    static func checkLight() {
        let field = SLTyndallField()
        field.resize(CGRect(x: 0, y: 0, width: 393, height: 852))
        let origin = field.sun
        let word = CGRect(x: 24, y: 590, width: 52, height: 32)
        let next = word.offsetBy(dx: 60, dy: 0)
        let button = CGRect(x: 21, y: 752, width: 285, height: 54)
        field.register("sky-word-0", frame: word)
        field.register("sky-word-1", frame: next)
        field.register("main-action", frame: button)
        for tick in 1...120 { field.step(Double(tick) / 60) }
        precondition(field.light(on: next).amount > 0.95 && field.light(on: word).amount == 0)
        precondition(field.settledWord == 1)
        field.attract("sky-word-0", frame: word, at: 2)
        for tick in 121...135 { field.step(Double(tick) / 60) }
        precondition(field.settledWord == nil)
        for tick in 136...160 { field.step(Double(tick) / 60) }
        precondition(field.settledWord == 0)
        field.register("sky-word-2", frame: word)
        precondition(field.wordAtFocus(word) == nil)
        field.register("sky-word-2", frame: nil)
        precondition(field.light(on: word).amount > 0.95 && field.light(on: next).amount == 0)
        field.steer(to: CGPoint(x: button.maxX - 52, y: button.minY), at: field.lastStep)
        for tick in 161...210 { field.step(Double(tick) / 60) }
        precondition(abs(field.focus.x - button.maxX + 52) < 1 && abs(field.focus.y - button.minY + 4) < 1)
        precondition(field.meadowLight > 0.5)
        let shortcuts = CGRect(x: 235, y: 70, width: 141, height: 48)
        field.register("top-shortcuts", frame: shortcuts)
        field.steer(to: CGPoint(x: 360, y: 90), at: field.lastStep)
        for tick in 211...270 { field.step(Double(tick) / 60) }
        precondition(field.light(on: shortcuts, glass: true).offset > 0.6)
        field.register("library", frame: CGRect(x: 318, y: 752, width: 54, height: 54))
        field.steer(to: CGPoint(x: 345, y: 779), at: field.lastStep)
        for tick in 271...336 { field.step(Double(tick) / 60) }
        precondition(abs(field.focus.x - 345) < 1 && abs(field.focus.y - 779) < 1)
        precondition(origin.x - (field.focus.y - origin.y) * field.slope < 393 * 0.72)
        precondition(field.sun == origin && origin.x > 393)
        checkWordTap()
        checkRoaming()
    }

    private static func checkWordTap() {
        let field = SLTyndallField()
        let size = CGSize(width: 393, height: 852)
        field.resize(CGRect(x: 12, y: 59, width: 393, height: 852))
        field.register("main-action", frame: CGRect(x: 21, y: 800, width: 285, height: 54))
        let word = CGRect(x: 83, y: 590, width: 86, height: 40)
        let time: TimeInterval = 800_000_000
        // A tap can arrive before the first tick, or as a space's verse is being replaced.
        field.registerVerse([word.offsetBy(dx: 40, dy: 0)])
        field.registerVerse([])
        field.attract("sky-word-0", frame: word, at: time)
        for tick in 1...60 {
            field.step(time + Double(tick) / 60)
            if field.settledWord != nil { precondition(field.focus == CGPoint(x: word.midX, y: word.midY)) }
        }
        let point = field.projected(field.focus, into: size)
        precondition(point == CGPoint(x: 114, y: 551))
        let doubled = field.projected(field.focus, into: CGSize(width: 786, height: 1704))
        precondition(doubled == CGPoint(x: 228, y: 1102))
        precondition(field.settledWord == 0 && field.meadowLight == 0)
        field.noteMorph(until: time + 2)
        field.registerVerse([word.offsetBy(dx: 18, dy: 0)])
        for tick in 61...120 { field.step(time + Double(tick) / 60) }
        precondition(abs(field.focus.x - 144) < 0.01 && field.settledWord == nil)
    }

    private static func checkRoaming() {
        let field = SLTyndallField()
        field.resize(CGRect(x: 0, y: 0, width: 393, height: 852))
        field.registerVerse((0..<6).map { index in
            CGRect(x: CGFloat(22 + 56 * index), y: 570, width: 48, height: 38)
        })
        field.register("signature", frame: CGRect(x: 20, y: 60, width: 136, height: 62))
        field.register("top-shortcuts", frame: CGRect(x: 235, y: 70, width: 141, height: 48))
        field.register("status-pill", frame: CGRect(x: 270, y: 124, width: 104, height: 32))
        field.register("library", frame: CGRect(x: 318, y: 752, width: 54, height: 54))
        field.register("main-action", frame: CGRect(x: 21, y: 752, width: 285, height: 54))
        field.steer(to: CGPoint(x: 55, y: 774), at: 1)
        // No end callback. The last valid sample must still expire.
        field.step(4.49)
        precondition(field.target == "main-action")
        var visited: Set<String> = [field.target]
        for _ in 1..<field.anchors.count {
            let previous = field.target
            field.step(field.nextCruise + 0.01)
            precondition(!field.manuallyAimed && field.target != previous)
            precondition((4.2...6.5).contains(field.nextCruise - field.lastStep))
            visited.insert(field.target)
        }
        precondition(visited == Set(field.anchors.keys))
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
    var steering = false
    var preview = false
    var contrast = 0.65

    var body: some View {
        GeometryReader { geo in
            let bounds: CGRect = geo.frame(in: .global)
            if (running || preview) && !bounds.isEmpty {
                TimelineView(.animation(minimumInterval: field.interval, paused: !running)) { context in
                    frame(at: context.date.timeIntervalSinceReferenceDate, bounds: bounds, size: geo.size)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func frame(at time: TimeInterval, bounds: CGRect, size: CGSize) -> some View {
        field.resize(bounds)
        if running && steering { field.hold(at: time) }
        field.step(time)
        return beam(time: time, size: size)
    }

    private func beam(time: TimeInterval, size: CGSize) -> some View {
        let dark: Bool = scheme == .dark
        let c: Double = min(1, max(0, contrast))
        let warm = Color(red: 1.0, green: 0.975, blue: 0.91)
        let shade = dark ? Color(red: 0.01, green: 0.016, blue: 0.02) : Color(red: 0.07, green: 0.1, blue: 0.12)
        let sun: CGPoint = field.projected(field.sun, into: size)
        let focus: CGPoint = field.projected(field.focus, into: size)
        let timePhase: Double = time.truncatingRemainder(dividingBy: 10_000)
        let slope: CGFloat = field.slope
        let heat: Double = 0.10 * field.flash + 0.28 * field.bloom
        let beamGain: Double = (dark ? 0.93 : 1.08) * (0.82 + 0.5 * c)
        let tailGain: Double = (dark ? 1.2 : 1.65) * (0.75 + 0.6 * c)
        let footGain: Double = (dark ? 0.45 : 1.0) * (0.55 + 0.9 * c)
        let hazeGain: Double = (dark ? 0.28 : 0.68) * c
        let beamShader: Shader = ShaderLibrary.slTyndallBeam(
            .float2(size.width, size.height),
            .float(timePhase),
            .float2(sun.x, sun.y),
            .float2(focus.x, focus.y),
            .float(slope),
            .float(heat),
            .float(beamGain),
            .color(warm),
            .color(shade),
            .float(tailGain),
            .float(footGain),
            .float(hazeGain)
        )
        return Rectangle()
            .fill(.black.opacity(0.005))
            .colorEffect(beamShader)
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
                        let time: TimeInterval = tick.date.timeIntervalSinceReferenceDate
                        let running: Bool = tyndall?.running == true
                        let _ = running ? tyndall?.field.step(time) : nil
                        let meadowTime: TimeInterval = running ? time : 0
                        let meadowX: CGFloat = tyndall?.field.meadowX ?? frame.width / 2
                        let meadowAmount: CGFloat = running ? CGFloat(tyndall?.field.meadowLight ?? 0) : 0
                        let meadowBloom: CGFloat = running && tyndall?.field.target == "main-action" ? CGFloat(tyndall?.field.bloom ?? 0) : 0
                        meadow(time: meadowTime, x: meadowX, amount: meadowAmount, bloom: meadowBloom)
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
            drawDewSparkles(context: &context, size: size, time: time, x: x, amount: amount)
        }
    }

    private func drawDewSparkles(context: inout GraphicsContext, size: CGSize, time: TimeInterval, x: CGFloat, amount: CGFloat) {
        let widthScale: CGFloat = size.width / 1024
        let heightScale: CGFloat = size.height / 160
        let amountValue: Double = Double(amount)
        for (index, flower) in Self.flowers.enumerated() {
            let centerX: CGFloat = flower.x * widthScale
            let centerY: CGFloat = flower.y * heightScale
            let center = CGPoint(x: centerX, y: centerY)
            let distance: Double = Double((centerX - x) / 61)
            let indexValue: Double = Double(index)
            let phaseOffset: Double = Double(index % 4)
            let sway: Double = sin(time * 0.82 - Double(centerX) * 0.024)
            let pulse: Double = sin(time * (0.9 + 0.18 * phaseOffset) + indexValue * 2.1 + sway)
            let glint: Double = amountValue * exp(-distance * distance) * (0.6 + 0.4 * pulse)
            guard glint > 0.008 else { continue }
            let radius: CGFloat = 2.8 - flower.y / 80
            let diameter: CGFloat = 2 * radius
            let bounds = CGRect(x: centerX - radius, y: centerY - radius, width: diameter, height: diameter)
            let coreOpacity: Double = 0.84 * glint
            let glowOpacity: Double = 0.21 * glint
            let coreColor = Color(red: 1, green: 0.95, blue: 0.84)
            let tint = Gradient(colors: [.white.opacity(coreOpacity),
                                         coreColor.opacity(glowOpacity), .clear])
            let sparklePath = Path(ellipseIn: bounds)
            context.fill(sparklePath, with: .radialGradient(tint, center: center, startRadius: 0, endRadius: radius))
        }
    }

    private func meadow(time: TimeInterval, x: CGFloat, amount: CGFloat, bloom: CGFloat) -> some View {
        let entry = UnitPoint(x: x / frame.width, y: 0)
        let gold = Color(red: 1, green: 0.89, blue: 0.59)
        return ZStack(alignment: .top) {
            meadowPools(entry: entry, gold: gold, amount: amount, bloom: bloom)
            ZStack {
                ForEach(Self.foliage.indices, id: \.self) { layer in
                    meadowRow(layer: layer, entry: entry, time: time, x: x, amount: amount)
                }
            }
            .offset(y: -27)
            .shadow(color: .black.opacity(0.36), radius: 1.2, y: 1.4)
        }
        .frame(width: frame.width, height: frame.height, alignment: .top)
    }

    private func meadowPools(entry: UnitPoint, gold: Color, amount: CGFloat, bloom: CGFloat) -> some View {
        let bloomValue: Double = Double(bloom)
        let coreOpacity: Double = 0.23 + 0.12 * bloomValue
        let lightOpacity: Double = Double(amount)
        let haloRadius: CGFloat = 55 + 18 * bloom
        let rimRadius: CGFloat = 90 + 22 * bloom
        let shadowRadius: CGFloat = 5 + 4 * bloom
        return Group {
            if amount > 0.003 {
                Capsule()
                    .fill(RadialGradient(colors: [gold.opacity(coreOpacity), .clear],
                                         center: entry, startRadius: 0, endRadius: haloRadius))
                    .opacity(lightOpacity)
                Capsule()
                    .strokeBorder(RadialGradient(colors: [.white, gold, .clear],
                                                 center: entry, startRadius: 2, endRadius: rimRadius), lineWidth: 1.4)
                    .shadow(color: gold, radius: shadowRadius)
                    .opacity(lightOpacity)
            }
        }
    }

    private func meadowRow(layer: Int, entry: UnitPoint, time: TimeInterval, x: CGFloat, amount: CGFloat) -> some View {
        let pair = Self.foliage[layer]
        let depth: CGFloat = CGFloat(layer)
        let rowWidth: CGFloat = frame.width
        let rowHeight: CGFloat = 40
        let timePhase: Double = time.truncatingRemainder(dividingBy: 72) / 72
        let layerValue: Float = Float(layer)
        let isRunning: Bool = tyndall?.running == true
        return pair.shade.resizable()
            .overlay {
                meadowRowOverlay(pair: pair, layer: layer, depth: depth, entry: entry, time: time, x: x, amount: amount)
            }
            .frame(width: rowWidth, height: rowHeight)
            .distortionEffect(ShaderLibrary.slMeadow(
                .float2(rowWidth, rowHeight),
                .float(timePhase),
                .float(x), .float(amount), .float(layerValue)
            ), maxSampleOffset: CGSize(width: 14, height: 19), isEnabled: isRunning)
    }

    private func meadowRowOverlay(pair: (shade: Image, sun: Image), layer: Int, depth: CGFloat, entry: UnitPoint, time: TimeInterval, x: CGFloat, amount: CGFloat) -> some View {
        Group {
            if amount > 0.003 {
                meadowSun(pair: pair, depth: depth, entry: entry, amount: amount)
            }
            if layer == 1 && amount > 0.02 {
                dew(time: time, x: x, amount: amount)
            }
        }
    }

    private func meadowSun(pair: (shade: Image, sun: Image), depth: CGFloat, entry: UnitPoint, amount: CGFloat) -> some View {
        let sunX: CGFloat = entry.x + (1 - depth) * 5 / frame.width
        let sunY: CGFloat = 0.16 + 0.08 * depth
        let source = UnitPoint(x: sunX, y: sunY)
        let sunRadius: CGFloat = 100 - 18 * depth
        let fadeOpacity: Double = Double(amount * (0.96 - 0.12 * depth))
        return pair.sun.resizable()
            .mask(RadialGradient(colors: [.white, .white.opacity(0.66), .clear],
                                 center: source, startRadius: 2, endRadius: sunRadius))
            .opacity(fadeOpacity)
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
            let amount: Double = light?.amount ?? 0
            let bloom: Double = live ? (tyndall?.field.bloom ?? 0) : 0
            let shadowOpacity: Double = 0.68 * amount
            let shadowRadius: CGFloat = 3.5 + 5 * CGFloat(bloom) * CGFloat(amount)
            let glowScale: CGFloat = 1 + 0.011 * CGFloat(amount)
            content
                .shadow(color: silver.opacity(shadowOpacity), radius: shadowRadius)
                .slGlass(in: shape, style: .clear, interactive: true)
                .overlay {
                    if let light, amount > 0.01 {
                        glint(light).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .scaleEffect(glowScale)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
            frame = value
            tyndall?.field.register(id, frame: value)
        }
        .onDisappear { tyndall?.field.register(id, frame: nil) }
    }

    private let silver = Color(red: 1, green: 0.96, blue: 0.84)

    private func glint(_ light: SLTyndallField.Light) -> some View {
        let amount: Double = light.amount
        let x: Double = 0.5 + 0.45 * light.offset
        let edge: CGFloat = light.toSun.dy < 0 ? 0.0 : 1.0
        let entry = UnitPoint(x: CGFloat(x), y: edge)
        let exitX: Double = x - Double(light.toSun.dx) * 0.19
        let exit = UnitPoint(x: CGFloat(exitX), y: 1 - edge)
        let radius: CGFloat = min(76, max(30, frame.width * 0.32))
        let entryRimOpacity: Double = 0.31 * amount
        let exitCoreOpacity: Double = 0.54 * amount
        let exitEchoOpacity: Double = 0.12 * amount
        let strokeOpacity: Double = 0.82 * amount
        let entryFill = RadialGradient(colors: [silver.opacity(entryRimOpacity), .clear],
                                       center: entry, startRadius: 0, endRadius: radius * 0.8)
        let exitFill = RadialGradient(colors: [.white.opacity(exitCoreOpacity), silver.opacity(exitEchoOpacity), .clear],
                                      center: exit, startRadius: 0, endRadius: 17)
        let entryRim = RadialGradient(colors: [.white, silver.opacity(0.8), .clear],
                                      center: entry, startRadius: 3, endRadius: radius)
        let exitRim = RadialGradient(colors: [silver, .clear], center: exit,
                                     startRadius: 1, endRadius: 26)
        return ZStack {
            shape.fill(entryFill)
            shape.fill(exitFill)
            shape.strokeBorder(entryRim, lineWidth: 1.35)
                .opacity(amount)
            shape.strokeBorder(exitRim, lineWidth: 0.85)
                .opacity(strokeOpacity)
        }
    }
}

extension View {
    func slLightCatch<S: InsettableShape>(_ id: String, in shape: S) -> some View {
        modifier(SLLightCatch(id: id, shape: shape))
    }
}
