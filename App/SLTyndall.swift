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
    private static let shafts: [(slope: Double, radius: Double, gain: Double)] = [
        (-1.02, 0.22, 0.68), (-0.66, 0.21, 0.83), (-0.35, 0.19, 0.69),
        (0, 0.25, 1.00), (0.31, 0.17, 0.72), (0.61, 0.23, 0.87), (1.01, 0.26, 0.55)
    ]
    static let profile = shafts.flatMap { [Float($0.slope), Float($0.radius), Float($0.gain)] }

    private var sunX = 0.66
    private var sunVelocity = 0.0
    private var angle = 1.85
    private var angularVelocity = 0.0
    private var userPoint: CGPoint?
    private var userUntil: TimeInterval = 0
    private var cruisePoint = CGPoint(x: 200, y: 380)
    private var nextCruise: TimeInterval = 0
    private var lastStep: TimeInterval = 0
    private var clock: TimeInterval = 0
    private var anchors: [String: CGRect] = [:]
    private(set) var flash = 0.0

    /// The sun sits behind the cloud gap just below the top bar, so the glass there catches its glow.
    var sun: CGPoint { CGPoint(x: CGFloat(sunX) * canvas.width, y: 0.275 * canvas.height) }
    var direction: CGVector { CGVector(dx: cos(angle), dy: sin(angle)) }
    var width: Double { 0.38 + 0.024 * sin(clock * 0.41) }

    func resize(_ size: CGSize) { canvas = size }
    func register(_ id: String, frame: CGRect?) { anchors[id] = frame }

    func steer(to point: CGPoint) {
        if userPoint == nil || userUntil != .infinity { flash = 1 }
        userPoint = point
        userUntil = .infinity
    }

    func release() { userUntil = clock + 3.5 }

    func attract(to point: CGPoint) {
        steer(to: point)
        release()
    }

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

        let x = Double(target.x / canvas.width)
        let desiredSun = target.y < sun.y ? min(0.84, max(0.16, x)) : 0.71 - 0.24 * x
        sunVelocity += ((desiredSun - sunX) * 3.2 - sunVelocity * 3.4) * dt
        sunX += sunVelocity * dt

        let s = sun
        // Steering over the header moves the opening, without turning the shafts upside down.
        let drop = max(target.y - s.y, canvas.height * 0.24)
        var diff = Double(atan2(drop, target.x - s.x)) - angle
        diff = atan2(sin(diff), cos(diff))
        angularVelocity += (diff * 20 - angularVelocity * 8) * dt
        angle += angularVelocity * dt
        flash *= exp(-dt * 2.2)
    }

    func light(on frame: CGRect, glass: Bool = false) -> Light {
        let unlit = Light(amount: 0, toSun: CGVector(dx: 0, dy: -1), offset: 0)
        guard frame.width > 0, canvas.width > 0 else { return unlit }
        let dx = Double(frame.midX - sun.x)
        let dy = Double(frame.midY - sun.y)
        let length = max(hypot(dx, dy), 1)
        let toSun = CGVector(dx: -dx / length, dy: -dy / length)
        let reach = glass ? Double(frame.width) * 0.5 : 0
        let vx = cos(angle), vy = sin(angle)
        if dy < 0 {
            // Above the opening, follow the reflection of the moving source.
            let shift = dy * vx / max(vy, 0.45) - dx
            let distance = abs(shift) / (reach + 0.27 * Double(canvas.width))
            return Light(amount: pow(max(0, 1 - distance * distance), 2),
                         toSun: toSun, offset: tanh(shift / max(reach, 1)))
        }

        let forward = dx * vx + dy * vy
        guard forward > 0 else { return unlit }
        let across = dx * vy - dy * vx
        let spread = max(forward * width, 0.008 * Double(canvas.height))
        var peak = 0.0
        var moment = 0.0
        var energy = 0.0
        for ray in Self.shafts {
            let delta = ray.slope * spread - across
            let slope = vy - ray.slope * width * vx
            let radius = ray.radius * spread + reach * abs(slope)
            let u = min(1, abs(delta) / radius)
            let power = ray.gain * (1 - u * u * (3 - 2 * u))
            peak = max(peak, power)
            if glass {
                let weight = power * power * ray.gain
                energy += weight
                moment += weight * delta / max(slope, 0.2)
            }
        }
        return Light(amount: min(1, peak * (1 + 0.28 * flash)), toSun: toSun,
                     offset: tanh(moment / max(energy * reach, 0.01)))
    }

    #if DEBUG && targetEnvironment(simulator)
    static func checkLight() {
        let field = SLTyndallField()
        field.resize(CGSize(width: 393, height: 852))
        var crossings = 0
        var inside = false
        for x in 0..<393 {
            let point = CGRect(x: CGFloat(x), y: 384, width: 1, height: 1)
            let lit = field.light(on: point).amount > 0.46
            if lit && !inside { crossings += 1 }
            inside = lit
        }
        precondition(crossings == shafts.count)
        let word = CGRect(x: 24, y: 590, width: 52, height: 32)
        field.attract(to: CGPoint(x: word.midX, y: word.midY))
        for tick in 1...150 { field.step(Double(tick) / 60) }
        precondition(field.light(on: word).amount > 0.9)
    }
    #endif

    private func pickCruise(_ time: TimeInterval) {
        if !anchors.isEmpty, Double.random(in: 0...1) < 0.3, let frame = anchors.values.randomElement() {
            cruisePoint = CGPoint(x: frame.midX, y: frame.midY)
        } else {
            cruisePoint = CGPoint(x: canvas.width * CGFloat.random(in: 0.12...0.88),
                                  y: canvas.height * CGFloat.random(in: 0.62...0.9))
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

/// Cloud-gap sun, dusk grade and crepuscular shafts drawn between the cloud film and the home foreground.
struct SLTyndallLayer: View {
    @Environment(\.colorScheme) private var scheme
    let field: SLTyndallField
    let running: Bool

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !running)) { context in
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
        let warm = Color(red: 1.0, green: 0.975, blue: 0.91)
        let shade = dark ? Color(red: 0.01, green: 0.016, blue: 0.02) : Color(red: 0.08, green: 0.11, blue: 0.13)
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
                .floatArray(SLTyndallField.profile),
                .float((dark ? 0.93 : 1.08) * (1 + 0.18 * field.flash)),
                .color(warm),
                .color(shade),
                .float(dark ? 1.2 : 1.65),
                .float(dark ? 0.45 : 1.0)
            ))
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
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: tyndall?.running != true || reduceTransparency)) { tick in
            let _ = tyndall?.field.step(tick.date.timeIntervalSinceReferenceDate)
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
