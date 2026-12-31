import SwiftUI

/// M1: Five static SwiftUI Canvas+Path emblems ported from ZSB's subject instruments.
/// Zero timers, zero WebView, crisp at every display scale.

/// 500-point Core Emblem (default 40×40): concentric rings, radial ticks, and centered glyph sphere.
struct SLCore500Glyph: View {
    var size: CGFloat = 40
    var tint: Color = SLMistPalette.ink

    var body: some View {
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
            let outerR = side * 0.44
            let midR = side * 0.31
            let innerR = side * 0.16

            // Concentric rings
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)),
                with: .color(tint.opacity(0.75)),
                lineWidth: max(1, side * 0.032)
            )
            context.stroke(
                Path(ellipseIn: CGRect(x: center.x - midR, y: center.y - midR, width: midR * 2, height: midR * 2)),
                with: .color(tint.opacity(0.45)),
                style: StrokeStyle(lineWidth: max(0.8, side * 0.025), dash: [2.2, 2.2])
            )

            // 12 radial graduation ticks (4 cardinal ticks slightly longer for 4 subjects)
            var ticks = Path()
            for i in 0..<12 {
                let angle = Double(i) * (.pi / 6.0) - .pi / 2.0
                let isCardinal = i % 3 == 0
                let r1 = outerR - (isCardinal ? side * 0.09 : side * 0.05)
                let r2 = outerR + side * 0.015
                ticks.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * r1, y: center.y + CGFloat(sin(angle)) * r1))
                ticks.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * r2, y: center.y + CGFloat(sin(angle)) * r2))
            }
            context.stroke(ticks, with: .color(tint.opacity(0.68)), lineWidth: max(0.9, side * 0.026))

            // Centered character sphere + latitude/longitude meridian arcs
            let sphereRect = CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)
            context.fill(Path(ellipseIn: sphereRect), with: .color(tint.opacity(0.16)))
            context.stroke(Path(ellipseIn: sphereRect), with: .color(tint.opacity(0.9)), lineWidth: max(1, side * 0.03))

            var glyphLines = Path()
            glyphLines.move(to: CGPoint(x: center.x - innerR * 0.72, y: center.y))
            glyphLines.addLine(to: CGPoint(x: center.x + innerR * 0.72, y: center.y))
            glyphLines.move(to: CGPoint(x: center.x, y: center.y - innerR * 0.72))
            glyphLines.addLine(to: CGPoint(x: center.x, y: center.y + innerR * 0.72))
            context.stroke(glyphLines, with: .color(tint.opacity(0.7)), lineWidth: max(0.8, side * 0.022))

            let label = Text("500").font(.system(size: max(6.5, side * 0.16), weight: .bold, design: .monospaced))
            context.draw(label.foregroundColor(tint), at: CGPoint(x: center.x, y: center.y))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Politics Emblem (default 48×48): four vertical bamboo slips bound by three braided cords (never an obelisk).
struct SLPoliticsGlyph: View {
    var size: CGFloat = 48
    var tint: Color = SLStudyPalette.politics

    var body: some View {
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let originX = (canvasSize.width - side) * 0.5
            let originY = (canvasSize.height - side) * 0.5
            let slipCount = 4
            let slipW = side * 0.135
            let gap = side * 0.055
            let totalW = CGFloat(slipCount) * slipW + CGFloat(slipCount - 1) * gap
            let startX = originX + (side - totalW) * 0.5
            let topY = originY + side * 0.13
            let slipH = side * 0.74
            let corner = slipW * 0.32

            // Three horizontal braided cords behind & weaving across slips
            let cordFractions: [CGFloat] = [0.24, 0.50, 0.76]
            for frac in cordFractions {
                let y = topY + slipH * frac
                var cord = Path()
                cord.move(to: CGPoint(x: startX - side * 0.05, y: y))
                cord.addQuadCurve(
                    to: CGPoint(x: startX + totalW + side * 0.05, y: y),
                    control: CGPoint(x: originX + side * 0.5, y: y + side * 0.03)
                )
                context.stroke(cord, with: .color(tint.opacity(0.62)), lineWidth: max(1.1, side * 0.032))
            }

            // Four vertical bamboo slips with subtle height rhythm and inner vertical inscription ticks
            let offsets: [CGFloat] = [side * 0.02, 0, side * 0.015, side * 0.03]
            for i in 0..<slipCount {
                let x = startX + CGFloat(i) * (slipW + gap)
                let y = topY + offsets[i]
                let h = slipH - offsets[i] * 1.4
                let rect = CGRect(x: x, y: y, width: slipW, height: h)
                let slipPath = Path(roundedRect: rect, cornerRadius: corner)
                context.fill(slipPath, with: .color(tint.opacity(0.18)))
                context.stroke(slipPath, with: .color(tint.opacity(0.92)), lineWidth: max(1.1, side * 0.028))

                // Binding wraps at the three cord crossings
                for frac in cordFractions {
                    let cy = topY + slipH * frac + side * 0.012
                    var tie = Path()
                    tie.move(to: CGPoint(x: x + slipW * 0.14, y: cy))
                    tie.addLine(to: CGPoint(x: x + slipW * 0.86, y: cy))
                    context.stroke(tie, with: .color(tint), lineWidth: max(1.1, side * 0.03))
                }

                // Vertical calligraphy strokes on slip face
                var stroke = Path()
                let cx = x + slipW * 0.5
                stroke.move(to: CGPoint(x: cx, y: y + h * 0.12))
                stroke.addLine(to: CGPoint(x: cx, y: y + h * 0.20))
                stroke.move(to: CGPoint(x: cx, y: y + h * 0.34))
                stroke.addLine(to: CGPoint(x: cx, y: y + h * 0.44))
                stroke.move(to: CGPoint(x: cx, y: y + h * 0.58))
                stroke.addLine(to: CGPoint(x: cx, y: y + h * 0.68))
                context.stroke(stroke, with: .color(tint.opacity(0.55)), lineWidth: max(0.9, side * 0.022))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// English Emblem (default 48×48): bidirectional letter loop with opposing directional arrowheads.
struct SLEnglishGlyph: View {
    var size: CGFloat = 48
    var tint: Color = SLStudyPalette.english

    var body: some View {
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
            let r = side * 0.34
            let lw = max(1.2, side * 0.038)

            // Upper clockwise arc (from 205° to 345°)
            var topArc = Path()
            topArc.addArc(center: center, radius: r, startAngle: .degrees(205), endAngle: .degrees(345), clockwise: false)
            context.stroke(topArc, with: .color(tint.opacity(0.92)), style: StrokeStyle(lineWidth: lw, lineCap: .round))

            // Upper arrowhead at 345°
            let topEnd = CGPoint(x: center.x + cos(-15 * .pi / 180) * r, y: center.y + sin(-15 * .pi / 180) * r)
            var topHead = Path()
            topHead.move(to: CGPoint(x: topEnd.x - side * 0.09, y: topEnd.y - side * 0.06))
            topHead.addLine(to: topEnd)
            topHead.addLine(to: CGPoint(x: topEnd.x + side * 0.02, y: topEnd.y - side * 0.11))
            context.stroke(topHead, with: .color(tint.opacity(0.92)), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            // Lower counter-flow arc (from 25° to 165°)
            var botArc = Path()
            botArc.addArc(center: center, radius: r, startAngle: .degrees(25), endAngle: .degrees(165), clockwise: false)
            context.stroke(botArc, with: .color(tint.opacity(0.75)), style: StrokeStyle(lineWidth: lw, lineCap: .round))

            // Lower arrowhead at 165°
            let botEnd = CGPoint(x: center.x + cos(165 * .pi / 180) * r, y: center.y + sin(165 * .pi / 180) * r)
            var botHead = Path()
            botHead.move(to: CGPoint(x: botEnd.x + side * 0.09, y: botEnd.y + side * 0.06))
            botHead.addLine(to: botEnd)
            botHead.addLine(to: CGPoint(x: botEnd.x - side * 0.02, y: botEnd.y + side * 0.11))
            context.stroke(botHead, with: .color(tint.opacity(0.75)), style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            // Inner subtle ring and bilateral letter pair "Aa"
            let innerR = side * 0.21
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - innerR, y: center.y - innerR, width: innerR * 2, height: innerR * 2)),
                with: .color(tint.opacity(0.13))
            )
            let letters = Text("Aa").font(.system(size: max(9, side * 0.28), weight: .semibold, design: .serif))
            context.draw(letters.foregroundColor(tint), at: center)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Math I Emblem (default 48×48): intersecting crystal prisms overlaid with a smooth function curve.
struct SLMathGlyph: View {
    var size: CGFloat = 48
    var tint: Color = SLStudyPalette.math1

    var body: some View {
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width * 0.5
            let cy = canvasSize.height * 0.5
            let lw = max(1.1, side * 0.03)

            // Primary crystal diamond
            var crystalA = Path()
            crystalA.move(to: CGPoint(x: cx - side * 0.05, y: cy - side * 0.38))
            crystalA.addLine(to: CGPoint(x: cx + side * 0.22, y: cy - side * 0.04))
            crystalA.addLine(to: CGPoint(x: cx - side * 0.05, y: cy + side * 0.36))
            crystalA.addLine(to: CGPoint(x: cx - side * 0.32, y: cy - side * 0.04))
            crystalA.closeSubpath()
            context.fill(crystalA, with: .color(tint.opacity(0.14)))
            context.stroke(crystalA, with: .color(tint.opacity(0.86)), lineWidth: lw)

            // Intersecting rotated prism facet
            var crystalB = Path()
            crystalB.move(to: CGPoint(x: cx + side * 0.14, y: cy - side * 0.28))
            crystalB.addLine(to: CGPoint(x: cx + side * 0.37, y: cy + side * 0.04))
            crystalB.addLine(to: CGPoint(x: cx + side * 0.08, y: cy + side * 0.34))
            crystalB.addLine(to: CGPoint(x: cx - side * 0.15, y: cy + side * 0.02))
            crystalB.closeSubpath()
            context.fill(crystalB, with: .color(tint.opacity(0.10)))
            context.stroke(crystalB, with: .color(tint.opacity(0.58)), lineWidth: lw * 0.9)

            // Smooth cubic/sine function curve piercing across the crystal
            var curve = Path()
            let leftX = cx - side * 0.36
            let rightX = cx + side * 0.36
            for step in 0...28 {
                let t = Double(step) / 28.0
                let x = leftX + (rightX - leftX) * CGFloat(t)
                let y = cy - CGFloat(sin((t - 0.5) * .pi * 1.45)) * side * 0.21
                if step == 0 { curve.move(to: CGPoint(x: x, y: y)) }
                else { curve.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(curve, with: .color(tint), style: StrokeStyle(lineWidth: max(1.4, side * 0.042), lineCap: .round))

            // Inflection / tangent highlight dot
            let dotR = side * 0.045
            context.fill(
                Path(ellipseIn: CGRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(tint)
            )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// IT Intro Emblem (default 48×48): square IC chip with four-side pins and internal 0/1 binary matrix (never an icosahedron).
struct SLITGlyph: View {
    var size: CGFloat = 48
    var tint: Color = SLStudyPalette.itIntro

    var body: some View {
        Canvas { context, canvasSize in
            let side = min(canvasSize.width, canvasSize.height)
            let cx = canvasSize.width * 0.5
            let cy = canvasSize.height * 0.5
            let bodySide = side * 0.56
            let bodyRect = CGRect(x: cx - bodySide * 0.5, y: cy - bodySide * 0.5, width: bodySide, height: bodySide)
            let pinLen = side * 0.11
            let lw = max(1.1, side * 0.03)

            // Four-sided IC pins (3 pins per edge)
            var pins = Path()
            let offsets: [CGFloat] = [-0.26, 0.0, 0.26]
            for off in offsets {
                let px = cx + bodySide * off
                let py = cy + bodySide * off
                // Top & bottom
                pins.move(to: CGPoint(x: px, y: bodyRect.minY - pinLen))
                pins.addLine(to: CGPoint(x: px, y: bodyRect.minY))
                pins.move(to: CGPoint(x: px, y: bodyRect.maxY))
                pins.addLine(to: CGPoint(x: px, y: bodyRect.maxY + pinLen))
                // Left & right
                pins.move(to: CGPoint(x: bodyRect.minX - pinLen, y: py))
                pins.addLine(to: CGPoint(x: bodyRect.minX, y: py))
                pins.move(to: CGPoint(x: bodyRect.maxX, y: py))
                pins.addLine(to: CGPoint(x: bodyRect.maxX + pinLen, y: py))
            }
            context.stroke(pins, with: .color(tint.opacity(0.75)), style: StrokeStyle(lineWidth: lw, lineCap: .round))

            // Square IC package
            let chipPath = Path(roundedRect: bodyRect, cornerRadius: side * 0.08)
            context.fill(chipPath, with: .color(tint.opacity(0.16)))
            context.stroke(chipPath, with: .color(tint.opacity(0.95)), lineWidth: max(1.2, side * 0.032))

            // Inner 2×2 "0 / 1" binary matrix
            let fontSize = max(7.5, side * 0.17)
            let bits = [("0", -0.20, -0.18), ("1", 0.20, -0.18), ("1", -0.20, 0.18), ("0", 0.20, 0.18)]
            for (bit, dx, dy) in bits {
                let text = Text(bit).font(.system(size: fontSize, weight: .bold, design: .monospaced))
                context.draw(
                    text.foregroundColor(tint.opacity(bit == "1" ? 0.96 : 0.62)),
                    at: CGPoint(x: cx + bodySide * dx, y: cy + bodySide * dy)
                )
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct SLSubjectGlyph: View {
    let subjectCode: String
    var size: CGFloat = 48
    var tint: Color? = nil

    var body: some View {
        switch subjectCode {
        case "politics":
            SLPoliticsGlyph(size: size, tint: tint ?? SLStudyPalette.politics)
        case "english":
            SLEnglishGlyph(size: size, tint: tint ?? SLStudyPalette.english)
        case "math1":
            SLMathGlyph(size: size, tint: tint ?? SLStudyPalette.math1)
        case "it_intro":
            SLITGlyph(size: size, tint: tint ?? SLStudyPalette.itIntro)
        default:
            SLCore500Glyph(size: size, tint: tint ?? SLMistPalette.ink)
        }
    }
}
