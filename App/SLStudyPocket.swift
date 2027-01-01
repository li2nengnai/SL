import QuartzCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import simd

// MARK: - 1. Reference B Pocket Tones & Exact Analytical Right-Ear Geometry (Spec 7.1, 7.2, 7.4)

enum SLNotePocketTone: String, Equatable, CaseIterable {
    case peach    // #F4C5C4 (light bag)
    case pearl    // #F2F0FA (light bag)
    case wineDark // #321521 (dark bag)

    static func tone(forSubjectID subjectID: Int) -> SLNotePocketTone {
        switch subjectID {
        case 1: return .peach
        case 2: return .pearl
        case 3: return .pearl
        case 4: return .wineDark
        default: return .peach
        }
    }

    var isDark: Bool { self == .wineDark }

    var sRGB: (Double, Double, Double) {
        switch self {
        case .peach:    return (252.0 / 255.0, 213.0 / 255.0, 210.0 / 255.0)
        case .pearl:    return (242.0 / 255.0, 240.0 / 255.0, 250.0 / 255.0)
        case .wineDark: return (50.0 / 255.0, 21.0 / 255.0, 33.0 / 255.0)
        }
    }

    var linearRGB: SIMD3<Float> {
        let c = sRGB
        return SIMD3<Float>(
            Float(SLArchiveOpticalPalette.sRGBToLinear(c.0)),
            Float(SLArchiveOpticalPalette.sRGBToLinear(c.1)),
            Float(SLArchiveOpticalPalette.sRGBToLinear(c.2))
        )
    }

    var color: Color {
        let c = sRGB
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    var primaryInk: Color {
        isDark
            ? Color(red: 247.0 / 255.0, green: 242.0 / 255.0, blue: 244.0 / 255.0)
            : Color(red: 28.0 / 255.0, green: 26.0 / 255.0, blue: 32.0 / 255.0)
    }

    var secondaryInk: Color {
        isDark
            ? Color(red: 235.0 / 255.0, green: 215.0 / 255.0, blue: 222.0 / 255.0).opacity(0.80)
            : Color(red: 72.0 / 255.0, green: 68.0 / 255.0, blue: 78.0 / 255.0).opacity(0.82)
    }
}

enum SLNotePocketGeometry {
    static let referenceCanvasWidth: CGFloat = 357.0
    static let referenceExpandedHeight: CGFloat = 344
    static let referenceCollapsedHeight: CGFloat = 230
    static let referencePocketWidth: CGFloat = 276.0

    static let earRaiseRatio: CGFloat = 0.065
    static let lipTransitionStart: CGFloat = 0.39
    static let lipTransitionEnd: CGFloat = 0.55
    static let lipCornerRatio: CGFloat = 0.065
    static let wallHeightRatio: CGFloat = 0.51
    static let bottomCornerRatio: CGFloat = 0.075
    static let backWallExtraRatio: CGFloat = 0.245

    static let cardWidthAt276: CGFloat = 194.0
    static let cardHeightAt276: CGFloat = 139.0
    static let cardCornerAt276: CGFloat = 10.0

    static let expandOmega: Double = 19.0
    static let expandZeta: Double = 0.76
    static let collapseOmega: Double = 23.0
    static let collapseZeta: Double = 0.88
    static let pullLiftOmega: Double = 17.5
    static let pullLiftZeta: Double = 0.86
    static let reboundOmega: Double = 22.0
    static let reboundZeta: Double = 0.80
    static let expandStaggerSec: Double = 0.024
    static let collapseStaggerSec: Double = 0.018
    static let maxReboundOvershootPt: CGFloat = 3.0

    static let tapLiftPt: CGFloat = 42.0
    static let tapCenterXRetainRatio: CGFloat = 0.16
    static let tapAngleRetainRatio: Double = 0.08
    static let tapLiftScale: CGFloat = 1.045
    static let pullLinearThresholdPt: CGFloat = 68.0
    static let pullRubberGainPt: CGFloat = 14.0
    static let pullVelocityMinPullPt: CGFloat = 42.0
    static let pullVelocityThresholdPtPerSec: CGFloat = 650.0
    static let maxPullBendPt: CGFloat = 3.0

    /// Analytical right-ear lip curve shared verbatim with `App/SLArchive.metal` (`evalRightEarLip`).
    /// Returns `(lipY, dLipDx)` in pocket-local y-down coordinates where `y = 0` is the raised right ear.
    static func lipY(at localX: CGFloat, pocketWidth: CGFloat) -> (y: CGFloat, slope: CGFloat) {
        let w = max(1.0, pocketWidth)
        let earRaise = earRaiseRatio * w
        let t = min(1.0, max(0.0, localX / w))
        if t <= lipTransitionStart {
            return (earRaise, 0.0)
        }
        if t >= lipTransitionEnd {
            return (0.0, 0.0)
        }
        let span = lipTransitionEnd - lipTransitionStart
        let u = (t - lipTransitionStart) / span
        let s = u * u * (3.0 - 2.0 * u)
        let dsdu = 6.0 * u * (1.0 - u)
        return (earRaise * (1.0 - s), -(earRaise * dsdu) / (span * w))
    }

    /// Signed distance to front lip: `< 0` exposed above lip, `>= 0` inside frosted front wall (Spec 7.2).
    static func signedDistanceToLip(
        point: CGPoint,
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat
    ) -> CGFloat {
        let localX = point.x - pocketOriginLT.x
        let localY = point.y - pocketOriginLT.y
        let (ly, slope) = lipY(at: localX, pocketWidth: pocketWidth)
        return (localY - ly) / sqrt(1.0 + slope * slope)
    }

    struct CardPoseTarget: Equatable {
        let restExposePt: CGFloat
        let restOffsetXPt: CGFloat
        let restAngleDeg: Double
        let fanLiftPt: CGFloat
        let fanOffsetXPt: CGFloat
        let fanAngleDeg: Double
    }

    /// Exact Spec 7.4 rest and fan-out pose for card `i` in `0..<count` (up to 5 cards, each strictly distinct).
    static func cardPoseTarget(index: Int, count: Int, scale: CGFloat) -> CardPoseTarget {
        let n = max(1, count)
        let i = min(max(0, index), n - 1)
        let t: Double = (n == 1) ? 0.0 : (2.0 * Double(i) / Double(n - 1) - 1.0)
        let frac: Double = (n == 1) ? 0.5 : (Double(i) / Double(n - 1))

        // The rear cover peeks out above the next one, even before the spring starts.
        let restExpose = CGFloat(66 - 30 * frac) * scale
        let restX = CGFloat(5 * t) * scale
        let restAngle = 1.5 * t

        // Fan-out (Spec 7.4): θ = 13°·t, x = 46·sin(θ)/sin(13°), lift = 78 - 19·t²
        let thetaDeg = 13.0 * t
        let thetaRad = thetaDeg * .pi / 180.0
        let sin13 = sin(13.0 * .pi / 180.0)
        let fanX = CGFloat(46.0 * sin(thetaRad) / max(1e-5, sin13)) * scale
        let fanLift = CGFloat(78.0 - 19.0 * t * t) * scale

        return CardPoseTarget(
            restExposePt: restExpose,
            restOffsetXPt: restX,
            restAngleDeg: restAngle,
            fanLiftPt: fanLift,
            fanOffsetXPt: fanX,
            fanAngleDeg: thetaDeg
        )
    }

    /// Pull-out displacement: 1:1 up to `68pt`, then rubber-band `68 + 14 * (1 - exp(-(u - 68) / 14))` (Spec 7.4).
    static func pullDisplacement(rawUpward u: CGFloat) -> CGFloat {
        let clamped = max(0.0, u)
        if clamped <= pullLinearThresholdPt {
            return clamped
        }
        let excess = clamped - pullLinearThresholdPt
        return pullLinearThresholdPt + pullRubberGainPt * (1.0 - exp(-excess / pullRubberGainPt))
    }

    /// Release decision (Spec 7.4): open selected article once if `u >= 68` or (`u >= 42 && v >= 650 pt/s`).
    static func shouldOpenOnPullRelease(upwardPull u: CGFloat, upwardVelocity v: CGFloat) -> Bool {
        u >= pullLinearThresholdPt || (u >= pullVelocityMinPullPt && v >= pullVelocityThresholdPtPerSec)
    }

    /// Returns a guaranteed tap point inside the exposed upper region of `card` using the exact render matrix.
    static func exposedTapPoint(
        for card: SLPocketRenderCardInput,
        pocketBottomCenter: CGPoint
    ) -> CGPoint {
        let lyFromFoot = card.heightPt * 0.80 * card.scale
        let ca = CGFloat(cos(card.angleRadians))
        let sa = CGFloat(sin(card.angleRadians))
        let rotX = sa * lyFromFoot
        let rotYUp = ca * lyFromFoot
        return CGPoint(
            x: pocketBottomCenter.x + card.xOffsetPt + rotX,
            y: pocketBottomCenter.y - card.liftAboveBottomPt - rotYUp
        )
    }

    /// Reverse-zOrder hit test on exposed card regions above the lip (`d < 0`), using the exact card render matrix (Spec 7.4).
    static func hitTestExposedCard(
        point: CGPoint,
        cards: [SLPocketRenderCardInput],
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat,
        pocketBottomCenter: CGPoint
    ) -> Int? {
        // Occluded region inside/below the front pocket lip NEVER passes through to cards
        if signedDistanceToLip(point: point, pocketOriginLT: pocketOriginLT, pocketWidth: pocketWidth) >= 0 {
            return nil
        }

        let frontToBack = cards.sorted { $0.zOrder > $1.zOrder }
        for card in frontToBack {
            let dx = point.x - (pocketBottomCenter.x + card.xOffsetPt)
            let dyUp = (pocketBottomCenter.y - card.liftAboveBottomPt) - point.y
            let ca = CGFloat(cos(card.angleRadians))
            let sa = CGFloat(sin(card.angleRadians))
            // Inverse of `(rotX = ca*lx + sa*ly, rotYUp = -sa*lx + ca*ly)`
            let lx = ca * dx - sa * dyUp
            let lyFromFoot = sa * dx + ca * dyUp
            let halfW = card.widthPt * 0.5 * card.scale + 4.0
            let fullH = card.heightPt * card.scale + 4.0
            if abs(lx) <= halfW && lyFromFoot >= -4.0 && lyFromFoot <= fullH {
                return card.articleID
            }
        }
        return nil
    }
}

/// Sculpted right-ear pocket contour sharing `SLNotePocketGeometry.lipY` verbatim (Spec 7.2).
struct SLPocketShape: InsettableShape {
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> SLPocketShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func lipPath(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let w = max(1.0, r.width)
        let h = max(1.0, r.height)
        let earRaise = min(w * SLNotePocketGeometry.earRaiseRatio, h * 0.25)
        let lipR = min(w * SLNotePocketGeometry.lipCornerRatio, w * 0.14, max(4, (h - earRaise) * 0.35))
        let tStartX = r.minX + w * SLNotePocketGeometry.lipTransitionStart
        let tEndX = r.minX + w * SLNotePocketGeometry.lipTransitionEnd

        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY + earRaise + lipR))
        path.addQuadCurve(
            to: CGPoint(x: r.minX + lipR, y: r.minY + earRaise),
            control: CGPoint(x: r.minX, y: r.minY + earRaise)
        )
        path.addLine(to: CGPoint(x: max(r.minX + lipR, tStartX), y: r.minY + earRaise))
        // Smooth S-curve lifting from left shoulder (t=0.39) to raised right ear (t=0.55)
        let steps = 16
        for step in 1...steps {
            let frac = CGFloat(step) / CGFloat(steps)
            let localX = (tStartX - r.minX) + (tEndX - tStartX) * frac
            let (ly, _) = SLNotePocketGeometry.lipY(at: localX, pocketWidth: w)
            path.addLine(to: CGPoint(x: r.minX + localX, y: r.minY + ly))
        }
        path.addLine(to: CGPoint(x: max(tEndX, r.maxX - lipR), y: r.minY))
        path.addQuadCurve(
            to: CGPoint(x: r.maxX, y: r.minY + lipR),
            control: CGPoint(x: r.maxX, y: r.minY)
        )
        return path
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let w = max(1.0, r.width)
        let h = max(1.0, r.height)
        let botR = min(max(0, w * SLNotePocketGeometry.bottomCornerRatio - insetAmount), w * 0.40, h * 0.40)

        var path = lipPath(in: rect)
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - botR))
        path.addQuadCurve(to: CGPoint(x: r.maxX - botR, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + botR, y: r.maxY))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - botR), control: CGPoint(x: r.minX, y: r.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - 2. Procedural 3-Layer Editorial Note Cover Renderer (Spec 7.1 — Zero Fake Bars)

@MainActor
enum SLNoteCoverRenderer {
    /// Generates a rich 3-layer cover (`large color field + structural motif + local bright highlight + crisp title`)
    /// uniquely seeded per `(articleID, subjectID, title)` or renders a diagnostic left/right split cover for Spec 7.3 checks.
    static func renderUIImage(
        articleID: Int,
        subjectID: Int,
        title: String,
        indexBadge: String,
        sizePt: CGSize,
        scale: CGFloat,
        diagnosticSplitColors: (UIColor, UIColor)? = nil
    ) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = max(1.0, scale)
        fmt.opaque = true
        fmt.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: sizePt, format: fmt)

        return renderer.image { context in
            let cg = context.cgContext
            let rect = CGRect(origin: .zero, size: sizePt)

            if let (leftCol, rightCol) = diagnosticSplitColors {
                cg.setFillColor(leftCol.cgColor)
                cg.fill(CGRect(x: 0, y: 0, width: sizePt.width * 0.5, height: sizePt.height))
                cg.setFillColor(rightCol.cgColor)
                cg.fill(CGRect(x: sizePt.width * 0.5, y: 0, width: sizePt.width * 0.5, height: sizePt.height))
                return
            }

            let seed = abs(articleID &* 2654435761 ^ (subjectID &* 97))
            let phase = CGFloat(seed % 100) / 100.0
            let slot = Int(indexBadge) ?? 1
            cg.saveGState()
            cg.scaleBy(x: rect.width / 194, y: rect.height / 139)
            let art = CGRect(x: 0, y: 0, width: 194, height: 139)
            switch (subjectID, slot) {
            case (4, _):
                drawNight(in: cg, rect: art, phase: phase, rain: slot.isMultiple(of: 2) || slot == 5)
            case (1, 5), (2, 3), (2, 5):
                drawIris(in: cg, rect: art, phase: phase)
            case (3, 3...), (2, 4):
                drawWaves(in: cg, rect: art, phase: phase)
            case (1, 2...), (2, 2):
                drawMountains(in: cg, rect: art, phase: phase)
            default:
                drawCustomCover(in: cg, rect: art, phase: phase)
            }

            drawCoverTypography(
                in: cg,
                rect: art,
                title: title,
                indexBadge: indexBadge
            )
            cg.restoreGState()
        }
    }

    private static func drawMountains(in cg: CGContext, rect: CGRect, phase: CGFloat) {
        let dusk = UIColor(red: 0.99, green: 0.66, blue: 0.48, alpha: 1)
        let night = UIColor(red: 0.17, green: 0.11, blue: 0.21, alpha: 1)
        drawLinearFill(cg, rect: rect, top: night, bottom: dusk)
        let sun = CGPoint(x: 50 + 94 * phase, y: 43)
        drawRadialSpot(cg, center: sun, radius: 102, color: dusk, alpha: 1)
        cg.setFillColor(UIColor(red: 1, green: 0.91, blue: 0.72, alpha: 1).cgColor)
        cg.fillEllipse(in: CGRect(x: sun.x - 9, y: sun.y - 9, width: 18, height: 18))
        for i in 0..<6 {
            let layer = CGFloat(i)
            cg.move(to: CGPoint(x: 0, y: rect.maxY))
            for step in 0...194 {
                let x = CGFloat(step)
                let u = 0.044 * x + layer * 1.7 + phase * 4
                let ridge = 13 * sin(u) + 3 * cos(3.2 * u) + sin(13 * u)
                cg.addLine(to: CGPoint(x: x, y: 59 + layer * 11 + ridge))
            }
            cg.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            cg.setFillColor(night.withAlphaComponent(0.30 + 0.12 * layer).cgColor)
            cg.fillPath()
        }
    }

    private static func drawIris(in cg: CGContext, rect: CGRect, phase: CGFloat) {
        let indigo = UIColor(red: 0.12, green: 0.08, blue: 0.32, alpha: 1)
        let lavender = UIColor(red: 0.77, green: 0.70, blue: 0.92, alpha: 1)
        drawLinearFill(cg, rect: rect, top: lavender, bottom: indigo)
        cg.translateBy(x: 115 + 30 * phase, y: 76)
        for petal in 0..<7 {
            cg.saveGState()
            cg.rotate(by: CGFloat(petal) * 0.90 + phase)
            let len: CGFloat = petal.isMultiple(of: 2) ? 83 : 57
            cg.move(to: .zero)
            cg.addCurve(to: CGPoint(x: -22, y: -len), control1: CGPoint(x: -2, y: -35),
                        control2: CGPoint(x: -48, y: -48))
            cg.addCurve(to: CGPoint(x: 27, y: -len + 10), control1: CGPoint(x: 2, y: -len + 9),
                        control2: CGPoint(x: 16, y: -len - 18))
            cg.addCurve(to: .zero, control1: CGPoint(x: 38, y: -34), control2: CGPoint(x: 8, y: -39))
            cg.clip()
            cg.setFillColor(indigo.cgColor)
            cg.fill(CGRect(x: -50, y: -104, width: 100, height: 105))
            drawRadialSpot(cg, center: CGPoint(x: -15, y: -49), radius: 44, color: lavender, alpha: 0.67)
            cg.setLineWidth(0.38)
            for vein in -22...22 {
                let x = CGFloat(vein)
                cg.move(to: .zero)
                cg.addCurve(to: CGPoint(x: x * 2, y: -len - 6), control1: CGPoint(x: x * 0.35, y: -36),
                            control2: CGPoint(x: x * 2 + 9, y: -38))
            }
            cg.setStrokeColor(lavender.withAlphaComponent(0.54).cgColor)
            cg.strokePath()
            cg.restoreGState()
        }
        drawRadialSpot(cg, center: .zero, radius: 24, color: UIColor(red: 1, green: 0.80, blue: 0.35, alpha: 1), alpha: 1)
    }

    private static func drawWaves(in cg: CGContext, rect: CGRect, phase: CGFloat) {
        let ivory = UIColor(red: 1, green: 0.9, blue: 0.72, alpha: 1)
        let navy = UIColor(red: 0.045, green: 0.16, blue: 0.30, alpha: 1)
        drawLinearFill(cg, rect: rect, top: ivory, bottom: UIColor(red: 0.77, green: 0.16, blue: 0.08, alpha: 1))
        cg.setFillColor(UIColor(red: 0.82, green: 0.19, blue: 0.10, alpha: 1).cgColor)
        cg.fillEllipse(in: CGRect(x: 119, y: 18, width: 55, height: 55))
        for row in 0..<52 {
            let k = CGFloat(row)
            for step in 0...97 {
                let x = CGFloat(step) * 2
                let a = x * 0.043 + k * 0.055 + phase
                let crest = 20 * cos(a) + 7 * sin(2 * a + 0.4)
                let point = CGPoint(x: x, y: 59 + k * 2.1 + crest)
                if step == 0 { cg.move(to: point) } else { cg.addLine(to: point) }
            }
            let foam = row % 12 < 2
            cg.setStrokeColor((foam ? ivory : navy).cgColor)
            cg.setLineWidth(foam ? 1.7 : 3.5)
            cg.strokePath()
        }
    }

    private static func drawNight(in cg: CGContext, rect: CGRect, phase: CGFloat, rain: Bool) {
        let ink = UIColor(red: 0.05, green: 0.042, blue: 0.083, alpha: 1)
        let amber = UIColor(red: 1, green: 0.49, blue: 0.13, alpha: 1)
        let red = UIColor(red: 0.94, green: 0.064, blue: 0.22, alpha: 1)
        let blue = UIColor(red: 0.18, green: 0.77, blue: 0.86, alpha: 1)
        drawLinearFill(cg, rect: rect, top: UIColor(red: 0.06, green: 0.13, blue: 0.19, alpha: 1), bottom: ink)
        for i in 0..<10 {
            let x = CGFloat(i) * 21 + 5 * sin(CGFloat(i) * 8 + phase)
            let y = 50 + 15 * cos(CGFloat(i) + phase * 5)
            let color = rain ? (i % 3 == 0 ? blue : red) : amber
            drawRadialSpot(cg, center: CGPoint(x: x, y: y), radius: 29, color: color, alpha: 0.64)
            cg.setFillColor(color.cgColor)
            if rain {
                cg.fillEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
            } else {
                for slat in 0..<4 {
                    cg.fill(CGRect(x: x + CGFloat(slat * 3), y: y - 6, width: 2, height: 19))
                }
            }
            for j in 0..<40 {
                let k = CGFloat(j)
                let ripple = sin(k * 8.7 + x)
                let width = 1 + abs(ripple) * 7
                cg.setFillColor(color.withAlphaComponent(0.36 + 0.32 * ripple).cgColor)
                cg.fill(CGRect(x: x + ripple * 3, y: 81 + k * 1.4, width: width, height: 0.85))
            }
        }
        if rain {
            cg.setLineWidth(0.42)
            for i in 0..<130 {
                let x = CGFloat(i) * 1.6
                let y = 60 + 68 * cos(x * 21)
                cg.move(to: CGPoint(x: x, y: y))
                cg.addLine(to: CGPoint(x: x - 6, y: y + 44))
            }
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.29).cgColor)
            cg.strokePath()
        }
    }

    private static func drawCustomCover(in cg: CGContext, rect: CGRect, phase: CGFloat) {
        let c1 = UIColor(red: 0.34, green: 0.56, blue: 0.48, alpha: 1)
        let c2 = UIColor(red: 0.18, green: 0.34, blue: 0.32, alpha: 1)
        let glow = UIColor(red: 0.95, green: 0.84, blue: 0.58, alpha: 1)
        drawLinearFill(cg, rect: rect, top: c1, bottom: c2)
        drawRadialSpot(cg, center: CGPoint(x: rect.width * (0.3 + 0.4 * phase), y: rect.height * 0.28), radius: rect.width * 0.45, color: glow, alpha: 0.65)
        cg.setStrokeColor(UIColor.white.withAlphaComponent(0.20).cgColor)
        cg.setLineWidth(1.0)
        cg.stroke(rect.insetBy(dx: 10, dy: 10))
    }

    private static func drawLinearFill(_ cg: CGContext, rect: CGRect, top: UIColor, bottom: UIColor) {
        let colors = [top.cgColor, bottom.cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: rect.width, y: rect.height), options: [])
        }
    }

    private static func drawRadialSpot(_ cg: CGContext, center: CGPoint, radius: CGFloat, color: UIColor, alpha: CGFloat) {
        let colors = [color.withAlphaComponent(alpha).cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            cg.drawRadialGradient(grad, startCenter: center, startRadius: 2, endCenter: center, endRadius: radius, options: [])
        }
    }

    private static func drawCoverTypography(
        in cg: CGContext,
        rect: CGRect,
        title: String,
        indexBadge: String
    ) {
        // Subtle top legibility scrim so white cover title stays readable over bright spots
        let scrimColors = [UIColor.black.withAlphaComponent(0.54).cgColor, UIColor.black.withAlphaComponent(0.0).cgColor] as CFArray
        if let scrim = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: scrimColors, locations: [0, 1]) {
            cg.drawLinearGradient(scrim, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: rect.height * 0.56), options: [])
        }

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 9, weight: .medium),
            .foregroundColor: UIColor.white.withAlphaComponent(0.92)
        ]
        (indexBadge as NSString).draw(at: CGPoint(x: rect.maxX - 24, y: 10), withAttributes: badgeAttrs)

        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.lineBreakMode = .byTruncatingTail
        titleParagraph.lineSpacing = 1.5
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: UIColor.white,
            .paragraphStyle: titleParagraph
        ]
        let titleRect = CGRect(x: 10, y: 8, width: rect.width - 43, height: 32)
        (title as NSString).draw(in: titleRect, withAttributes: titleAttrs)
    }
}

// MARK: - 3. Exposed-Card Vertical Pull Gesture Recognizer (7pt / 1.25x Upward Lock, Spec 7.4)

final class SLVerticalCardPullGestureRecognizer: UIPanGestureRecognizer {
    var canStartAt: ((CGPoint) -> Bool)?
    private(set) var initialTouchLocation: CGPoint = .zero
    private var axisLocked = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        axisLocked = false
        if let touch = touches.first {
            initialTouchLocation = touch.location(in: view)
            if let canStartAt, !canStartAt(initialTouchLocation) {
                state = .failed
                return
            }
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard !axisLocked, state == .possible, let touch = touches.first else { return }
        let current = touch.location(in: view)
        let dx = current.x - initialTouchLocation.x
        let dy = current.y - initialTouchLocation.y
        let distance = hypot(dx, dy)
        guard distance >= 7.0 else { return }
        let upward = -dy
        if upward >= 1.25 * abs(dx) {
            axisLocked = true
            state = .began
        } else {
            state = .failed
        }
    }

    override func reset() {
        axisLocked = false
        initialTouchLocation = .zero
        super.reset()
    }
}

// MARK: - 4. Single-Clock Analytic Spring Pocket Controller (Zero Stacked Task.sleep, Spec 6.1 & 7.4)

@MainActor
private final class SLPocketDisplayLinkProxy: NSObject {
    weak var owner: SLNotePocketController?

    init(owner: SLNotePocketController) {
        self.owner = owner
    }

    @objc func step(_ link: CADisplayLink) {
        owner?.advanceClock(to: link.targetTimestamp)
    }
}

@MainActor
final class SLNotePocketController: ObservableObject {
    struct CardAnimState: Equatable {
        var expand: Double = 0.0         // 0 collapsed -> 1 fanned
        var expandVel: Double = 0.0
        var lift: Double = 0.0           // 0 in fan -> 1 tap-lifted (+42pt, centered 45%, 1.045x)
        var liftVel: Double = 0.0
        var pullPt: Double = 0.0         // interactive upward pull displacement (pt)
        var pullVel: Double = 0.0
        var zPromoted: Bool = false
    }

    @Published private(set) var isExpanded: Bool = false
    @Published private(set) var liftedArticleID: Int? = nil
    @Published private(set) var pullingArticleID: Int? = nil
    @Published private(set) var cardStates: [Int: CardAnimState] = [:] // keyed strictly by Article.id
    @Published private(set) var isAnimating: Bool = false

    private var orderedArticleIDs: [Int] = []
    private var expandSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private var liftSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private var pullSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private let displayLinkHandle = SLArchiveDisplayLinkHandle()

    func syncArticles(_ articles: [Article]) {
        let ids = articles.prefix(5).map(\.id)
        if ids == orderedArticleIDs { return }
        orderedArticleIDs = ids
        var next: [Int: CardAnimState] = [:]
        for id in ids {
            next[id] = cardStates[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
        }
        cardStates = next
        if let lifted = liftedArticleID, !ids.contains(lifted) {
            liftedArticleID = nil
        }
        if let pulling = pullingArticleID, !ids.contains(pulling) {
            pullingArticleID = nil
        }
    }

    func setExpanded(
        _ expanded: Bool,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        if !expanded {
            liftedArticleID = nil
            pullingArticleID = nil
            pullSprings.removeAll()
        }
        isExpanded = expanded
        let target: Double = expanded ? 1.0 : 0.0
        let count = orderedArticleIDs.count

        if reduceMotion {
            stopClock()
            expandSprings.removeAll()
            liftSprings.removeAll()
            pullSprings.removeAll()
            for id in orderedArticleIDs {
                var st = cardStates[id] ?? CardAnimState()
                st.expand = target
                st.expandVel = 0
                st.lift = 0
                st.liftVel = 0
                st.pullPt = 0
                st.pullVel = 0
                st.zPromoted = false
                cardStates[id] = st
            }
            return
        }

        let omega = expanded ? SLNotePocketGeometry.expandOmega : SLNotePocketGeometry.collapseOmega
        let zeta = expanded ? SLNotePocketGeometry.expandZeta : SLNotePocketGeometry.collapseZeta
        let stepDelay = expanded ? SLNotePocketGeometry.expandStaggerSec : SLNotePocketGeometry.collapseStaggerSec

        for (idx, id) in orderedArticleIDs.enumerated() {
            let st = cardStates[id] ?? CardAnimState()
            let orderIdx = expanded ? idx : max(0, count - 1 - idx)
            let delay = Double(orderIdx) * stepDelay
            expandSprings[id] = (
                SLArchiveSpring(omega: omega, zeta: zeta, initialPosition: st.expand, initialVelocity: st.expandVel, target: target),
                now + delay
            )
            if !expanded && (st.lift > 0.001 || st.pullPt > 0.001) {
                liftSprings[id] = (
                    SLArchiveSpring(omega: SLNotePocketGeometry.reboundOmega, zeta: SLNotePocketGeometry.reboundZeta, initialPosition: st.lift, initialVelocity: st.liftVel, target: 0.0),
                    now
                )
                pullSprings[id] = (
                    SLArchiveSpring(omega: SLNotePocketGeometry.reboundOmega, zeta: SLNotePocketGeometry.reboundZeta, initialPosition: st.pullPt, initialVelocity: st.pullVel, target: 0.0),
                    now
                )
            }
        }
        startClock()
    }

    /// Tap a card while expanded: first tap lifts it (+42pt); tapping already-lifted card returns `true` to open article (Spec 7.4).
    @discardableResult
    func tapCard(
        articleID: Int,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) -> Bool {
        guard isExpanded, orderedArticleIDs.contains(articleID) else { return false }
        if liftedArticleID == articleID {
            return true
        }
        let previous = liftedArticleID
        liftedArticleID = articleID

        if reduceMotion {
            if let prev = previous, var prevSt = cardStates[prev] {
                prevSt.lift = 0; prevSt.liftVel = 0; prevSt.zPromoted = false
                cardStates[prev] = prevSt
            }
            var st = cardStates[articleID] ?? CardAnimState(expand: 1.0)
            st.lift = 1.0; st.liftVel = 0; st.zPromoted = true
            cardStates[articleID] = st
            return false
        }

        if let prev = previous {
            let prevSt = cardStates[prev] ?? CardAnimState(expand: 1.0)
            liftSprings[prev] = (
                SLArchiveSpring(omega: SLNotePocketGeometry.reboundOmega, zeta: SLNotePocketGeometry.reboundZeta, initialPosition: prevSt.lift, initialVelocity: prevSt.liftVel, target: 0.0),
                now
            )
        }
        let st = cardStates[articleID] ?? CardAnimState(expand: 1.0)
        liftSprings[articleID] = (
            SLArchiveSpring(omega: SLNotePocketGeometry.pullLiftOmega, zeta: SLNotePocketGeometry.pullLiftZeta, initialPosition: st.lift, initialVelocity: st.liftVel, target: 1.0),
            now
        )
        startClock()
        return false
    }

    func dropLiftedCard(reduceMotion: Bool, now: CFTimeInterval = CACurrentMediaTime()) {
        guard let lifted = liftedArticleID else { return }
        liftedArticleID = nil
        if reduceMotion {
            if var st = cardStates[lifted] {
                st.lift = 0; st.liftVel = 0; st.zPromoted = false
                cardStates[lifted] = st
            }
            return
        }
        let st = cardStates[lifted] ?? CardAnimState(expand: 1.0)
        liftSprings[lifted] = (
            SLArchiveSpring(omega: SLNotePocketGeometry.reboundOmega, zeta: SLNotePocketGeometry.reboundZeta, initialPosition: st.lift, initialVelocity: st.liftVel, target: 0.0),
            now
        )
        startClock()
    }

    func beginPull(articleID: Int) {
        guard isExpanded, orderedArticleIDs.contains(articleID) else { return }
        pullSprings.removeValue(forKey: articleID)
        pullingArticleID = articleID
        var st = cardStates[articleID] ?? CardAnimState(expand: 1.0)
        st.pullVel = 0
        cardStates[articleID] = st
    }

    func updatePull(articleID: Int, rawUpwardPt: CGFloat, upwardVelocity: CGFloat) {
        guard pullingArticleID == articleID else { return }
        let disp = Double(SLNotePocketGeometry.pullDisplacement(rawUpward: rawUpwardPt))
        var st = cardStates[articleID] ?? CardAnimState(expand: 1.0)
        st.pullPt = disp
        st.pullVel = Double(upwardVelocity)
        // Promote Z-order only after clearing neighbors (~18pt lift) (Spec 7.4)
        if disp >= 18.0 {
            st.zPromoted = true
        }
        cardStates[articleID] = st
    }

    /// Returns `true` if release meets threshold (`u >= 68` or `u >= 42 && v >= 650`) and should open `articleID` ONCE.
    @discardableResult
    func endPull(
        articleID: Int,
        rawUpwardPt: CGFloat,
        upwardVelocity: CGFloat,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) -> Bool {
        guard pullingArticleID == articleID else { return false }
        pullingArticleID = nil
        let shouldOpen = SLNotePocketGeometry.shouldOpenOnPullRelease(upwardPull: rawUpwardPt, upwardVelocity: upwardVelocity)
        let st = cardStates[articleID] ?? CardAnimState(expand: 1.0)
        if reduceMotion {
            var next = st
            next.pullPt = 0; next.pullVel = 0
            if liftedArticleID != articleID { next.zPromoted = false }
            cardStates[articleID] = next
        } else {
            pullSprings[articleID] = (
                SLArchiveSpring(
                    omega: SLNotePocketGeometry.reboundOmega,
                    zeta: SLNotePocketGeometry.reboundZeta,
                    initialPosition: st.pullPt,
                    initialVelocity: shouldOpen ? 0.0 : min(420.0, Double(upwardVelocity)),
                    target: 0.0
                ),
                now
            )
            startClock()
        }
        return shouldOpen
    }

    func pause() {
        stopClock()
        expandSprings.removeAll()
        liftSprings.removeAll()
        pullSprings.removeAll()
        pullingArticleID = nil
        for id in orderedArticleIDs {
            var st = cardStates[id] ?? CardAnimState()
            st.expand = isExpanded ? 1.0 : 0.0
            st.expandVel = 0
            st.lift = (liftedArticleID == id) ? 1.0 : 0.0
            st.liftVel = 0
            st.pullPt = 0
            st.pullVel = 0
            st.zPromoted = (liftedArticleID == id)
            cardStates[id] = st
        }
    }

    /// Deterministic clock advancement driven by `CADisplayLink` and directly testable in `Check.swift`.
    func advanceClock(to timestamp: CFTimeInterval) {
        var keepRunning = false
        var updated = cardStates

        for (id, entry) in Array(expandSprings) {
            let elapsed = timestamp - entry.start
            if elapsed < 0 {
                keepRunning = true
                continue
            }
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState()
            st.expand = max(0.0, min(1.12, sample.position))
            st.expandVel = sample.velocity
            if abs(sample.position - entry.spring.target) < 0.003 && abs(sample.velocity) < 0.03 {
                st.expand = entry.spring.target
                st.expandVel = 0
                expandSprings.removeValue(forKey: id)
            } else {
                keepRunning = true
            }
            updated[id] = st
        }

        for (id, entry) in Array(liftSprings) {
            let elapsed = max(0.0, timestamp - entry.start)
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            st.lift = max(0.0, min(1.07, sample.position))
            st.liftVel = sample.velocity
            // Promote Z-order cleanly after clearing neighbors on rise; demote near rest
            if entry.spring.target > 0.5 && st.lift >= 0.42 {
                st.zPromoted = true
            } else if entry.spring.target < 0.5 && st.lift <= 0.12 {
                st.zPromoted = false
            }
            if abs(sample.position - entry.spring.target) < 0.003 && abs(sample.velocity) < 0.03 {
                st.lift = entry.spring.target
                st.liftVel = 0
                st.zPromoted = (entry.spring.target > 0.5)
                liftSprings.removeValue(forKey: id)
            } else {
                keepRunning = true
            }
            updated[id] = st
        }

        for (id, entry) in Array(pullSprings) {
            let elapsed = max(0.0, timestamp - entry.start)
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            // Spec 6.1: rebound max overshoot <= 3pt
            st.pullPt = max(-Double(SLNotePocketGeometry.maxReboundOvershootPt), sample.position)
            st.pullVel = sample.velocity
            if abs(sample.position - entry.spring.target) < 0.12 && abs(sample.velocity) < 0.8 {
                st.pullPt = 0
                st.pullVel = 0
                if liftedArticleID != id {
                    st.zPromoted = false
                }
                pullSprings.removeValue(forKey: id)
            } else {
                keepRunning = true
            }
            updated[id] = st
        }

        cardStates = updated
        if !keepRunning && expandSprings.isEmpty && liftSprings.isEmpty && pullSprings.isEmpty {
            stopClock()
        }
    }

    /// Builds exact render card descriptors shared by Metal GPU passes, hit-testing, and SwiftUI fallback.
    func buildRenderCards(
        articles: [Article],
        pocketWidthPt: CGFloat,
        diagnosticSplitColors: (UIColor, UIColor)? = nil
    ) -> [SLPocketRenderCardInput] {
        let visible = Array(articles.prefix(5))
        let scale = pocketWidthPt / SLNotePocketGeometry.referencePocketWidth
        let wallH = pocketWidthPt * SLNotePocketGeometry.wallHeightRatio
        let cardW = SLNotePocketGeometry.cardWidthAt276 * scale
        let cardH = SLNotePocketGeometry.cardHeightAt276 * scale
        let lipMidY = pocketWidthPt * SLNotePocketGeometry.earRaiseRatio * 0.5

        return visible.enumerated().map { idx, article in
            let pose = SLNotePocketGeometry.cardPoseTarget(index: idx, count: visible.count, scale: scale)
            let st = cardStates[article.id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            let expT = CGFloat(st.expand)
            let liftT = CGFloat(st.lift)
            let pullPt = CGFloat(st.pullPt)

            // Base foot elevation so card top peeks `restExposePt` above front lip at rest, rising smoothly by `fanLiftPt`
            let restFootAboveBottom = max(3 * scale, wallH - lipMidY + pose.restExposePt - cardH)
            let fanFoot = wallH - lipMidY + 38 * scale + pose.fanLiftPt - cardH
            let fanFootAboveBottom = restFootAboveBottom + (fanFoot - restFootAboveBottom) * expT
            let tapLiftAdd = SLNotePocketGeometry.tapLiftPt * scale * liftT

            let centering = max(liftT, SLStudyLaunchGeometry.smoothstep(edge0: 0, edge1: SLNotePocketGeometry.pullLinearThresholdPt, x: pullPt))
            let rawX = pose.restOffsetXPt + (pose.fanOffsetXPt - pose.restOffsetXPt) * expT
            let finalX = rawX * (1 - (1 - SLNotePocketGeometry.tapCenterXRetainRatio) * centering)

            let rawAngleDeg = pose.restAngleDeg + (pose.fanAngleDeg - pose.restAngleDeg) * Double(expT)
            let finalAngleDeg = rawAngleDeg * (1 - (1 - SLNotePocketGeometry.tapAngleRetainRatio) * Double(centering))

            let finalScale = 1.0 + (SLNotePocketGeometry.tapLiftScale - 1.0) * liftT
            let bendPt = min(SLNotePocketGeometry.maxPullBendPt * scale, max(0, pullPt / SLNotePocketGeometry.pullLinearThresholdPt) * SLNotePocketGeometry.maxPullBendPt * scale)
            let rank = pullingArticleID == article.id ? 60 : (liftedArticleID == article.id ? 40 : (st.zPromoted ? 20 : 0))
            let zOrder = Double(rank + idx)

            return SLPocketRenderCardInput(
                articleID: article.id,
                subjectID: article.subject_id,
                title: article.title,
                indexBadge: String(format: "%02d", idx + 1),
                xOffsetPt: finalX,
                liftAboveBottomPt: fanFootAboveBottom + tapLiftAdd + pullPt,
                angleRadians: finalAngleDeg * .pi / 180.0,
                scale: finalScale,
                widthPt: cardW,
                heightPt: cardH,
                topBendPt: bendPt,
                isLifted: st.lift > 0.5 || pullingArticleID == article.id,
                zOrder: zOrder,
                diagnosticSplitColors: diagnosticSplitColors
            )
        }
    }

    private func startClock() {
        guard displayLinkHandle.link == nil else { return }
        let proxy = SLPocketDisplayLinkProxy(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(SLPocketDisplayLinkProxy.step(_:)))
        let maxFPS = Float(max(60, UIScreen.main.maximumFramesPerSecond))
        if ProcessInfo.processInfo.isLowPowerModeEnabled || maxFPS <= 60 {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        } else {
            let cap = min(120, maxFPS)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, cap), maximum: cap, preferred: cap)
        }
        link.add(to: .main, forMode: .common)
        displayLinkHandle.link = link
        isAnimating = true
    }

    private func stopClock() {
        displayLinkHandle.invalidate()
        isAnimating = false
    }
}

// MARK: - 5. Subject Note Pocket Shelf & Single-Active-MTKView Card Host (Spec 7.1–7.4)

struct SLNotePocketGroup: Identifiable, Equatable {
    let subjectID: Int
    let title: String
    let tone: SLNotePocketTone
    let totalCount: Int
    let previewArticles: [Article]
    var isTopic: Bool = false

    var countLabel: String { "\(totalCount) " + (isTopic ? "个专题" : "篇笔记") }
    var id: Int { subjectID }

    static func == (lhs: SLNotePocketGroup, rhs: SLNotePocketGroup) -> Bool {
        lhs.subjectID == rhs.subjectID &&
            lhs.title == rhs.title &&
            lhs.tone == rhs.tone &&
        lhs.totalCount == rhs.totalCount && lhs.isTopic == rhs.isTopic &&
            lhs.previewArticles.map(\.id) == rhs.previewArticles.map(\.id) &&
            lhs.previewArticles.map(\.title) == rhs.previewArticles.map(\.title)
    }
}

struct SLNotePocketShelfView: View {
    let groups: [SLNotePocketGroup]
    @Binding var expandedSubjectID: Int?
    let onOpenArticle: (Article) -> Void

    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let single = groups.count == 1
        let rows = CGFloat(groups.count + 1) * 0.5
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 12) {
                    ForEach(groups) { group in
                        pocket(group, width: SLNotePocketGeometry.referenceCanvasWidth)
                    }
                }
                .padding(.horizontal, 16)
            } else {
                GeometryReader { geo in
                    let width = geo.size.width / (single ? 1 : 2)
                    let pitch = width * 0.97
                    ZStack(alignment: .topLeading) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            let column = CGFloat(index % 2)
                            pocket(group, width: width)
                                .frame(width: width, height: pitch, alignment: .bottom)
                                .position(x: (column + 0.5) * width, y: CGFloat(index + 1) * pitch / 2)
                                .zIndex(expandedSubjectID == group.subjectID ? 1 : 0)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
                .aspectRatio((single ? 1 : 2) / (rows * 0.97), contentMode: .fit)
                .frame(maxWidth: single ? 357 : 714)
                .frame(maxWidth: .infinity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-pocket-shelf")
    }

    private func pocket(_ group: SLNotePocketGroup, width: CGFloat) -> some View {
        SLNotePocketUnitView(
            group: group,
            canvasWidth: width,
            isExpanded: expandedSubjectID == group.subjectID,
            lowPower: lowPower,
            onToggleExpand: {
                expandedSubjectID = expandedSubjectID == group.subjectID ? nil : group.subjectID
            },
            onOpenArticle: onOpenArticle
        )
    }
}

private struct SLNotePocketUnitView: View {
    let group: SLNotePocketGroup
    let canvasWidth: CGFloat
    let isExpanded: Bool
    let lowPower: Bool
    let onToggleExpand: () -> Void
    let onOpenArticle: (Article) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var controller = SLNotePocketController()
    @State private var liveMetalMounted = false

    private var usesMetalPocket: Bool {
        SLArchiveMetalContext.shared.isPocketAvailable && !reduceTransparency
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityPocketBody
            } else {
                interactivePocketBody
            }
        }
        .onAppear {
            controller.syncArticles(group.previewArticles)
            if isExpanded {
                liveMetalMounted = true
                controller.setExpanded(true, reduceMotion: true)
            }
        }
        .onChange(of: group.previewArticles.map(\.id)) { _, _ in
            controller.syncArticles(group.previewArticles)
        }
        .onChange(of: isExpanded) { _, expanded in
            if expanded {
                liveMetalMounted = true
            }
            controller.setExpanded(expanded, reduceMotion: reduceMotion)
            if !expanded && reduceMotion {
                liveMetalMounted = false
            }
        }
        .onChange(of: controller.isAnimating) { _, animating in
            if !animating && !isExpanded {
                liveMetalMounted = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                controller.pause()
            }
        }
        .onDisappear {
            controller.pause()
            if !isExpanded {
                liveMetalMounted = false
            }
        }
    }

    private var interactivePocketBody: some View {
        let canvasW = canvasWidth
        let scale = min(1.0, canvasW / SLNotePocketGeometry.referenceCanvasWidth)
        let pocketW = SLNotePocketGeometry.referencePocketWidth * scale
        let wallH = pocketW * SLNotePocketGeometry.wallHeightRatio
        let collapsedH = SLNotePocketGeometry.referenceCollapsedHeight * scale
        let expandedH = SLNotePocketGeometry.referenceExpandedHeight * scale
        let targetH = (liveMetalMounted || isExpanded) ? expandedH + 90 : collapsedH
        let bottomPad: CGFloat = 10.0 * scale
        let pocketBottomCenter = CGPoint(x: canvasW * 0.5, y: targetH - bottomPad)
        let pocketOriginLT = CGPoint(x: pocketBottomCenter.x - pocketW * 0.5, y: pocketBottomCenter.y - wallH)
        let renderCards = controller.buildRenderCards(articles: group.previewArticles, pocketWidthPt: pocketW)
        let activePullLift: CGFloat = {
            if let pid = controller.pullingArticleID, let st = controller.cardStates[pid] {
                return CGFloat(max(0, st.pullPt))
            }
            return 0
        }()
        let renderFrame = SLPocketRenderFrame(
            canvasSizePt: CGSize(width: canvasW, height: targetH),
            pocketWidthPt: pocketW,
            pocketBottomCenterPt: pocketBottomCenter,
            tone: group.tone,
            cards: renderCards,
            activePullLiftPt: activePullLift,
            scale: displayScale,
            lowPower: lowPower
        )
        let liftedArticle = group.previewArticles.first { $0.id == controller.liftedArticleID }

        return ZStack(alignment: .bottom) {
            if usesMetalPocket {
                if liveMetalMounted || isExpanded {
                    // Single active pocket mounts the live explicit-draw MTKView (zero continuous views on collapsed pockets!)
                    SLPocketMetalView(
                        frame: renderFrame,
                        isExpanded: isExpanded,
                        isRenderingActive: scenePhase == .active,
                        hitTestExposedCard: { pt in
                            SLNotePocketGeometry.hitTestExposedCard(
                                point: pt,
                                cards: renderCards,
                                pocketOriginLT: pocketOriginLT,
                                pocketWidth: pocketW,
                                pocketBottomCenter: pocketBottomCenter
                            )
                        },
                        onTap: { pt in
                            handleCanvasTap(
                                at: pt,
                                renderCards: renderCards,
                                pocketOriginLT: pocketOriginLT,
                                pocketWidth: pocketW,
                                pocketBottomCenter: pocketBottomCenter
                            )
                        },
                        onPullBegan: { articleID in
                            controller.beginPull(articleID: articleID)
                        },
                        onPullChanged: { articleID, rawUp, vel in
                            controller.updatePull(articleID: articleID, rawUpwardPt: rawUp, upwardVelocity: vel)
                        },
                        onPullEnded: { articleID, rawUp, vel in
                            if controller.endPull(articleID: articleID, rawUpwardPt: rawUp, upwardVelocity: vel, reduceMotion: reduceMotion),
                               let art = group.previewArticles.first(where: { $0.id == articleID }) {
                                SLStudyHaptics.triggerShortPress()
                                onOpenArticle(art)
                            }
                        }
                    )
                } else {
                    // Collapsed static snapshot rendered once from the exact same Metal shader (0 live MTKViews!)
                    collapsedStaticPocketView(frame: renderFrame, pocketOriginLT: pocketOriginLT, pocketWidth: pocketW, wallHeight: wallH)
                }
            } else {
                // Safe non-Metal / Reduce Transparency SwiftUI fallback
                fallbackPocketCanvas(
                    canvasSize: CGSize(width: canvasW, height: targetH),
                    pocketWidth: pocketW,
                    wallHeight: wallH,
                    pocketBottomCenter: pocketBottomCenter,
                    pocketOriginLT: pocketOriginLT,
                    renderCards: renderCards
                )
            }

            pocketFrontLabelOverlay(
                pocketWidth: pocketW, wallHeight: wallH, bottomPad: bottomPad, lifted: liftedArticle
            )

            // Accessible card mirrors aligned to each card's exposed upper center above the lip (VoiceOver & UI tests)
            if isExpanded {
                ZStack {
                    ForEach(renderCards, id: \.articleID) { card in
                        let tapPt = SLNotePocketGeometry.exposedTapPoint(for: card, pocketBottomCenter: pocketBottomCenter)
                        Button {
                            SLStudyHaptics.triggerShortPress()
                            if controller.tapCard(articleID: card.articleID, reduceMotion: reduceMotion),
                               let art = group.previewArticles.first(where: { $0.id == card.articleID }) {
                                onOpenArticle(art)
                            }
                        } label: {
                            Color.clear.frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .position(x: min(max(22, tapPt.x), canvasW - 22), y: min(max(22, tapPt.y), targetH - 22))
                        .accessibilityLabel("\(group.title)，\(card.title)")
                        .accessibilityIdentifier("pocket-note-\(card.articleID)")
                    }
                }
                .frame(width: canvasW, height: targetH)
                .opacity(0.01)
                .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: targetH)
        .shadow(color: .black.opacity(0.18), radius: 7 * scale, y: 5 * scale)
        .frame(height: expandedH, alignment: .bottom)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-pocket-\(group.subjectID)")
        .accessibilityLabel("\(group.title)，共\(group.countLabel)，\(isExpanded ? "已展开" : "已收起")")
    }

    @ViewBuilder
    private func collapsedStaticPocketView(
        frame: SLPocketRenderFrame,
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat,
        wallHeight: CGFloat
    ) -> some View {
        let key = "s\(group.subjectID)|\(group.tone.rawValue)|\(group.previewArticles.map { "\($0.id):\($0.title.hashValue)" }.joined(separator: ","))|\(Int(frame.canvasSizePt.width))x\(Int(frame.canvasSizePt.height))@\(Int(frame.scale))"
        Group {
            if let snapshot = SLPocketStaticSnapshotCache.shared.snapshot(for: frame, key: key) {
                Image(uiImage: snapshot)
                    .resizable()
                    .frame(width: frame.canvasSizePt.width, height: frame.canvasSizePt.height)
            } else {
                fallbackPocketCanvas(
                    canvasSize: frame.canvasSizePt,
                    pocketWidth: pocketWidth,
                    wallHeight: wallHeight,
                    pocketBottomCenter: frame.pocketBottomCenterPt,
                    pocketOriginLT: pocketOriginLT,
                    renderCards: frame.cards
                )
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            SLStudyHaptics.triggerShortPress()
            onToggleExpand()
        }
    }

    private func pocketFrontLabelOverlay(
        pocketWidth: CGFloat, wallHeight: CGFloat, bottomPad: CGFloat, lifted: Article?
    ) -> some View {
        let inset = pocketWidth * 0.071
        let buttonSize = max(26, pocketWidth * 0.16)
        let icon = lifted == nil ? (isExpanded ? "minus" : "plus") : "arrow.up.right"
        return HStack(alignment: .bottom, spacing: 2) {
            VStack(alignment: .leading, spacing: 3) {
                Text(group.title)
                    .font(.system(size: max(14, pocketWidth * 0.078), weight: .semibold))
                    .foregroundStyle(group.tone.primaryInk)
                Text((group.subjectID > 0 ? String(format: "%02d  /  ", group.subjectID) : "") + group.countLabel)
                    .font(.system(size: max(9, pocketWidth * 0.043), weight: .regular, design: .monospaced))
                    .foregroundStyle(group.tone.secondaryInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .allowsHitTesting(false)

            Spacer(minLength: 0)
            Button {
                SLStudyHaptics.triggerShortPress()
                if let lifted { onOpenArticle(lifted) } else { onToggleExpand() }
            } label: {
                Image(systemName: icon)
                    .font(.system(size: buttonSize * 0.44, weight: .medium))
                    .foregroundStyle(group.tone.color)
                    .frame(width: buttonSize, height: buttonSize)
                    .background(group.tone.primaryInk, in: RoundedRectangle(cornerRadius: buttonSize * 0.29))
                    .shadow(color: .black.opacity(0.15), radius: 3, y: 2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.trailing, min(0, (buttonSize - 44) / 2))
            .padding(.bottom, min(0, (buttonSize - 44) / 2))
            .accessibilityIdentifier(lifted == nil ? "pocket-toggle-\(group.id)" : "pocket-open-card")
            .accessibilityLabel(lifted.map { "打开" + $0.title } ?? (isExpanded ? "收起" : "展开") + group.title)
        }
        .padding(.horizontal, inset)
        .padding(.bottom, inset)
        .frame(width: pocketWidth, height: wallHeight, alignment: .bottom)
        .padding(.bottom, bottomPad)
    }

    private func handleCanvasTap(
        at point: CGPoint,
        renderCards: [SLPocketRenderCardInput],
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat,
        pocketBottomCenter: CGPoint
    ) {
        if !isExpanded {
            SLStudyHaptics.triggerShortPress()
            onToggleExpand()
            return
        }
        if let hitArticleID = SLNotePocketGeometry.hitTestExposedCard(
            point: point,
            cards: renderCards,
            pocketOriginLT: pocketOriginLT,
            pocketWidth: pocketWidth,
            pocketBottomCenter: pocketBottomCenter
        ) {
            SLStudyHaptics.triggerShortPress()
            let shouldOpen = controller.tapCard(articleID: hitArticleID, reduceMotion: reduceMotion)
            if shouldOpen, let art = group.previewArticles.first(where: { $0.id == hitArticleID }) {
                onOpenArticle(art)
            }
            return
        }
        // Blank / pocket body tap: drop lifted card first, then collapse pocket (Spec 7.4)
        if controller.liftedArticleID != nil {
            controller.dropLiftedCard(reduceMotion: reduceMotion)
        } else {
            SLStudyHaptics.triggerShortPress()
            onToggleExpand()
        }
    }

    @ViewBuilder
    private func fallbackPocketCanvas(
        canvasSize: CGSize,
        pocketWidth: CGFloat,
        wallHeight: CGFloat,
        pocketBottomCenter: CGPoint,
        pocketOriginLT: CGPoint,
        renderCards: [SLPocketRenderCardInput]
    ) -> some View {
        let hairline = 1.0 / max(1.0, displayScale)
        let sorted = renderCards.sorted { $0.zOrder < $1.zOrder }
        ZStack {
            // Back wall
            RoundedRectangle(cornerRadius: pocketWidth * SLNotePocketGeometry.bottomCornerRatio, style: .continuous)
                .fill(group.tone.color.opacity(group.tone.isDark ? 0.84 : 0.92))
                .frame(width: pocketWidth, height: wallHeight + pocketWidth * SLNotePocketGeometry.backWallExtraRatio)
                .position(x: pocketBottomCenter.x, y: pocketBottomCenter.y - (wallHeight + pocketWidth * SLNotePocketGeometry.backWallExtraRatio) * 0.5)

            // Real rendered cover images positioned identically to Metal
            ZStack {
                ForEach(sorted, id: \.articleID) { card in
                    let cover = SLNoteCoverRenderer.renderUIImage(
                        articleID: card.articleID,
                        subjectID: card.subjectID,
                        title: card.title,
                        indexBadge: card.indexBadge,
                        sizePt: CGSize(width: card.widthPt, height: card.heightPt),
                        scale: displayScale
                    )
                    Image(uiImage: cover)
                        .resizable()
                        .frame(width: card.widthPt, height: card.heightPt)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .scaleEffect(card.scale, anchor: .bottom)
                        .rotationEffect(.radians(card.angleRadians), anchor: .bottom)
                        .position(
                            x: pocketBottomCenter.x + card.xOffsetPt,
                            y: pocketBottomCenter.y - card.liftAboveBottomPt - card.heightPt * 0.5
                        )
                }
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
            .mask {
                ZStack {
                    Rectangle()
                        .frame(height: pocketOriginLT.y)
                        .position(x: pocketBottomCenter.x, y: pocketOriginLT.y * 0.5)
                    RoundedRectangle(cornerRadius: pocketWidth * SLNotePocketGeometry.bottomCornerRatio)
                        .frame(width: pocketWidth, height: wallHeight + 40)
                        .position(x: pocketBottomCenter.x, y: pocketBottomCenter.y - (wallHeight + 40) * 0.5)
                }
            }

            // Opaque / high-contrast front pocket shell (Reduce Transparency & non-Metal safe fallback)
            SLPocketShape()
                .fill(group.tone.color.opacity(reduceTransparency ? 0.98 : 0.88))
                .overlay {
                    SLPocketShape().strokeBorder(
                        group.tone.isDark ? Color.white.opacity(0.20) : Color.white.opacity(0.80),
                        lineWidth: max(0.75, hairline)
                    )
                }
                .frame(width: pocketWidth, height: wallHeight)
                .position(x: pocketBottomCenter.x, y: pocketBottomCenter.y - wallHeight * 0.5)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
        .contentShape(Rectangle())
        .onTapGesture { location in
            handleCanvasTap(
                at: location,
                renderCards: renderCards,
                pocketOriginLT: pocketOriginLT,
                pocketWidth: pocketWidth,
                pocketBottomCenter: pocketBottomCenter
            )
        }
    }

    /// Accessibility Dynamic Type vertical list preserving full note access with zero card overlap (Spec 7.4 & 8.4).
    private var accessibilityPocketBody: some View {
        SLStudyCard(cornerRadius: 22, padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Button(action: onToggleExpand) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.title)
                                .font(.headline)
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            Text(group.countLabel)
                                .font(.subheadline)
                                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        }
                        Spacer()
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("note-pocket-\(group.subjectID)")

                if isExpanded {
                    SLStudyDivider()
                    ForEach(group.previewArticles) { art in
                        Button {
                            onOpenArticle(art)
                        } label: {
                            HStack {
                                Text(art.title)
                                    .font(.body)
                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            }
                            .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("pocket-note-\(art.id)")
                    }
                }
            }
        }
    }
}
