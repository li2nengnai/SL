import SwiftUI

/// A folded strip of ink. Only the canvas needs a clock, never the remote viewer.
struct SLRemoteRibbon: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var start = Date()
    @State private var elapsed: TimeInterval = 0
    let paused: Bool

    var body: some View {
        let still = reduced || paused || scene != .active
        ZStack {
            Canvas { context, size in
                let step: CGFloat = 6
                var dots = Path()
                for x in stride(from: step / 2, through: size.width, by: step) {
                    for y in stride(from: step / 2, through: size.height, by: step) {
                        dots.addRect(CGRect(x: x, y: y, width: 1, height: 1))
                    }
                }
                context.fill(dots, with: .color(.primary.opacity(0.08)))
            }
            .mask(
                RadialGradient(colors: [.black, .clear], center: .center,
                               startRadius: 12, endRadius: 186)
            )
            TimelineView(.animation(minimumInterval: 1.0 / 60, paused: still)) { time in
                Canvas { context, size in
                    let seconds = elapsed + (still ? 0 : time.date.timeIntervalSince(start))
                    let phase = 0.7 + seconds * 0.42
                    let scale = min(size.width / 354, size.height / 332)
                    context.translateBy(x: size.width / 2, y: size.height / 2)
                    context.scaleBy(x: scale, y: scale)
                    context.rotate(by: .degrees(-24 + 5 * sin(phase)))
                    var ink = Path()
                    for i in 0..<160 {
                        let t = Double(i) * .pi / 80
                        let x = cos(t), y = sin(t)
                        let twist = 1.5 * t + phase * 0.55
                        let width = cos(twist), rise = sin(twist)
                        let fold = sin(2 * t + phase)
                        let lift = 31 * fold
                        for j in -12...12 {
                            let u = Double(j) / 12
                            let r = 116 + 39 * u * width
                            let px = r * x
                            let py = 0.62 * r * y + lift + 41 * u * rise
                            let d = (1.65 + 0.57 * y + 0.38 * fold) * (1 - 0.48 * u * u)
                            ink.addRect(CGRect(x: px, y: py, width: d, height: d))
                        }
                    }
                    context.fill(ink, with: .color(.primary))
                }
            }
        }
        .onChange(of: still) { _, stopped in
            if stopped { elapsed += Date().timeIntervalSince(start) }
            else { start = Date() }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
