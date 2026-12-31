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
        case .peach:    return (244.0 / 255.0, 197.0 / 255.0, 196.0 / 255.0)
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
    static let referenceExpandedHeight: CGFloat = 342.0
    static let referenceCollapsedHeight: CGFloat = 152.0
    static let referencePocketWidth: CGFloat = 276.0

    static let earRaiseRatio: CGFloat = 0.065
    static let lipTransitionStart: CGFloat = 0.39
    static let lipTransitionEnd: CGFloat = 0.55
    static let lipCornerRatio: CGFloat = 0.065
    static let wallHeightRatio: CGFloat = 0.46
    static let bottomCornerRatio: CGFloat = 0.075
    static let backWallExtraRatio: CGFloat = 0.11

    static let cardWidthAt276: CGFloat = 194.0
    static let cardHeightAt276: CGFloat = 139.0
    static let cardCornerAt276: CGFloat = 10.0

    static let expandOmega: Double = 19.0
    static let expandZeta: Double = 0.76
    static let collapseOmega: Double = 23.0
    static let collapseZeta: Double = 0.88
    static let pullLiftOmega: Double = 25.0
    static let pullLiftZeta: Double = 0.86
    static let reboundOmega: Double = 22.0
    static let reboundZeta: Double = 0.80
    static let expandStaggerSec: Double = 0.024
    static let collapseStaggerSec: Double = 0.018
    static let maxReboundOvershootPt: CGFloat = 3.0

    static let tapLiftPt: CGFloat = 42.0
    static let tapCenterXRetainRatio: CGFloat = 0.55 // Recovers 45% toward center
    static let tapAngleRetainRatio: Double = 0.32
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

        // Rest: exposed 18–27pt, horizontal <= ±5pt, angle <= ±2°
        let restExpose = CGFloat(18.0 + 9.0 * frac) * scale
        let restX = CGFloat(5.0 * t) * scale
        let restAngle = 2.0 * t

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
        let inPocketHorizontal = point.x >= pocketOriginLT.x && point.x <= (pocketOriginLT.x + pocketWidth)
        if inPocketHorizontal {
            let d = signedDistanceToLip(point: point, pocketOriginLT: pocketOriginLT, pocketWidth: pocketWidth)
            if d >= 0 { return nil }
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
            let variant = seed % 5

            switch subjectID {
            case 1:
                drawPoliticsCover(in: cg, rect: rect, phase: phase, variant: variant)
            case 2:
                drawEnglishCover(in: cg, rect: rect, phase: phase, variant: variant)
            case 3:
                drawMathCover(in: cg, rect: rect, phase: phase, variant: variant)
            case 4:
                drawITCover(in: cg, rect: rect, phase: phase, variant: variant)
            default:
                drawCustomCover(in: cg, rect: rect, phase: phase, variant: variant)
            }

            drawCoverTypography(
                in: cg,
                rect: rect,
                subjectID: subjectID,
                title: title,
                indexBadge: indexBadge
            )
        }
    }

    // 政治: 珊瑚与朱红构成图 (Large color fields + geometric rules + warm luminous spot)
    private static func drawPoliticsCover(in cg: CGContext, rect: CGRect, phase: CGFloat, variant: Int) {
        let palette: [(UIColor, UIColor, UIColor)] = [
            (UIColor(red: 0.92, green: 0.42, blue: 0.34, alpha: 1), UIColor(red: 0.74, green: 0.19, blue: 0.16, alpha: 1), UIColor(red: 0.98, green: 0.78, blue: 0.64, alpha: 1)),
            (UIColor(red: 0.85, green: 0.28, blue: 0.24, alpha: 1), UIColor(red: 0.58, green: 0.14, blue: 0.16, alpha: 1), UIColor(red: 0.99, green: 0.66, blue: 0.50, alpha: 1)),
            (UIColor(red: 0.95, green: 0.52, blue: 0.40, alpha: 1), UIColor(red: 0.78, green: 0.24, blue: 0.20, alpha: 1), UIColor(red: 0.99, green: 0.87, blue: 0.74, alpha: 1)),
            (UIColor(red: 0.79, green: 0.25, blue: 0.22, alpha: 1), UIColor(red: 0.94, green: 0.48, blue: 0.38, alpha: 1), UIColor(red: 1.00, green: 0.74, blue: 0.58, alpha: 1)),
            (UIColor(red: 0.89, green: 0.36, blue: 0.30, alpha: 1), UIColor(red: 0.64, green: 0.17, blue: 0.18, alpha: 1), UIColor(red: 0.98, green: 0.82, blue: 0.68, alpha: 1)),
        ]
        let (c1, c2, glow) = palette[variant % palette.count]
        drawLinearFill(cg, rect: rect, top: c1, bottom: c2)

        // Structural geometric blocks
        cg.setFillColor(UIColor(red: 0.99, green: 0.93, blue: 0.86, alpha: 0.22).cgColor)
        let splitX = rect.width * (0.42 + 0.24 * phase)
        cg.fill(CGRect(x: splitX, y: 0, width: rect.width - splitX, height: rect.height * 0.58))
        cg.setFillColor(c2.withAlphaComponent(0.55).cgColor)
        cg.fillEllipse(in: CGRect(x: rect.width * (0.10 + 0.35 * phase), y: rect.height * 0.22, width: rect.width * 0.56, height: rect.width * 0.56))

        // Fine editorial grid detail
        cg.setStrokeColor(UIColor.white.withAlphaComponent(0.18).cgColor)
        cg.setLineWidth(0.75)
        for i in 1...5 {
            let y = rect.height * CGFloat(i) / 6.0
            cg.move(to: CGPoint(x: 10, y: y))
            cg.addLine(to: CGPoint(x: rect.width - 10, y: y))
        }
        cg.strokePath()

        // Local bright specular spot
        drawRadialSpot(cg, center: CGPoint(x: rect.width * (0.24 + 0.52 * phase), y: rect.height * 0.26), radius: rect.width * 0.44, color: glow, alpha: 0.72)
    }

    // 英语: 紫蓝花瓣与活字 (Botanical layered petals + typographic watermark + lilac spot)
    private static func drawEnglishCover(in cg: CGContext, rect: CGRect, phase: CGFloat, variant: Int) {
        let palette: [(UIColor, UIColor, UIColor)] = [
            (UIColor(red: 0.37, green: 0.32, blue: 0.82, alpha: 1), UIColor(red: 0.24, green: 0.16, blue: 0.52, alpha: 1), UIColor(red: 0.74, green: 0.82, blue: 1.00, alpha: 1)),
            (UIColor(red: 0.54, green: 0.28, blue: 0.68, alpha: 1), UIColor(red: 0.25, green: 0.22, blue: 0.58, alpha: 1), UIColor(red: 0.90, green: 0.70, blue: 0.98, alpha: 1)),
            (UIColor(red: 0.30, green: 0.44, blue: 0.86, alpha: 1), UIColor(red: 0.34, green: 0.18, blue: 0.54, alpha: 1), UIColor(red: 0.76, green: 0.88, blue: 1.00, alpha: 1)),
            (UIColor(red: 0.46, green: 0.26, blue: 0.74, alpha: 1), UIColor(red: 0.19, green: 0.24, blue: 0.56, alpha: 1), UIColor(red: 0.84, green: 0.76, blue: 1.00, alpha: 1)),
            (UIColor(red: 0.41, green: 0.38, blue: 0.88, alpha: 1), UIColor(red: 0.46, green: 0.18, blue: 0.46, alpha: 1), UIColor(red: 0.95, green: 0.78, blue: 0.95, alpha: 1)),
        ]
        let (c1, c2, glow) = palette[variant % palette.count]
        drawLinearFill(cg, rect: rect, top: c1, bottom: c2)

        // Layered botanical petals
        let cx = rect.width * (0.62 - 0.24 * phase)
        let cy = rect.height * 0.46
        for k in 0..<5 {
            cg.saveGState()
            cg.translateBy(x: cx, y: cy)
            cg.rotate(by: CGFloat(k) * 0.62 + phase * 1.4)
            let petalColor = (k % 2 == 0)
                ? UIColor(red: 0.76, green: 0.70, blue: 1.0, alpha: 0.32)
                : UIColor(red: 0.92, green: 0.58, blue: 0.86, alpha: 0.28)
            cg.setFillColor(petalColor.cgColor)
            cg.fillEllipse(in: CGRect(x: -rect.width * 0.12, y: -rect.height * 0.44, width: rect.width * 0.28, height: rect.height * 0.58))
            cg.restoreGState()
        }

        // Large serif typographic detail watermark
        let letters = ["Aa", "En", "Syntax", "Lex", "Prose"]
        let glyph = letters[variant % letters.count] as NSString
        let font = UIFont(name: "Georgia-Italic", size: 54) ?? UIFont.italicSystemFont(ofSize: 54)
        glyph.draw(
            at: CGPoint(x: rect.width * 0.44, y: rect.height * 0.14),
            withAttributes: [.font: font, .foregroundColor: UIColor.white.withAlphaComponent(0.16)]
        )

        drawRadialSpot(cg, center: CGPoint(x: rect.width * (0.72 - 0.40 * phase), y: rect.height * 0.24), radius: rect.width * 0.42, color: glow, alpha: 0.65)
    }

    // 高数一: 靛蓝等高线和细密曲面 (Indigo topographic rings + parametric ruled mesh + sky-cyan highlight)
    private static func drawMathCover(in cg: CGContext, rect: CGRect, phase: CGFloat, variant: Int) {
        let palette: [(UIColor, UIColor, UIColor)] = [
            (UIColor(red: 0.14, green: 0.24, blue: 0.56, alpha: 1), UIColor(red: 0.08, green: 0.12, blue: 0.34, alpha: 1), UIColor(red: 0.48, green: 0.78, blue: 1.00, alpha: 1)),
            (UIColor(red: 0.20, green: 0.36, blue: 0.72, alpha: 1), UIColor(red: 0.10, green: 0.16, blue: 0.42, alpha: 1), UIColor(red: 0.58, green: 0.86, blue: 0.99, alpha: 1)),
            (UIColor(red: 0.16, green: 0.30, blue: 0.66, alpha: 1), UIColor(red: 0.16, green: 0.14, blue: 0.44, alpha: 1), UIColor(red: 0.62, green: 0.76, blue: 1.00, alpha: 1)),
            (UIColor(red: 0.12, green: 0.34, blue: 0.60, alpha: 1), UIColor(red: 0.07, green: 0.15, blue: 0.36, alpha: 1), UIColor(red: 0.44, green: 0.88, blue: 0.96, alpha: 1)),
            (UIColor(red: 0.24, green: 0.28, blue: 0.68, alpha: 1), UIColor(red: 0.10, green: 0.13, blue: 0.36, alpha: 1), UIColor(red: 0.64, green: 0.82, blue: 1.00, alpha: 1)),
        ]
        let (c1, c2, glow) = palette[variant % palette.count]
        drawLinearFill(cg, rect: rect, top: c1, bottom: c2)

        // Concentric topographic contour rings
        let origin = CGPoint(x: rect.width * (0.28 + 0.44 * phase), y: rect.height * 0.42)
        cg.setStrokeColor(glow.withAlphaComponent(0.32).cgColor)
        cg.setLineWidth(1.0)
        for ring in 1...7 {
            let rx = CGFloat(ring) * 16.0
            let ry = CGFloat(ring) * 10.5
            cg.strokeEllipse(in: CGRect(x: origin.x - rx, y: origin.y - ry, width: rx * 2, height: ry * 2))
        }

        // Parametric surface wave curves
        cg.setStrokeColor(UIColor.white.withAlphaComponent(0.24).cgColor)
        cg.setLineWidth(0.9)
        for row in 0..<5 {
            let baseY = rect.height * (0.22 + CGFloat(row) * 0.14)
            cg.beginPath()
            for step in 0...28 {
                let u = CGFloat(step) / 28.0
                let x = rect.width * u
                let y = baseY + sin(u * .pi * 2.4 + phase * 5.0 + CGFloat(row) * 0.5) * 9.0
                if step == 0 { cg.move(to: CGPoint(x: x, y: y)) }
                else { cg.addLine(to: CGPoint(x: x, y: y)) }
            }
            cg.strokePath()
        }

        drawRadialSpot(cg, center: origin, radius: rect.width * 0.38, color: glow, alpha: 0.58)
    }

    // 信息: 深靛底与琥珀信号 (Midnight-indigo field + amber/vermilion waveform signals + warm beacon)
    private static func drawITCover(in cg: CGContext, rect: CGRect, phase: CGFloat, variant: Int) {
        let palette: [(UIColor, UIColor, UIColor)] = [
            (UIColor(red: 0.08, green: 0.11, blue: 0.23, alpha: 1), UIColor(red: 0.05, green: 0.07, blue: 0.14, alpha: 1), UIColor(red: 0.98, green: 0.62, blue: 0.18, alpha: 1)),
            (UIColor(red: 0.10, green: 0.16, blue: 0.28, alpha: 1), UIColor(red: 0.06, green: 0.08, blue: 0.16, alpha: 1), UIColor(red: 0.96, green: 0.44, blue: 0.22, alpha: 1)),
            (UIColor(red: 0.07, green: 0.14, blue: 0.24, alpha: 1), UIColor(red: 0.04, green: 0.07, blue: 0.14, alpha: 1), UIColor(red: 1.00, green: 0.72, blue: 0.24, alpha: 1)),
            (UIColor(red: 0.12, green: 0.13, blue: 0.26, alpha: 1), UIColor(red: 0.06, green: 0.06, blue: 0.15, alpha: 1), UIColor(red: 0.95, green: 0.50, blue: 0.18, alpha: 1)),
            (UIColor(red: 0.09, green: 0.15, blue: 0.26, alpha: 1), UIColor(red: 0.05, green: 0.08, blue: 0.15, alpha: 1), UIColor(red: 0.99, green: 0.66, blue: 0.22, alpha: 1)),
        ]
        let (c1, c2, amber) = palette[variant % palette.count]
        drawLinearFill(cg, rect: rect, top: c1, bottom: c2)

        // Glowing amber signal bands & register bits
        let beacon = CGPoint(x: rect.width * (0.25 + 0.50 * phase), y: rect.height * 0.34)
        drawRadialSpot(cg, center: beacon, radius: rect.width * 0.48, color: amber, alpha: 0.80)

        cg.setStrokeColor(amber.withAlphaComponent(0.75).cgColor)
        cg.setLineWidth(1.6)
        cg.beginPath()
        let midY = rect.height * 0.46
        for step in 0...16 {
            let x = 10 + (rect.width - 20) * CGFloat(step) / 16.0
            let high = ((step + variant) % 3 == 0)
            let y = high ? (midY - 14) : (midY + 8)
            if step == 0 {
                cg.move(to: CGPoint(x: x, y: y))
            } else {
                let prevX = 10 + (rect.width - 20) * CGFloat(step - 1) / 16.0
                cg.addLine(to: CGPoint(x: prevX, y: y))
                cg.addLine(to: CGPoint(x: x, y: y))
            }
        }
        cg.strokePath()

        // Fine cyan signal grid
        cg.setStrokeColor(UIColor(red: 0.30, green: 0.82, blue: 0.98, alpha: 0.22).cgColor)
        cg.setLineWidth(0.75)
        for col in 1...6 {
            let x = rect.width * CGFloat(col) / 7.0
            cg.move(to: CGPoint(x: x, y: 8))
            cg.addLine(to: CGPoint(x: x, y: rect.height - 8))
        }
        cg.strokePath()
    }

    // 自建笔记封面
    private static func drawCustomCover(in cg: CGContext, rect: CGRect, phase: CGFloat, variant: Int) {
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
        subjectID: Int,
        title: String,
        indexBadge: String
    ) {
        // Subtle top legibility scrim so white cover title stays readable over bright spots
        let scrimColors = [UIColor.black.withAlphaComponent(0.32).cgColor, UIColor.black.withAlphaComponent(0.0).cgColor] as CFArray
        if let scrim = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: scrimColors, locations: [0, 1]) {
            cg.drawLinearGradient(scrim, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: rect.height * 0.56), options: [])
        }

        let subjectTag: String = {
            switch subjectID {
            case 1: return "政治"
            case 2: return "英语"
            case 3: return "高数一"
            case 4: return "信息"
            default: return "自建"
            }
        }()

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .bold),
            .foregroundColor: UIColor.white.withAlphaComponent(0.92)
        ]
        ("\(indexBadge) · \(subjectTag)" as NSString).draw(at: CGPoint(x: 11, y: 9), withAttributes: badgeAttrs)

        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.lineBreakMode = .byTruncatingTail
        titleParagraph.lineSpacing = 1.5
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 13.5, weight: .semibold),
            .foregroundColor: UIColor.white,
            .paragraphStyle: titleParagraph
        ]
        let titleRect = CGRect(x: 11, y: 26, width: rect.width - 22, height: 38)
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
            let restFootAboveBottom = (wallH - lipMidY + pose.restExposePt) - cardH
            let fanFootAboveBottom = restFootAboveBottom + pose.fanLiftPt * expT
            let tapLiftAdd = SLNotePocketGeometry.tapLiftPt * scale * liftT

            let rawX = pose.restOffsetXPt + (pose.fanOffsetXPt - pose.restOffsetXPt) * expT
            let finalX = rawX * (1.0 - (1.0 - SLNotePocketGeometry.tapCenterXRetainRatio) * liftT)

            let rawAngleDeg = pose.restAngleDeg + (pose.fanAngleDeg - pose.restAngleDeg) * Double(expT)
            let finalAngleDeg = rawAngleDeg * (1.0 - (1.0 - SLNotePocketGeometry.tapAngleRetainRatio) * Double(liftT))

            let finalScale = 1.0 + (SLNotePocketGeometry.tapLiftScale - 1.0) * liftT
            let bendPt = min(SLNotePocketGeometry.maxPullBendPt * scale, max(0, pullPt / SLNotePocketGeometry.pullLinearThresholdPt) * SLNotePocketGeometry.maxPullBendPt * scale)
            let zOrder = st.zPromoted ? (20.0 + Double(idx)) : Double(idx)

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

    var id: Int { subjectID }

    static func == (lhs: SLNotePocketGroup, rhs: SLNotePocketGroup) -> Bool {
        lhs.subjectID == rhs.subjectID &&
            lhs.title == rhs.title &&
            lhs.tone == rhs.tone &&
            lhs.totalCount == rhs.totalCount &&
            lhs.previewArticles.map(\.id) == rhs.previewArticles.map(\.id) &&
            lhs.previewArticles.map(\.title) == rhs.previewArticles.map(\.title)
    }
}

struct SLNotePocketShelfView: View {
    let groups: [SLNotePocketGroup]
    @Binding var expandedSubjectID: Int?
    let onOpenArticle: (Article) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    var body: some View {
        VStack(spacing: 14) {
            ForEach(groups) { group in
                SLNotePocketUnitView(
                    group: group,
                    isExpanded: expandedSubjectID == group.subjectID,
                    lowPower: lowPower,
                    onToggleExpand: {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.88)) {
                            if expandedSubjectID == group.subjectID {
                                expandedSubjectID = nil
                            } else {
                                expandedSubjectID = group.subjectID
                            }
                        }
                    },
                    onOpenArticle: onOpenArticle
                )
            }
        }
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    scheme == .dark
                        ? Color(red: 18.0 / 255.0, green: 17.0 / 255.0, blue: 22.0 / 255.0) // #121116
                        : Color(red: 247.0 / 255.0, green: 244.0 / 255.0, blue: 240.0 / 255.0) // #F7F4F0
                )
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-pocket-shelf")
    }
}

private struct SLNotePocketUnitView: View {
    let group: SLNotePocketGroup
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
    @State private var measuredWidth: CGFloat = SLNotePocketGeometry.referenceCanvasWidth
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
        let canvasW = max(240.0, measuredWidth)
        let scale = min(1.0, canvasW / SLNotePocketGeometry.referenceCanvasWidth)
        let pocketW = SLNotePocketGeometry.referencePocketWidth * scale
        let wallH = pocketW * SLNotePocketGeometry.wallHeightRatio
        let targetH = (isExpanded ? SLNotePocketGeometry.referenceExpandedHeight : SLNotePocketGeometry.referenceCollapsedHeight) * scale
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

            // Pocket label & full note count rendered crisp above frosted wall (never enters blur input, Spec 7.2)
            pocketFrontLabelOverlay(pocketWidth: pocketW, wallHeight: wallH, bottomPad: bottomPad)
                .allowsHitTesting(false)

            // Explicit "打开" action pill when a single card is tapped & lifted (Spec 7.4)
            if isExpanded, let liftedArticle {
                Button {
                    SLStudyHaptics.triggerShortPress()
                    onOpenArticle(liftedArticle)
                } label: {
                    HStack(spacing: 6) {
                        Text(liftedArticle.title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text("打开")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.22), in: Capsule(style: .continuous))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.leading, 12)
                    .padding(.trailing, 8)
                    .frame(minHeight: 36)
                    .background(Color.black.opacity(0.78), in: Capsule(style: .continuous))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, wallH + bottomPad + 6)
                .accessibilityIdentifier("pocket-open-card")
                .accessibilityLabel("打开笔记：\(liftedArticle.title)")
                .transition(.opacity)
            }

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
                        .accessibilityLabel("\(group.title)笔记：\(card.title)")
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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { w in
            if w > 120 { measuredWidth = w }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-pocket-\(group.subjectID)")
        .accessibilityLabel("\(group.title)磨砂笔记袋，共 \(group.totalCount) 篇笔记，\(isExpanded ? "已展开" : "已收起")")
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

    private func pocketFrontLabelOverlay(pocketWidth: CGFloat, wallHeight: CGFloat, bottomPad: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(group.title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(group.tone.primaryInk)
                    .lineLimit(1)
                Text("\(group.totalCount) 篇笔记")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(group.tone.secondaryInk)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                .font(.caption.weight(.semibold))
                .foregroundStyle(group.tone.secondaryInk)
                .padding(.bottom, 3)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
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
                            Text("\(group.totalCount) 篇笔记")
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
