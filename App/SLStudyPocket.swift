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

enum SLPocketAppearance: String, Equatable, Sendable {
    case studioPaper
    case archiveHall
}

/// Calibrated smoked-mineral optical palette for the 4 subject pockets inside dark `SLStudyHall`.
/// Keeps `0–35pt` frosted lip bright enough to refract vivid cover artwork while holding AAA contrast for white ink.
enum SLHallSmokedPocketPalette {
    static func sRGB(forSubjectID subjectID: Int) -> (Double, Double, Double) {
        switch subjectID {
        case 1: return (108.0 / 255.0, 68.0 / 255.0, 64.0 / 255.0)  // 政治 · 暖赭烟珀
        case 2: return (58.0 / 255.0, 86.0 / 255.0, 112.0 / 255.0)  // 英语 · 雾青冷珀
        case 3: return (78.0 / 255.0, 72.0 / 255.0, 112.0 / 255.0)  // 高数一 · 紫晶烟珀
        case 4: return (46.0 / 255.0, 88.0 / 255.0, 73.0 / 255.0)   // 信息 · 松墨翠珀
        default: return (70.0 / 255.0, 76.0 / 255.0, 86.0 / 255.0)
        }
    }

    static func linearRGB(forSubjectID subjectID: Int) -> SIMD3<Float> {
        let c = sRGB(forSubjectID: subjectID)
        return SIMD3<Float>(
            Float(SLArchiveOpticalPalette.sRGBToLinear(c.0)),
            Float(SLArchiveOpticalPalette.sRGBToLinear(c.1)),
            Float(SLArchiveOpticalPalette.sRGBToLinear(c.2))
        )
    }

    static func baseColor(forSubjectID subjectID: Int) -> Color {
        let c = sRGB(forSubjectID: subjectID)
        return Color(red: c.0, green: c.1, blue: c.2)
    }

    static func accentColor(forSubjectID subjectID: Int) -> Color {
        switch subjectID {
        case 1: return Color(red: 238.0 / 255.0, green: 164.0 / 255.0, blue: 150.0 / 255.0)
        case 2: return Color(red: 140.0 / 255.0, green: 198.0 / 255.0, blue: 238.0 / 255.0)
        case 3: return Color(red: 184.0 / 255.0, green: 174.0 / 255.0, blue: 242.0 / 255.0)
        case 4: return Color(red: 98.0 / 255.0, green: 234.0 / 255.0, blue: 172.0 / 255.0)
        default: return Color.white.opacity(0.88)
        }
    }

    static let primaryInk = Color(red: 247.0 / 255.0, green: 249.0 / 255.0, blue: 252.0 / 255.0)
    static let secondaryInk = Color(red: 214.0 / 255.0, green: 224.0 / 255.0, blue: 234.0 / 255.0).opacity(0.88)
}

enum SLNotePocketGeometry {
    static let referenceCanvasWidth: CGFloat = 357.0
    static let referenceExpandedHeight: CGFloat = 344
    static let referenceCollapsedHeight: CGFloat = 230
    static let referencePocketWidth: CGFloat = 276.0
    static let horizontalBleedAt276: CGFloat = 28.0

    static let earRaiseRatio: CGFloat = 0.0624
    static let lipTransitionStart: CGFloat = 0.39
    static let lipTransitionEnd: CGFloat = 0.55
    static let lipCornerRatio: CGFloat = 0.065
    static let wallHeightRatio: CGFloat = 0.51
    static let bottomCornerRatio: CGFloat = 0.075
    static let backWallExtraRatio: CGFloat = 0.245

    static let cardWidthAt276: CGFloat = 206.0
    static let cardHeightAt276: CGFloat = 137.0
    static let cardCornerAt276: CGFloat = 10.0

    static let expandOmega: Double = 19.5
    static let expandZeta: Double = 0.59
    static let collapseOmega: Double = 21.0
    static let collapseZeta: Double = 0.72
    static let pullLiftOmega: Double = 18.5
    static let pullLiftZeta: Double = 0.78
    static let reboundOmega: Double = 22.0
    static let reboundZeta: Double = 0.80
    static let slotReorderOmega: Double = 19.0
    static let slotReorderZeta: Double = 0.84
    static let concealOmega: Double = 20.0
    static let concealZeta: Double = 0.86
    static let expandStaggerSec: Double = 0.032
    static let collapseStaggerSec: Double = 0.014
    static let maxCollapseSinkRatio: Double = -0.08
    static let maxExpandOvershootRatio: Double = 1.16
    static let maxReboundOvershootPt: CGFloat = 3.0

    static let tapLiftPt: CGFloat = 64.0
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
        cardPoseTarget(slotPosition: Double(index), count: count, scale: scale)
    }

    static func cardPoseTarget(slotPosition: Double, count: Int, scale: CGFloat) -> CardPoseTarget {
        let n = max(1, count)
        let pos = min(max(0.0, slotPosition), Double(n - 1))
        let t: Double = (n == 1) ? 0.0 : (2.0 * pos / Double(n - 1) - 1.0)
        let frac: Double = (n == 1) ? 0.5 : (pos / Double(n - 1))

        // The rear cover peeks out above the next one, even before the spring starts.
        let restExpose = CGFloat(66 - 24 * frac) * scale
        let restX = CGFloat(5 * t) * scale
        let restAngle = 1.5 * t

        // Angles and offsets are measured at the foot of the tilted cover, not its centre.
        let thetaDeg = 12.6 * t
        let thetaRad = thetaDeg * .pi / 180.0
        let fanX = CGFloat(41 * sin(thetaRad) / sin(12.6 * Double.pi / 180.0)) * scale
        let fanLift = CGFloat(75 - 16 * t * t) * scale

        return CardPoseTarget(
            restExposePt: restExpose,
            restOffsetXPt: restX,
            restAngleDeg: restAngle,
            fanLiftPt: fanLift,
            fanOffsetXPt: fanX,
            fanAngleDeg: thetaDeg
        )
    }

    /// True if `point` falls within the pocket envelope (back wall + front wall + resting card peek).
    static func pocketEnvelopeContains(
        point: CGPoint,
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat,
        wallHeight: CGFloat
    ) -> Bool {
        let backExtra = pocketWidth * backWallExtraRatio
        let rect = CGRect(
            x: pocketOriginLT.x - 4,
            y: pocketOriginLT.y - backExtra - 12,
            width: pocketWidth + 8,
            height: wallHeight + backExtra + 16
        )
        return rect.contains(point)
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

    /// An upper card point. Overlaps still resolve front to back in hitTestExposedCard.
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
        for card in frontToBack where card.opacity > 0.5 {
            let dx = point.x - (pocketBottomCenter.x + card.xOffsetPt)
            let dyUp = (pocketBottomCenter.y - card.liftAboveBottomPt) - point.y
            let ca = CGFloat(cos(card.angleRadians))
            let sa = CGFloat(sin(card.angleRadians))
            // Inverse of `(rotX = ca*lx + sa*ly, rotYUp = -sa*lx + ca*ly)`
            let lx = ca * dx - sa * dyUp
            let lyFromFoot = sa * dx + ca * dyUp
            let halfW = card.widthPt * 0.5 * card.scale
            let fullH = card.heightPt * card.scale
            let normalizedX = lx / halfW
            let bend = card.topBendPt * (1 - 0.35 * normalizedX * normalizedX)
            if abs(lx) <= halfW && lyFromFoot >= 0 && lyFromFoot <= fullH + bend {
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

// MARK: - 2. Procedural 3-Layer Editorial Note Cover Renderer (Spec 7.1 — Zero Fake Bars, Nonisolated Thread-Safe)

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
                drawNight(in: cg, rect: art, phase: phase, rain: slot == 2 || slot == 5)
            case (_, 1):
                let navy = UIColor(red: 0.07, green: 0.15, blue: 0.29, alpha: 1)
                let brick = UIColor(red: 0.57, green: 0.16, blue: 0.12, alpha: 1)
                let ink = subjectID == 1 ? brick : navy
                drawLinearFill(cg, rect: art, top: .white,
                               bottom: UIColor(red: 0.89, green: 0.85, blue: 0.80, alpha: 1))
                cg.setFillColor(ink.withAlphaComponent(0.34).cgColor)
                for y in stride(from: CGFloat(33), through: 128, by: 12) {
                    cg.fill(CGRect(x: 10, y: y, width: 174, height: 0.65))
                }
                let section = String(format: "%02d", max(0, subjectID))
                (section as NSString).draw(at: CGPoint(x: 9, y: 32), withAttributes: [
                    .font: UIFont(name: "Georgia", size: 35) ?? UIFont.systemFont(ofSize: 35, weight: .light),
                    .foregroundColor: ink
                ])
                for i in 0..<3 {
                    cg.setFillColor(ink.withAlphaComponent(0.86 - 0.21 * CGFloat(i)).cgColor)
                    cg.fillEllipse(in: CGRect(x: CGFloat(105 + i * 19), y: 40, width: 35, height: 35))
                }
            case (1, 5), (2, 3):
                drawIris(in: cg, rect: art, phase: phase)
            case (3, 5), (2, 4):
                drawWaves(in: cg, rect: art, phase: phase)
            case (1, 2), (2, 2), (3, 3):
                drawMountains(in: cg, rect: art, phase: phase)
            case (1, 4), (3, 4):
                drawCanopy(in: cg, rect: art, phase: phase, autumn: true)
            default:
                drawCanopy(in: cg, rect: art, phase: phase, autumn: false)
            }

            drawCoverTypography(in: cg, rect: art, title: title, indexBadge: indexBadge,
                                onPaper: slot == 1 && subjectID != 4)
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
        // Receding silhouettes against the light, with one sharp near treeline.
        cg.setFillColor(night.withAlphaComponent(0.87).cgColor)
        for i in 0..<49 {
            let x = CGFloat(i) * 4
            let y = 92 + 11 * sin(x * 0.047) + 7 * sin(x * 4.3)
            let h = 9 + 33 * pow(abs(x - sun.x) / 145, 1.4)
            for tier in 0..<4 {
                let offset = CGFloat(tier)
                let w = 2 + offset * 1.4
                let tip = y - h + offset * h * 0.21
                cg.move(to: CGPoint(x: x, y: tip))
                cg.addLine(to: CGPoint(x: x - w, y: tip + h * 0.53))
                cg.addLine(to: CGPoint(x: x + w, y: tip + h * 0.53))
                cg.fillPath()
            }
        }
    }

    private static func drawIris(in cg: CGContext, rect: CGRect, phase: CGFloat) {
        let indigo = UIColor(red: 0.12, green: 0.08, blue: 0.32, alpha: 1)
        let lavender = UIColor(red: 0.77, green: 0.70, blue: 0.92, alpha: 1)
        drawLinearFill(cg, rect: rect, top: lavender, bottom: indigo)
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: 115 + 30 * phase, y: 70)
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
        drawRadialSpot(cg, center: .zero, radius: 19, color: UIColor(red: 1, green: 0.80, blue: 0.35, alpha: 1), alpha: 0.92)
        for i in 0..<36 {
            let t = CGFloat(i)
            let color = UIColor(red: 1, green: 0.74 + 0.2 * sin(t), blue: 0.44, alpha: 0.84)
            cg.setFillColor(color.cgColor)
            cg.fillEllipse(in: CGRect(x: 16 * cos(t) * sin(13 * t), y: -5 + 10 * sin(3 * t), width: 1.5, height: 2.3))
        }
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
        cg.setFillColor(ivory.cgColor)
        for i in 0..<180 {
            let t = CGFloat(i)
            let x = t + 8 * sin(7.1 * t)
            let a = x * 0.043 + phase
            let y = 57 + 20 * cos(a) + 7 * sin(2 * a + 0.4)
            let size = 1.25 + 0.94 * sin(1.4 * t)
            cg.fillEllipse(in: CGRect(x: x, y: y + 7 * sin(t * 12), width: size, height: size))
        }
    }

    private static func drawNight(in cg: CGContext, rect: CGRect, phase: CGFloat, rain: Bool) {
        let ink = UIColor(red: 0.05, green: 0.042, blue: 0.083, alpha: 1)
        let amber = UIColor(red: 1, green: 0.49, blue: 0.13, alpha: 1)
        let red = UIColor(red: 0.94, green: 0.064, blue: 0.22, alpha: 1)
        let blue = UIColor(red: 0.18, green: 0.77, blue: 0.86, alpha: 1)
        drawLinearFill(cg, rect: rect, top: UIColor(red: 0.06, green: 0.13, blue: 0.19, alpha: 1), bottom: ink)
        for i in 0..<12 {
            let k = CGFloat(i)
            let depth = 1 / (1 + k * 0.27)
            let x = rain ? 7 + k * 17 : 16 + (1 - depth) * 211
            let y = rain ? 49 + 23 * cos(k + phase * 5) : 36 + (1 - depth) * 22
            let color = rain ? (i % 3 == 0 ? blue : red) : amber
            let radius = rain ? 21 : 37 * depth
            drawRadialSpot(cg, center: CGPoint(x: x, y: y), radius: radius, color: color, alpha: 0.67)
            if rain {
                cg.setFillColor(color.cgColor)
                cg.fillEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                cg.fill(CGRect(x: x + 4, y: y - 7, width: 0.7, height: 18))
            } else {
                let pane = CGRect(x: x - 15 * depth, y: y, width: 31 * depth, height: 46 * depth)
                cg.setFillColor(amber.withAlphaComponent(0.55).cgColor)
                cg.fill(pane)
                cg.setStrokeColor(ink.withAlphaComponent(0.85).cgColor)
                cg.setLineWidth(0.74)
                for j in 0...6 {
                    let slat = pane.minX + CGFloat(j) * pane.width / 6
                    cg.move(to: CGPoint(x: slat, y: pane.minY))
                    cg.addLine(to: CGPoint(x: slat, y: pane.maxY))
                }
                cg.strokePath()
                cg.stroke(pane.insetBy(dx: 0, dy: pane.height * 0.28))
                cg.setFillColor(UIColor(red: 1, green: 0.92, blue: 0.61, alpha: 1).cgColor)
                cg.fillEllipse(in: CGRect(x: x - depth * 5, y: y - depth * 9, width: depth * 10, height: depth * 12))
            }
            for j in 0..<45 {
                let row = CGFloat(j)
                let ripple = sin(row * 8.7 + x)
                let width = 1 + abs(ripple) * 7
                cg.setFillColor(color.withAlphaComponent(0.39 + 0.35 * ripple).cgColor)
                cg.fill(CGRect(x: x + ripple * 4, y: 72 + row * 1.52, width: width, height: 0.85))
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

    private static func drawCanopy(in cg: CGContext, rect: CGRect, phase: CGFloat, autumn: Bool) {
        let ink = UIColor(red: 0.06, green: 0.064, blue: 0.053, alpha: 1)
        let leaf = autumn ? UIColor(red: 0.95, green: 0.18, blue: 0.075, alpha: 1)
                          : UIColor(red: 0.39, green: 0.55, blue: 0.10, alpha: 1)
        drawLinearFill(cg, rect: rect, top: ink, bottom: leaf)
        let sun = CGPoint(x: 118 + 45 * phase, y: 39)
        drawRadialSpot(cg, center: sun, radius: 60, color: .systemYellow, alpha: 0.81)
        for branch in 0..<17 {
            let line = CGFloat(branch)
            let base = CGFloat(branch % 2) * rect.width
            let direction: CGFloat = base == 0 ? 1 : -1
            let reach = 70 + 66 * abs(sin(line * 3.82 + phase))
            let startY = line * 9
            let slope = 0.45 * cos(line * 1.3 + phase)
            cg.setLineWidth(1.2)
            cg.setStrokeColor(ink.withAlphaComponent(0.77).cgColor)
            cg.move(to: CGPoint(x: base, y: startY))
            cg.addLine(to: CGPoint(x: base + direction * reach, y: startY + slope * reach))
            cg.strokePath()
            for i in 0..<22 {
                let t = CGFloat(i) / 22
                let angle = sin(t * 112 + line)
                let x = base + direction * t * reach
                let y = startY + slope * t * reach
                cg.saveGState()
                cg.translateBy(x: x, y: y)
                cg.rotate(by: angle * 1.23 + slope)
                let length = 16 + 8 * cos(5.9 * line + t * 74)
                cg.move(to: .zero)
                cg.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.4, y: -7))
                cg.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.7, y: 5))
                cg.setFillColor((angle < 0 ? ink : leaf).withAlphaComponent(0.55 + 0.35 * t).cgColor)
                cg.fillPath()
                cg.setFillColor(UIColor.white.withAlphaComponent(0.19).cgColor)
                cg.fill(CGRect(x: 0, y: -0.2, width: length * 0.74, height: 0.4))
                cg.restoreGState()
            }
        }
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
        indexBadge: String,
        onPaper: Bool
    ) {
        let ink: UIColor = onPaper ? .black : .white
        let scrimColors = [UIColor.black.withAlphaComponent(0.54).cgColor, UIColor.black.withAlphaComponent(0.0).cgColor] as CFArray
        if !onPaper, let scrim = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: scrimColors, locations: [0, 1]) {
            cg.drawLinearGradient(scrim, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: rect.height * 0.56), options: [])
        }

        let badgeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 9, weight: .medium),
            .foregroundColor: ink.withAlphaComponent(0.92)
        ]
        (indexBadge as NSString).draw(at: CGPoint(x: rect.maxX - 24, y: 10), withAttributes: badgeAttrs)

        let titleParagraph = NSMutableParagraphStyle()
        titleParagraph.lineBreakMode = .byTruncatingTail
        titleParagraph.lineSpacing = 1.5
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: ink,
            .paragraphStyle: titleParagraph
        ]
        let titleRect = CGRect(x: 10, y: 8, width: rect.width - 43, height: onPaper ? 18 : 33)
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
        var expand: Double = 0.0         // 0 collapsed -> 1 fanned (allows B07 negative floor settle & B04 overshoot)
        var expandVel: Double = 0.0
        var lift: Double = 0.0
        var liftVel: Double = 0.0
        var pullPt: Double = 0.0         // interactive upward pull displacement (pt)
        var pullVel: Double = 0.0
        var slotIndex: Double = 0.0      // continuous slot index for B05 selection reorder & B06 new-cover arrival
        var slotVel: Double = 0.0
        var entrySlide: Double = 0.0     // 1 -> 0 fresh cover insertion slide-in
        var entryVel: Double = 0.0
        var zPromoted: Bool = false
    }

    @Published private(set) var isExpanded: Bool = false
    @Published private(set) var isConcealed: Bool = false
    @Published private(set) var concealProgress: Double = 0.0
    @Published private(set) var liftedArticleID: Int? = nil
    @Published private(set) var pullingArticleID: Int? = nil
    @Published private(set) var cardStates: [Int: CardAnimState] = [:] // keyed strictly by Article.id
    @Published private(set) var isAnimating: Bool = false

    private(set) var orderedArticleIDs: [Int] = []
    private var holdsPreview = false
    private var pullOrigin: CGFloat = 0
    private var concealVel: Double = 0.0
    private var concealSpring: (spring: SLArchiveSpring, start: CFTimeInterval)? = nil
    private var expandSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private var liftSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private var pullSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private var slotSprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private var entrySprings: [Int: (spring: SLArchiveSpring, start: CFTimeInterval)] = [:]
    private let displayLinkHandle = SLArchiveDisplayLinkHandle()

    func syncArticles(
        _ articles: [Article],
        reduceMotion: Bool = false,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        holdsPreview = articles.first.map { SLNotePocketTone.tone(forSubjectID: $0.subject_id).isDark } ?? false
        let incoming = articles.prefix(5).map(\.id)
        if Set(incoming) == Set(orderedArticleIDs) && incoming.count == orderedArticleIDs.count {
            return
        }
        let hadPrior = !orderedArticleIDs.isEmpty
        let previousSet = Set(orderedArticleIDs)
        // Keep existing relative front/back order for retained cards, placing newly added notes at the front slot.
        var merged = orderedArticleIDs.filter { incoming.contains($0) }
        for id in incoming where !merged.contains(id) {
            merged.append(id)
        }
        if !hadPrior {
            merged = incoming
        }
        orderedArticleIDs = merged

        var next: [Int: CardAnimState] = [:]
        var needsClock = false
        for (idx, id) in merged.enumerated() {
            let targetSlot = Double(idx)
            if var existing = cardStates[id] {
                if hadPrior && !reduceMotion && abs(existing.slotIndex - targetSlot) > 0.01 {
                    slotSprings[id] = (
                        SLArchiveSpring(
                            omega: SLNotePocketGeometry.slotReorderOmega,
                            zeta: SLNotePocketGeometry.slotReorderZeta,
                            initialPosition: existing.slotIndex,
                            initialVelocity: existing.slotVel,
                            target: targetSlot
                        ),
                        now
                    )
                    needsClock = true
                } else {
                    existing.slotIndex = targetSlot
                    existing.slotVel = 0
                }
                next[id] = existing
            } else {
                let animateEntry = hadPrior && !previousSet.contains(id) && !reduceMotion
                let st = CardAnimState(
                    expand: isExpanded ? 1.0 : 0.0,
                    slotIndex: targetSlot,
                    entrySlide: animateEntry ? 1.0 : 0.0
                )
                next[id] = st
                if animateEntry {
                    entrySprings[id] = (
                        SLArchiveSpring(omega: 19.5, zeta: 0.78, initialPosition: 1.0, initialVelocity: 0.0, target: 0.0),
                        now
                    )
                    needsClock = true
                }
            }
        }
        cardStates = next
        if let lifted = liftedArticleID, !merged.contains(lifted) {
            liftedArticleID = nil
        }
        if let pulling = pullingArticleID, !merged.contains(pulling) {
            pullingArticleID = nil
        }
        if needsClock {
            startClock()
        }
    }

    /// B06: Visual lip concealment lock/unlock (retracts exposed card peeks below frosted lip without claiming encryption).
    func setConcealed(
        _ concealed: Bool,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        if concealed && isExpanded {
            setExpanded(false, reduceMotion: reduceMotion, now: now)
        }
        if concealed {
            liftedArticleID = nil
            pullingArticleID = nil
        }
        isConcealed = concealed
        let target: Double = concealed ? 1.0 : 0.0
        if reduceMotion {
            concealSpring = nil
            concealProgress = target
            concealVel = 0
            if expandSprings.isEmpty && liftSprings.isEmpty && pullSprings.isEmpty && slotSprings.isEmpty && entrySprings.isEmpty {
                stopClock()
            }
            return
        }
        concealSpring = (
            SLArchiveSpring(
                omega: SLNotePocketGeometry.concealOmega,
                zeta: SLNotePocketGeometry.concealZeta,
                initialPosition: concealProgress,
                initialVelocity: concealVel,
                target: target
            ),
            now
        )
        startClock()
    }

    func setExpanded(
        _ expanded: Bool,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        if expanded && isConcealed {
            isConcealed = false
            if reduceMotion {
                concealSpring = nil
                concealProgress = 0
                concealVel = 0
            } else {
                concealSpring = (
                    SLArchiveSpring(
                        omega: SLNotePocketGeometry.concealOmega,
                        zeta: SLNotePocketGeometry.concealZeta,
                        initialPosition: concealProgress,
                        initialVelocity: concealVel,
                        target: 0.0
                    ),
                    now
                )
            }
        }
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
            slotSprings.removeAll()
            entrySprings.removeAll()
            for (idx, id) in orderedArticleIDs.enumerated() {
                var st = cardStates[id] ?? CardAnimState(slotIndex: Double(idx))
                st.expand = target
                st.expandVel = 0
                st.lift = 0
                st.liftVel = 0
                st.pullPt = 0
                st.pullVel = 0
                st.slotIndex = Double(idx)
                st.slotVel = 0
                st.entrySlide = 0
                st.entryVel = 0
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
            let delay = abs(st.expandVel) > 0.01 ? 0 : Double(orderIdx) * stepDelay
            expandSprings[id] = (
                SLArchiveSpring(omega: omega, zeta: zeta, initialPosition: st.expand, initialVelocity: st.expandVel, target: target),
                now + delay
            )
            if !expanded && (liftSprings[id] != nil || st.zPromoted || st.lift > 0 || st.pullPt != 0) {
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

    /// Tap once to lift a card clear of the lip, then again to enter the article.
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

    func dropLiftedCard(reduceMotion: Bool, now: CFTimeInterval = CACurrentMediaTime(), keepSelection: Bool = false) {
        guard let lifted = liftedArticleID else { return }
        if !keepSelection { liftedArticleID = nil }

        // B05 selection reorder: dropping a lifted rear/middle card promotes it smoothly to the front-right slot.
        if let fromIdx = orderedArticleIDs.firstIndex(of: lifted), fromIdx != orderedArticleIDs.count - 1 {
            orderedArticleIDs.remove(at: fromIdx)
            orderedArticleIDs.append(lifted)
            for (newIdx, id) in orderedArticleIDs.enumerated() {
                let targetSlot = Double(newIdx)
                if reduceMotion {
                    if var st = cardStates[id] {
                        st.slotIndex = targetSlot
                        st.slotVel = 0
                        cardStates[id] = st
                    }
                } else {
                    let cur = cardStates[id] ?? CardAnimState(expand: 1.0, slotIndex: targetSlot)
                    slotSprings[id] = (
                        SLArchiveSpring(
                            omega: SLNotePocketGeometry.slotReorderOmega,
                            zeta: SLNotePocketGeometry.slotReorderZeta,
                            initialPosition: cur.slotIndex,
                            initialVelocity: cur.slotVel,
                            target: targetSlot
                        ),
                        now
                    )
                }
            }
        }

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
        if liftedArticleID != articleID { dropLiftedCard(reduceMotion: false) }
        pullSprings.removeValue(forKey: articleID)
        pullingArticleID = articleID
        var st = cardStates[articleID] ?? CardAnimState(expand: 1.0)
        pullOrigin = CGFloat(max(0, st.pullPt))
        st.pullVel = 0
        cardStates[articleID] = st
    }

    func updatePull(articleID: Int, rawUpwardPt: CGFloat, upwardVelocity: CGFloat) {
        guard pullingArticleID == articleID else { return }
        let disp = Double(SLNotePocketGeometry.pullDisplacement(rawUpward: pullOrigin + rawUpwardPt))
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
                    initialVelocity: shouldOpen ? 0 : max(-420, min(420, Double(upwardVelocity))),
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
        concealSpring = nil
        expandSprings.removeAll()
        liftSprings.removeAll()
        pullSprings.removeAll()
        slotSprings.removeAll()
        entrySprings.removeAll()
        pullingArticleID = nil
        concealProgress = isConcealed ? 1.0 : 0.0
        concealVel = 0
        for (idx, id) in orderedArticleIDs.enumerated() {
            var st = cardStates[id] ?? CardAnimState()
            st.expand = isExpanded ? 1.0 : 0.0
            st.expandVel = 0
            st.lift = (liftedArticleID == id && (holdsPreview || st.lift >= 0.5)) ? 1.0 : 0.0
            st.liftVel = 0
            st.pullPt = 0
            st.pullVel = 0
            st.slotIndex = Double(idx)
            st.slotVel = 0
            st.entrySlide = 0
            st.entryVel = 0
            st.zPromoted = st.lift > 0
            cardStates[id] = st
        }
    }

    /// Deterministic clock advancement driven by `CADisplayLink` and directly testable in `Check.swift`.
    func advanceClock(to timestamp: CFTimeInterval) {
        var keepRunning = false
        var updated = cardStates

        if let cEntry = concealSpring {
            let elapsed = max(0.0, timestamp - cEntry.start)
            let sample = cEntry.spring.sample(at: elapsed)
            concealProgress = min(1.0, max(0.0, sample.position))
            concealVel = sample.velocity
            if abs(sample.position - cEntry.spring.target) < 0.003 && abs(sample.velocity) < 0.03 {
                concealProgress = cEntry.spring.target
                concealVel = 0
                concealSpring = nil
            } else {
                keepRunning = true
            }
        }

        for (id, entry) in expandSprings {
            let elapsed = timestamp - entry.start
            if elapsed < 0 {
                keepRunning = true
                continue
            }
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState()
            st.expand = max(
                SLNotePocketGeometry.maxCollapseSinkRatio,
                min(SLNotePocketGeometry.maxExpandOvershootRatio, sample.position)
            )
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

        for (id, entry) in liftSprings {
            let elapsed = max(0.0, timestamp - entry.start)
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            st.lift = max(0.0, min(1.08, sample.position))
            st.liftVel = sample.velocity
            // Switch front/back Z-order cleanly at lip-clearance occlusion boundary (B05)
            if entry.spring.target > 0.5 && st.lift >= 0.48 {
                st.zPromoted = true
            } else if entry.spring.target < 0.5 && st.lift <= 0.34 {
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

        for (id, entry) in pullSprings {
            let elapsed = max(0.0, timestamp - entry.start)
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            // Spec 6.1: rebound max overshoot <= 3pt
            st.pullPt = max(-Double(SLNotePocketGeometry.maxReboundOvershootPt), sample.position)
            st.pullVel = sample.velocity
            if liftedArticleID != id && st.pullPt < 10 { st.zPromoted = false }
            if abs(sample.position - entry.spring.target) < 0.12 && abs(sample.velocity) < 0.8 {
                st.pullPt = 0
                st.pullVel = 0
                pullSprings.removeValue(forKey: id)
            } else {
                keepRunning = true
            }
            updated[id] = st
        }

        for (id, entry) in slotSprings {
            let elapsed = max(0.0, timestamp - entry.start)
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            st.slotIndex = sample.position
            st.slotVel = sample.velocity
            if abs(sample.position - entry.spring.target) < 0.003 && abs(sample.velocity) < 0.03 {
                st.slotIndex = entry.spring.target
                st.slotVel = 0
                slotSprings.removeValue(forKey: id)
            } else {
                keepRunning = true
            }
            updated[id] = st
        }

        for (id, entry) in entrySprings {
            let elapsed = max(0.0, timestamp - entry.start)
            let sample = entry.spring.sample(at: elapsed)
            var st = updated[id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0)
            st.entrySlide = max(-0.06, sample.position)
            st.entryVel = sample.velocity
            if abs(sample.position - entry.spring.target) < 0.003 && abs(sample.velocity) < 0.03 {
                st.entrySlide = 0
                st.entryVel = 0
                entrySprings.removeValue(forKey: id)
            } else {
                keepRunning = true
            }
            updated[id] = st
        }

        cardStates = updated
        // Light folders cross the lip and reseat the card on the right. Night holds a still preview.
        if !holdsPreview, let id = liftedArticleID, pullingArticleID == nil,
           let lift = liftSprings[id], lift.spring.target == 1, timestamp - lift.start >= 0.25 {
            dropLiftedCard(reduceMotion: false, now: timestamp, keepSelection: true)
        }
        if !keepRunning && concealSpring == nil &&
            expandSprings.isEmpty && liftSprings.isEmpty &&
            pullSprings.isEmpty && slotSprings.isEmpty && entrySprings.isEmpty {
            stopClock()
        }
    }

    private static let indexBadges = ["01", "02", "03", "04", "05"]

    /// Builds exact render card descriptors shared by Metal GPU passes, hit-testing, and SwiftUI fallback.
    func buildRenderCards(
        articles: [Article],
        pocketWidthPt: CGFloat,
        diagnosticSplitColors: (UIColor, UIColor)? = nil
    ) -> [SLPocketRenderCardInput] {
        let pool = articles.prefix(5)
        let slots = orderedArticleIDs.compactMap { id in pool.firstIndex { $0.id == id } }
        let order = slots.count == pool.count ? slots : Array(pool.indices)
        let scale = pocketWidthPt / SLNotePocketGeometry.referencePocketWidth
        let wallH = pocketWidthPt * SLNotePocketGeometry.wallHeightRatio
        let cardW = SLNotePocketGeometry.cardWidthAt276 * scale
        let cardH = SLNotePocketGeometry.cardHeightAt276 * scale
        let lipMidY = pocketWidthPt * SLNotePocketGeometry.earRaiseRatio * 0.5
        let concealT = CGFloat(concealProgress)

        let relief = order.map { index -> CGFloat in
            guard let state = cardStates[pool[index].id] else { return 0 }
            return min(1, max(CGFloat(state.lift), CGFloat(state.pullPt) / 54))
        }
        return order.enumerated().map { idx, index in
            let article = pool[index]
            let st = cardStates[article.id] ?? CardAnimState(expand: isExpanded ? 1.0 : 0.0, slotIndex: Double(idx))
            let slotPos = st.slotIndex
            let pose = SLNotePocketGeometry.cardPoseTarget(slotPosition: slotPos, count: order.count, scale: scale)
            let expT = CGFloat(st.expand)
            let posExp = max(0, expT)
            let liftT = CGFloat(st.lift)
            let pullPt = CGFloat(st.pullPt)
            let entryT = CGFloat(st.entrySlide)

            let fan = expT >= 0 ? expT * (0.72 + 0.28 * expT) : expT
            let arc = posExp <= 1.0 ? 4 * posExp * (1 - posExp) : 0
            let restFoot = max(3.5 * scale, wallH - lipMidY + pose.restExposePt - cardH)
            let fanFoot = wallH - lipMidY + 38 * scale + pose.fanLiftPt - cardH
            let concealDrop = (pose.restExposePt + 26 * scale) * concealT
            let entryBoost = entryT * 26 * scale
            let elevation = restFoot + (fanFoot - restFoot) * expT + arc * 9 * scale - concealDrop + entryBoost

            // B05: Neighbors part laterally and duck transiently while a card extracts across the lip, then recover.
            var give: CGFloat = 0
            var neighborDuck: CGFloat = 0
            for other in relief.indices where other != idx {
                let r = relief[other]
                guard r > 0.001 else { continue }
                let otherSlot = cardStates[pool[order[other]].id]?.slotIndex ?? Double(other)
                let dist = CGFloat(slotPos - otherSlot)
                give += r * dist / max(1, dist * dist)
                let clearance = SLStudyLaunchGeometry.smoothstep(edge0: 0.08, edge1: 0.92, x: r)
                neighborDuck += clearance / (1 + 0.12 * max(0, abs(dist) - 1))
            }
            let activeMask = (1 - relief[idx]) * posExp
            give *= activeMask
            neighborDuck = min(1.35, neighborDuck) * activeMask

            // A night preview keeps its original tilt until the user actually pulls it out.
            let pullFraction = min(1, max(0, pullPt / 54))
            let turn = holdsPreview ? pullFraction : relief[idx]
            let centering = SLStudyLaunchGeometry.smoothstep(edge0: 0.38, edge1: 0.96, x: turn)
            let rawX = pose.restOffsetXPt + (pose.fanOffsetXPt - pose.restOffsetXPt) * fan
            let finalX = rawX * (1 - (1 - SLNotePocketGeometry.tapCenterXRetainRatio) * centering) + 6 * scale * give
            let rawAngle = pose.restAngleDeg + (pose.fanAngleDeg - pose.restAngleDeg) * Double(fan)
            let finalAngleDeg = rawAngle * (1 - (1 - SLNotePocketGeometry.tapAngleRetainRatio) * Double(centering))
            let finalScale = 1.0 + (SLNotePocketGeometry.tapLiftScale - 1.0) * relief[idx]
            let bendPt = SLNotePocketGeometry.maxPullBendPt * scale * max(relief[idx], 0.6 * arc)
            // Keep a reseating cover in front until its moving slot passes the other covers.
            let reseating = slotSprings[article.id] != nil && orderedArticleIDs.last == article.id
            let rank = (st.zPromoted || reseating) ? (pullingArticleID == article.id ? 60 : (liftedArticleID == article.id ? 40 : 20)) : 0
            let zOrder = Double(rank) + slotPos
            let lift = SLNotePocketGeometry.tapLiftPt * scale * liftT + pullPt
            let cardOpacity = max(0.0, 1.0 - 0.72 * concealT)

            return SLPocketRenderCardInput(
                articleID: article.id,
                subjectID: article.subject_id,
                title: article.title,
                indexBadge: Self.indexBadges[index],
                xOffsetPt: finalX,
                liftAboveBottomPt: elevation + lift - 51 * scale * neighborDuck,
                angleRadians: finalAngleDeg * .pi / 180.0,
                scale: finalScale,
                widthPt: cardW,
                heightPt: cardH,
                topBendPt: bendPt,
                liftProgress: relief[idx],
                zOrder: zOrder,
                opacity: cardOpacity,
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

    static func grouped(_ entries: [Article], seed: Seed, isTopic: Bool) -> [Self] {
        let buckets = Dictionary(grouping: entries, by: \.subject_id)
        let standard = seed.subjects.map(\.id)
        let extra = buckets.keys.filter { !standard.contains($0) }.sorted()
        return (standard + extra).compactMap { id in
            guard let entries = buckets[id] else { return nil }
            return Self(subjectID: id, title: seed.subject(id), tone: .tone(forSubjectID: id),
                        totalCount: entries.count, previewArticles: Array(entries.prefix(5)), isTopic: isTopic)
        }
    }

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
    var appearance: SLPocketAppearance = .studioPaper
    var moduleMetrics: [Int: SLSubjectModuleMetric] = [:]
    var highlightedSubjectID: Int? = nil
    var hasActiveSpotlightScope: Bool = false
    var zoomNamespace: Namespace.ID? = nil
    let onOpenArticle: (Article) -> Void

    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var closingSubjectID: Int?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static func aspect(for count: Int) -> CGFloat {
        let rows = CGFloat(count + 1) * 0.5
        return (count == 1 ? 1 : 2) / (rows * 0.97)
    }

    var body: some View {
        let single = groups.count == 1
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
                                .zIndex(expandedSubjectID == group.subjectID ? 2 : (closingSubjectID == group.subjectID ? 1 : 0))
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
                .aspectRatio(Self.aspect(for: groups.count), contentMode: .fit)
                .frame(maxWidth: single ? 357 : 714)
                .frame(maxWidth: .infinity)
            }
        }
        .onChange(of: expandedSubjectID) { old, _ in closingSubjectID = old }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-pocket-shelf")
    }

    private func pocket(_ group: SLNotePocketGroup, width: CGFloat) -> some View {
        let metric = moduleMetrics[group.subjectID]
        let isFocused = highlightedSubjectID.map { $0 == group.subjectID } ?? (metric?.isBoundTarget == true)
        let isDimmed = hasActiveSpotlightScope && !isFocused && (expandedSubjectID != group.subjectID)
        return SLNotePocketUnitView(
            group: group,
            canvasWidth: width,
            isExpanded: expandedSubjectID == group.subjectID,
            lowPower: lowPower,
            appearance: appearance,
            moduleMetric: metric,
            isFocusedSubject: isFocused,
            isDimmedSubject: isDimmed,
            onToggleExpand: {
                expandedSubjectID = expandedSubjectID == group.subjectID ? nil : group.subjectID
            },
            onOpenArticle: onOpenArticle
        )
        .slArchiveZoomSource(id: SLStudyScope.pocket(group.subjectID), in: zoomNamespace)
    }
}

// Keep spring-driven transforms outside the cover so fallback drawing only runs when the artwork changes.
private struct SLPocketCover: View, Equatable {
    let articleID: Int
    let subjectID: Int
    let title: String
    let indexBadge: String
    let sizePt: CGSize
    let scale: CGFloat

    var body: some View {
        Image(uiImage: SLNoteCoverRenderer.renderUIImage(
            articleID: articleID, subjectID: subjectID, title: title,
            indexBadge: indexBadge, sizePt: sizePt, scale: scale
        )).resizable()
    }
}

private struct SLNotePocketUnitView: View {
    let group: SLNotePocketGroup
    let canvasWidth: CGFloat
    let isExpanded: Bool
    let lowPower: Bool
    var appearance: SLPocketAppearance = .studioPaper
    var moduleMetric: SLSubjectModuleMetric? = nil
    var isFocusedSubject: Bool = false
    var isDimmedSubject: Bool = false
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
    @State private var asyncSnapshot: UIImage? = nil
    @State private var asyncSnapshotKey: String = ""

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
            controller.syncArticles(group.previewArticles, reduceMotion: true)
            if isExpanded {
                liveMetalMounted = true
                controller.setExpanded(true, reduceMotion: true)
            }
        }
        .onChange(of: group.previewArticles.map(\.id)) { _, _ in
            if !reduceMotion {
                liveMetalMounted = true
            }
            controller.syncArticles(group.previewArticles, reduceMotion: reduceMotion)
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
            if animating {
                liveMetalMounted = true
            } else if !isExpanded {
                liveMetalMounted = false
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                controller.pause()
            }
        }
        .onDisappear {
            controller.dropLiftedCard(reduceMotion: true)
            controller.pause()
            if !isExpanded {
                liveMetalMounted = false
            }
        }
    }

    private var interactivePocketBody: some View {
        let slotW = canvasWidth
        let scale = min(1.0, slotW / SLNotePocketGeometry.referenceCanvasWidth)
        let bleedX = SLNotePocketGeometry.horizontalBleedAt276 * scale
        let renderW = slotW + 2.0 * bleedX
        let pocketW = SLNotePocketGeometry.referencePocketWidth * scale
        let wallH = pocketW * SLNotePocketGeometry.wallHeightRatio
        let collapsedH = SLNotePocketGeometry.referenceCollapsedHeight * scale
        let expandedH = SLNotePocketGeometry.referenceExpandedHeight * scale
        let targetH = (liveMetalMounted || isExpanded) ? expandedH + 90 : collapsedH
        let bottomPad: CGFloat = 10.0 * scale
        let pocketBottomCenter = CGPoint(x: renderW * 0.5, y: targetH - bottomPad)
        let pocketOriginLT = CGPoint(x: pocketBottomCenter.x - pocketW * 0.5, y: pocketBottomCenter.y - wallH)
        let renderCards = controller.buildRenderCards(articles: group.previewArticles, pocketWidthPt: pocketW)
        let renderFrame = SLPocketRenderFrame(
            subjectID: group.subjectID,
            appearance: appearance,
            canvasSizePt: CGSize(width: renderW, height: targetH),
            pocketWidthPt: pocketW,
            pocketBottomCenterPt: pocketBottomCenter,
            tone: group.tone,
            cards: renderCards,
            fanProgress: CGFloat(max(0, controller.cardStates.values.lazy.map(\.expand).max() ?? 0)),
            scale: displayScale,
            lowPower: lowPower
        )
        let liftedArticle = group.previewArticles.first { $0.id == controller.liftedArticleID }
        let hallAccent = SLHallSmokedPocketPalette.accentColor(forSubjectID: group.subjectID)
        let showFocusRim = (appearance == .archiveHall) && (isFocusedSubject || isExpanded || (moduleMetric?.isAlerted == true && !isDimmedSubject))
        let focusRimStrong = (appearance == .archiveHall) && (isFocusedSubject || isExpanded)

        return ZStack(alignment: .bottom) {
            Group {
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
                                    wallHeight: wallH,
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
                        canvasSize: CGSize(width: renderW, height: targetH),
                        pocketWidth: pocketW,
                        wallHeight: wallH,
                        pocketBottomCenter: pocketBottomCenter,
                        pocketOriginLT: pocketOriginLT,
                        renderCards: renderCards
                    )
                }
            }
            .frame(width: renderW, height: targetH)

            if appearance == .archiveHall {
                SLPocketShape()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                hallAccent.opacity(focusRimStrong ? 0.92 : 0.52),
                                Color.white.opacity(focusRimStrong ? 0.36 : 0.18),
                                hallAccent.opacity(focusRimStrong ? 0.34 : 0.14)
                            ],
                            startPoint: .topTrailing,
                            endPoint: .bottomLeading
                        ),
                        lineWidth: focusRimStrong ? 1.45 : 0.95
                    )
                    .frame(width: pocketW, height: wallH)
                    .padding(.bottom, bottomPad)
                    .shadow(color: focusRimStrong ? hallAccent.opacity(0.24) : .clear, radius: 7, y: 1)
                    .opacity(showFocusRim ? 1 : 0)
                    .animation(reduceMotion ? nil : SLStudyMotion.settle, value: showFocusRim)
                    .allowsHitTesting(false)
            }

            pocketFrontLabelOverlay(
                pocketWidth: pocketW, wallHeight: wallH, bottomPad: bottomPad, lifted: liftedArticle
            )

            // Accessible card mirrors aligned to each card's exposed upper center above the lip (VoiceOver & UI tests)
            if isExpanded && !controller.isConcealed {
                ZStack {
                    ForEach(renderCards, id: \.articleID) { card in
                        let tapPt = SLNotePocketGeometry.exposedTapPoint(for: card, pocketBottomCenter: pocketBottomCenter)
                        let localTapX = tapPt.x - bleedX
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
                        .position(x: min(max(22, localTapX), slotW - 22), y: min(max(22, tapPt.y), targetH - 22))
                        .accessibilityLabel("\(group.title)，\(card.title)")
                        .accessibilityIdentifier("pocket-note-\(card.articleID)")
                    }
                }
                .frame(width: slotW, height: targetH)
                .opacity(0.01)
                .allowsHitTesting(false)
            }
        }
        .frame(width: slotW, height: targetH)
        .opacity(isDimmedSubject ? 0.70 : 1.0)
        .animation(reduceMotion ? nil : SLStudyMotion.settle, value: isDimmedSubject)
        .animation(reduceMotion ? nil : SLStudyMotion.settle, value: isFocusedSubject)
        .shadow(color: .black.opacity(appearance == .archiveHall ? 0.26 : 0.13), radius: 2 * scale, y: 2 * scale)
        .shadow(color: .black.opacity(appearance == .archiveHall ? 0.34 : 0.17), radius: 9 * scale, y: 7 * scale)
        .frame(width: slotW, height: expandedH, alignment: .bottom)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("note-pocket-\(group.subjectID)")
        .accessibilityLabel("\(group.title)，共\(group.countLabel)\(moduleMetric.map { "，\($0.moduleBadge)" } ?? "")，\(controller.isConcealed ? "袋口已收拢" : (isExpanded ? "已展开" : "已收起"))")
    }

    @ViewBuilder
    private func collapsedStaticPocketView(
        frame: SLPocketRenderFrame,
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat,
        wallHeight: CGFloat
    ) -> some View {
        let key = SLPocketStaticSnapshotCache.makeCacheKey(for: frame, isConcealed: controller.isConcealed)
        let readyImage = SLPocketStaticSnapshotCache.shared.cachedImage(forKey: key) ?? (asyncSnapshotKey == key ? asyncSnapshot : nil)
        Group {
            if let snapshot = readyImage {
                Image(uiImage: snapshot)
                    .resizable()
                    .frame(width: frame.canvasSizePt.width, height: frame.canvasSizePt.height)
            } else {
                // Zero-stall vector shell placeholder while background Metal snapshot finishes asynchronously (<12ms)
                lightweightPocketShellPlaceholder(
                    canvasSize: frame.canvasSizePt,
                    pocketWidth: pocketWidth,
                    wallHeight: wallHeight,
                    pocketBottomCenter: frame.pocketBottomCenterPt
                )
            }
        }
        .task(id: key) {
            if SLPocketStaticSnapshotCache.shared.cachedImage(forKey: key) != nil {
                return
            }
            if let baked = await SLPocketStaticSnapshotCache.shared.snapshotAsync(for: frame, key: key), !Task.isCancelled {
                asyncSnapshotKey = key
                asyncSnapshot = baked
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { location in
            guard SLNotePocketGeometry.pocketEnvelopeContains(
                point: location,
                pocketOriginLT: pocketOriginLT,
                pocketWidth: pocketWidth,
                wallHeight: wallHeight
            ) else { return }
            SLStudyHaptics.triggerShortPress()
            if controller.isConcealed {
                if !reduceMotion { liveMetalMounted = true }
                controller.setConcealed(false, reduceMotion: reduceMotion)
            } else {
                onToggleExpand()
            }
        }
    }

    @ViewBuilder
    private func lightweightPocketShellPlaceholder(
        canvasSize: CGSize,
        pocketWidth: CGFloat,
        wallHeight: CGFloat,
        pocketBottomCenter: CGPoint
    ) -> some View {
        let isHall = (appearance == .archiveHall)
        let fillTone = isHall ? SLHallSmokedPocketPalette.baseColor(forSubjectID: group.subjectID) : group.tone.color
        let backH = wallHeight + pocketWidth * SLNotePocketGeometry.backWallExtraRatio
        let hairline = 1.0 / max(1.0, displayScale)
        ZStack {
            RoundedRectangle(cornerRadius: pocketWidth * SLNotePocketGeometry.bottomCornerRatio, style: .continuous)
                .fill(fillTone.opacity(isHall ? 0.72 : 0.86))
                .frame(width: pocketWidth, height: backH)
                .position(x: pocketBottomCenter.x, y: pocketBottomCenter.y - backH * 0.5)

            SLPocketShape()
                .fill(
                    LinearGradient(
                        colors: [
                            fillTone.opacity(isHall ? 0.86 : 0.90),
                            fillTone.opacity(isHall ? 0.96 : 0.95)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    SLPocketShape().strokeBorder(
                        Color.white.opacity(isHall ? 0.42 : (group.tone.isDark ? 0.22 : 0.78)),
                        lineWidth: max(0.8, hairline)
                    )
                }
                .frame(width: pocketWidth, height: wallHeight)
                .position(x: pocketBottomCenter.x, y: pocketBottomCenter.y - wallHeight * 0.5)
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }

    private func pocketFrontLabelOverlay(
        pocketWidth: CGFloat, wallHeight: CGFloat, bottomPad: CGFloat, lifted: Article?
    ) -> some View {
        let isHall = (appearance == .archiveHall)
        let inset = pocketWidth * 0.071
        let buttonSize = max(24, pocketWidth * 0.16)
        let locked = controller.isConcealed
        let icon: String = {
            if locked { return "lock.fill" }
            if lifted != nil { return "arrow.up.right" }
            return isExpanded ? "minus" : (group.isTopic ? "book" : "plus")
        }()
        let subtitle: String = {
            if locked { return "已收拢袋口" }
            if let lifted { return lifted.title }
            if isHall, let metric = moduleMetric {
                if group.isTopic && metric.targetRoute == "/knowledge" {
                    return String(format: "%02d  /  专题", group.totalCount)
                }
                return metric.moduleBadge
            }
            let count = String(format: "%02d", group.totalCount)
            return count + (group.isTopic ? "  /  专题" : "  /  笔记")
        }()
        let hallAccent = SLHallSmokedPocketPalette.accentColor(forSubjectID: group.subjectID)
        let primaryTextCol: Color = isHall ? SLHallSmokedPocketPalette.primaryInk : group.tone.primaryInk
        let secondaryTextCol: Color = {
            if isHall {
                if !locked && lifted == nil && (isFocusedSubject || moduleMetric?.isAlerted == true) {
                    return hallAccent
                }
                return SLHallSmokedPocketPalette.secondaryInk
            }
            return group.tone.secondaryInk
        }()
        let invertedPearlLock = (!isHall && group.tone == .pearl && locked)
        let buttonFill: Color = {
            if isHall {
                if isFocusedSubject || isExpanded {
                    return hallAccent.opacity(0.24)
                }
                return Color.white.opacity(0.14)
            }
            if invertedPearlLock { return group.tone.primaryInk }
            return group.tone == .pearl ? Color.white : group.tone.primaryInk
        }()
        let buttonForeground: Color = {
            if isHall { return SLHallSmokedPocketPalette.primaryInk }
            if invertedPearlLock { return Color.white }
            return group.tone == .pearl ? group.tone.primaryInk : group.tone.color
        }()
        let useDarkTopRightLayout = !isHall && group.tone.isDark

        return HStack(alignment: useDarkTopRightLayout ? .top : .bottom, spacing: 2) {
            VStack(alignment: useDarkTopRightLayout ? .trailing : .leading, spacing: 3) {
                HStack(spacing: 5) {
                    if isHall {
                        Circle()
                            .fill(hallAccent)
                            .frame(width: 5.5, height: 5.5)
                            .shadow(color: hallAccent.opacity(0.55), radius: 3)
                    }
                    Text(SLStudyHallSnapshot.shortSubjectName(for: group.subjectID, fallback: group.title))
                        .font(.system(size: max(13, pocketWidth * 0.078), weight: .semibold))
                        .foregroundStyle(primaryTextCol)
                }
                Text(subtitle)
                    .contentTransition(.interpolate)
                    .animation(reduceMotion ? nil : SLStudyMotion.settle, value: subtitle)
                    .font(.system(size: max(10, pocketWidth * 0.046), weight: .medium, design: .monospaced))
                    .foregroundStyle(secondaryTextCol)
            }
            .shadow(color: isHall ? .black.opacity(0.38) : .clear, radius: 1.5, y: 1)
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .allowsHitTesting(false)
            .environment(\.layoutDirection, .leftToRight)

            Spacer(minLength: 0)
            Button {
                SLStudyHaptics.triggerShortPress()
                if locked {
                    if !reduceMotion { liveMetalMounted = true }
                    controller.setConcealed(false, reduceMotion: reduceMotion)
                } else if let lifted {
                    onOpenArticle(lifted)
                } else {
                    onToggleExpand()
                }
            } label: {
                Image(systemName: icon)
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: buttonSize * 0.44, weight: .semibold))
                    .foregroundStyle(buttonForeground)
                    .frame(width: buttonSize, height: buttonSize)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: buttonSize * 0.29, style: .continuous)
                        shape.fill(buttonFill)
                        shape.strokeBorder(
                            isHall ? (isFocusedSubject ? hallAccent.opacity(0.72) : .white.opacity(0.36)) : .white.opacity(0.32),
                            lineWidth: isHall ? 0.8 : 0.65
                        )
                    }
                    .shadow(color: .black.opacity(isHall ? 0.30 : 0.19), radius: 3, y: 2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    SLStudyHaptics.triggerShortPress()
                    if !reduceMotion { liveMetalMounted = true }
                    if isExpanded && !locked {
                        onToggleExpand()
                    }
                    controller.setConcealed(!locked, reduceMotion: reduceMotion)
                } label: {
                    Label(locked ? "解锁袋口露头" : "收拢锁定袋口", systemImage: locked ? "lock.open" : "lock.fill")
                }
            }
            .accessibilityAction(named: Text(locked ? "解锁袋口露头" : "收拢锁定袋口")) {
                if !reduceMotion { liveMetalMounted = true }
                if isExpanded && !locked {
                    onToggleExpand()
                }
                controller.setConcealed(!locked, reduceMotion: reduceMotion)
            }
            .padding(.trailing, min(0, (buttonSize - 44) / 2))
            .padding(.bottom, min(0, (buttonSize - 44) / 2))
            .accessibilityIdentifier(lifted == nil ? "pocket-toggle-\(group.id)" : "pocket-open-card")
            .accessibilityLabel(
                locked
                    ? "解锁" + group.title
                    : (lifted.map { "打开" + $0.title } ?? (isExpanded ? "收起" : "展开") + group.title)
            )
        }
        .environment(\.layoutDirection, useDarkTopRightLayout ? .rightToLeft : .leftToRight)
        .padding(.horizontal, inset)
        .padding(.vertical, inset)
        .frame(width: pocketWidth, height: wallHeight, alignment: useDarkTopRightLayout ? .top : .bottom)
        .padding(.bottom, bottomPad)
    }

    private func handleCanvasTap(
        at point: CGPoint,
        renderCards: [SLPocketRenderCardInput],
        pocketOriginLT: CGPoint,
        pocketWidth: CGFloat,
        wallHeight: CGFloat,
        pocketBottomCenter: CGPoint
    ) {
        if controller.isConcealed {
            guard SLNotePocketGeometry.pocketEnvelopeContains(
                point: point,
                pocketOriginLT: pocketOriginLT,
                pocketWidth: pocketWidth,
                wallHeight: wallHeight
            ) else { return }
            SLStudyHaptics.triggerShortPress()
            if !reduceMotion { liveMetalMounted = true }
            controller.setConcealed(false, reduceMotion: reduceMotion)
            return
        }
        if !isExpanded {
            guard SLNotePocketGeometry.pocketEnvelopeContains(
                point: point,
                pocketOriginLT: pocketOriginLT,
                pocketWidth: pocketWidth,
                wallHeight: wallHeight
            ) else { return }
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
        // Blank / pocket body tap: drop lifted card (promoting it to front slot) first, then collapse pocket (Spec 7.4 & B05)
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
        let isHall = (appearance == .archiveHall)
        let shellColor = isHall ? SLHallSmokedPocketPalette.baseColor(forSubjectID: group.subjectID) : group.tone.color
        let hairline = 1.0 / max(1.0, displayScale)
        let sorted = renderCards.sorted { $0.zOrder < $1.zOrder }
        ZStack {
            // Back wall
            RoundedRectangle(cornerRadius: pocketWidth * SLNotePocketGeometry.bottomCornerRatio, style: .continuous)
                .fill(shellColor.opacity(isHall ? 0.82 : (group.tone.isDark ? 0.84 : 0.92)))
                .frame(width: pocketWidth, height: wallHeight + pocketWidth * SLNotePocketGeometry.backWallExtraRatio)
                .position(x: pocketBottomCenter.x, y: pocketBottomCenter.y - (wallHeight + pocketWidth * SLNotePocketGeometry.backWallExtraRatio) * 0.5)

            // Real rendered cover images positioned identically to Metal
            ZStack {
                ForEach(sorted, id: \.articleID) { card in
                    SLPocketCover(
                        articleID: card.articleID,
                        subjectID: card.subjectID,
                        title: card.title,
                        indexBadge: card.indexBadge,
                        sizePt: CGSize(width: card.widthPt, height: card.heightPt),
                        scale: displayScale
                    )
                        .equatable()
                        .frame(width: card.widthPt, height: card.heightPt)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .opacity(card.opacity)
                        .shadow(color: .black.opacity(0.18 * card.opacity), radius: 3 + 5 * card.liftProgress, y: 2 + 5 * card.liftProgress)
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
                .fill(shellColor.opacity(reduceTransparency ? 0.98 : 0.88))
                .overlay {
                    SLPocketShape().strokeBorder(
                        isHall ? Color.white.opacity(0.45) : (group.tone.isDark ? Color.white.opacity(0.20) : Color.white.opacity(0.80)),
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
                wallHeight: wallHeight,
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
