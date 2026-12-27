import SwiftUI

/// Shared light field for the home Tyndall beam. Deliberately not observable: every consumer
/// reads it inside its own TimelineView, so the moving beam never invalidates the home layout.
/// All coordinates are global points (the beam layer ignores safe areas and starts at the screen origin).
final class SLTyndallField {
    struct Light {
        var amount: Double
        var toSun: CGVector
        var offset: Double
    }

    private(set) var canvas: CGSize = .zero
    private var sunX = 0.22
    private var sunVelocity = 0.0
    private var angle = Double.pi * 0.42
    private var angularVelocity = 0.0
    private var userPoint: CGPoint?
    private var userUntil: TimeInterval = 0
    private var cruisePoint = CGPoint(x: 200, y: 380)
    private var nextCruise: TimeInterval = 0
    private var lastStep: TimeInterval = 0
    private var clock: TimeInterval = 0
    private var anchors: [String: CGRect] = [:]
    private(set) var flash = 0.0

    var sun: CGPoint { CGPoint(x: CGFloat(sunX) * canvas.width, y: -0.08 * canvas.height) }
    var direction: CGVector { CGVector(dx: cos(angle), dy: sin(angle)) }
    var width: Double { 0.11 + 0.012 * sin(clock * 0.47) + min(0.03, abs(angularVelocity) * 0.02) }

    func resize(_ size: CGSize) { canvas = size }
    func register(_ id: String, frame: CGRect) { anchors[id] = frame }

    func steer(to point: CGPoint) {
        if userPoint == nil || userUntil != .infinity { flash = 1 }
        userPoint = point
        userUntil = .infinity
    }

    func release() { userUntil = clock + 3.5 }

    /// Advances the spring once per frame; extra calls with the same timestamp are ignored.
    func step(_ time: TimeInterval) {
        guard canvas.width > 0, canvas.height > 0 else { return }
        if lastStep == 0 { lastStep = time - 1.0 / 60.0 }
        let dt = min(0.05, time - lastStep)
        guard dt > 0.0005 else { return }
        lastStep = time
        clock = time

        let target: CGPoint
        if let userPoint, time < userUntil {
            target = userPoint
        } else {
            userPoint = nil
            if time >= nextCruise { pickCruise(time) }
            target = CGPoint(x: cruisePoint.x + 0.03 * canvas.width * CGFloat(sin(time * 0.7)),
                             y: cruisePoint.y + 0.02 * canvas.height * CGFloat(sin(time * 0.53)))
        }

        let desiredSun = min(0.94, max(0.06, 0.22 + (Double(target.x / canvas.width) - 0.5) * 0.3))
        sunVelocity += ((desiredSun - sunX) * 3.2 - sunVelocity * 3.4) * dt
        sunX += sunVelocity * dt

        let s = sun
        var diff = Double(atan2(target.y - s.y, target.x - s.x)) - angle
        diff = atan2(sin(diff), cos(diff))
        angularVelocity += (diff * 7 - angularVelocity * 4) * dt
        angle += angularVelocity * dt
        flash *= exp(-dt * 2.2)
    }

    func light(on frame: CGRect) -> Light {
        guard frame.width > 0, canvas.width > 0 else { return Light(amount: 0, toSun: CGVector(dx: 0, dy: -1), offset: 0) }
        let s = sun
        let dir = direction
        let dx = frame.midX - s.x
        let dy = frame.midY - s.y
        let length = max(hypot(dx, dy), 1)
        let cosine = min(1, max(-1, (dx * dir.dx + dy * dir.dy) / length))
        let spread = Double(acos(cosine)) / width
        let cross = Double(dx * dir.dy - dy * dir.dx)
        return Light(amount: min(1, exp(-spread * spread) * (1 + 0.35 * flash)),
                     toSun: CGVector(dx: -dx / length, dy: -dy / length),
                     offset: min(1.5, max(-1.5, -cross / max(Double(frame.width) / 2, 1))))
    }

    private func pickCruise(_ time: TimeInterval) {
        if !anchors.isEmpty, Double.random(in: 0...1) < 0.4, let frame = anchors.values.randomElement() {
            cruisePoint = CGPoint(x: frame.midX, y: frame.midY)
        } else {
            cruisePoint = CGPoint(x: canvas.width * CGFloat.random(in: 0.15...0.85),
                                  y: canvas.height * CGFloat.random(in: 0.25...0.75))
        }
        nextCruise = time + Double.random(in: 3.2...5.0)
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

/// Volumetric beam drawn between the cloud film and the home foreground.
struct SLTyndallLayer: View {
    @Environment(\.colorScheme) private var scheme
    let field: SLTyndallField
    let running: Bool

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: nil, paused: !running)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let _ = field.resize(geo.size)
                let _ = field.step(time)
                beam(time: time, size: geo.size)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func beam(time: TimeInterval, size: CGSize) -> some View {
        let dark = scheme == .dark
        let tint = dark ? Color(red: 0.86, green: 0.91, blue: 1.0) : Color(red: 1.0, green: 0.87, blue: 0.64)
        let sun = field.sun
        let dir = field.direction
        return Rectangle()
            .fill(.black)
            .colorEffect(ShaderLibrary.slTyndallBeam(
                .float2(size.width, size.height),
                .float(time.truncatingRemainder(dividingBy: 10_000)),
                .float2(sun.x, sun.y),
                .float2(dir.dx, dir.dy),
                .float(field.width),
                .float((dark ? 0.95 : 0.8) * (1 + 0.35 * field.flash)),
                .color(tint),
                .float(dark ? 1.6 : 0.9)
            ))
    }
}

/// Optical response of a clear-glass control to the beam: light-facing rim highlight, a soft entry
/// glow that follows the beam axis across the glass, and a caustic focus on the far edge.
/// Everything scales with the light amount, so an unlit control is pure native glass.
private struct SLLightCatch<S: InsettableShape>: ViewModifier {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let id: String
    let shape: S
    @State private var frame: CGRect = .zero

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
                frame = value
                tyndall?.field.register(id, frame: value)
            }
            .overlay {
                if let tyndall, !reduceTransparency {
                    TimelineView(.animation(minimumInterval: nil, paused: !tyndall.running)) { context in
                        let _ = tyndall.field.step(context.date.timeIntervalSinceReferenceDate)
                        glint(tyndall.field.light(on: frame))
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    @ViewBuilder
    private func glint(_ light: SLTyndallField.Light) -> some View {
        let amount = light.amount
        if amount > 0.01 {
            let lit = scheme == .dark ? Color(red: 0.92, green: 0.95, blue: 1.0) : Color(red: 1.0, green: 0.9, blue: 0.7)
            let start = UnitPoint(x: 0.5 + light.toSun.dx * 0.5, y: 0.5 + light.toSun.dy * 0.5)
            let end = UnitPoint(x: 0.5 - light.toSun.dx * 0.5, y: 0.5 - light.toSun.dy * 0.5)
            let entry = UnitPoint(x: 0.5 + light.offset * 0.5, y: 0.5 + light.toSun.dy * 0.35)
            ZStack {
                shape.fill(RadialGradient(colors: [lit.opacity(0.24 * amount), lit.opacity(0)],
                                          center: entry, startRadius: 0, endRadius: 46))
                shape.fill(RadialGradient(colors: [lit.opacity(0.15 * amount), lit.opacity(0)],
                                          center: end, startRadius: 0, endRadius: 22))
                shape.strokeBorder(
                    LinearGradient(stops: [
                        .init(color: .white.opacity(0.85 * amount), location: 0),
                        .init(color: lit.opacity(0.18 * amount), location: 0.35),
                        .init(color: .clear, location: 0.6),
                        .init(color: lit.opacity(0.4 * amount), location: 1)
                    ], startPoint: start, endPoint: end),
                    lineWidth: 1
                )
            }
        }
    }
}

extension View {
    func slLightCatch<S: InsettableShape>(_ id: String, in shape: S) -> some View {
        modifier(SLLightCatch(id: id, shape: shape))
    }
}
