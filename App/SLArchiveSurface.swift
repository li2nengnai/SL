import SwiftUI

// MARK: - 1. Curved Glass Contour & Bottom-Strict Pocket Mouth Clip

/// Subtle convex-arched glass plate contour (`174 × 208pt`, corner radius `20pt`, top arch `~3pt`, side bow `~1.75pt`).
struct SLCurvedArchiveShape: InsettableShape {
    var cornerRadius: CGFloat = 20
    var topArch: CGFloat = 3.0
    var sideBow: CGFloat = 1.75
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> SLCurvedArchiveShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 4, r.height > 4 else { return Path(r) }
        let cr = min(max(2, cornerRadius - insetAmount), min(r.width, r.height) * 0.35)
        let arch = min(topArch, r.height * 0.04)
        let bow = min(sideBow, r.width * 0.03)

        var path = Path()
        // Top-left corner into gently arched top rim (~3pt crown)
        path.move(to: CGPoint(x: r.minX, y: r.minY + arch + cr))
        path.addQuadCurve(
            to: CGPoint(x: r.minX + cr, y: r.minY + arch * 0.35),
            control: CGPoint(x: r.minX, y: r.minY + arch * 0.35)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.maxX - cr, y: r.minY + arch * 0.35),
            control: CGPoint(x: r.midX, y: r.minY - arch * 0.65)
        )
        // Top-right corner into subtly bowed right vertical edge (~1.75pt)
        path.addQuadCurve(
            to: CGPoint(x: r.maxX, y: r.minY + arch + cr),
            control: CGPoint(x: r.maxX, y: r.minY + arch * 0.35)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.maxX, y: r.maxY - cr),
            control: CGPoint(x: r.maxX + bow, y: r.midY)
        )
        // Bottom-right corner & bottom edge
        path.addQuadCurve(
            to: CGPoint(x: r.maxX - cr, y: r.maxY),
            control: CGPoint(x: r.maxX, y: r.maxY)
        )
        path.addLine(to: CGPoint(x: r.minX + cr, y: r.maxY))
        // Bottom-left corner & subtly bowed left vertical edge (~1.75pt)
        path.addQuadCurve(
            to: CGPoint(x: r.minX, y: r.maxY - cr),
            control: CGPoint(x: r.minX, y: r.maxY)
        )
        path.addQuadCurve(
            to: CGPoint(x: r.minX, y: r.minY + arch + cr),
            control: CGPoint(x: r.minX - bow, y: r.midY)
        )
        path.closeSubpath()
        return path
    }
}

/// Strict bottom-clipping mask for the 3 inner pages: allows fanned pages to rise up to `50pt` above the top lip
/// (supporting `1.18x` close-up inspect expansion) while hard-clipping along the folder's exact `20pt` rounded bottom.
private struct SLArchiveInnerMouthClip: Shape {
    var headroom: CGFloat = 50
    var bottomCornerRadius: CGFloat = 20

    func path(in rect: CGRect) -> Path {
        let cr = min(bottomCornerRadius, min(rect.width, rect.height) * 0.35)
        let topY = rect.minY - headroom
        let leftX = rect.minX - 18
        let rightX = rect.maxX + 12

        var path = Path()
        path.move(to: CGPoint(x: leftX, y: topY))
        path.addLine(to: CGPoint(x: rightX, y: topY))
        path.addLine(to: CGPoint(x: rightX, y: rect.maxY - cr))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cr))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - cr, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + cr, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - cr),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: leftX, y: rect.maxY - cr))
        path.closeSubpath()
        return path
    }
}

// MARK: - 2. Seven-Layer Optical Curved Glass Slice Surface

struct SLArchiveSliceSurface: View {
    static let sliceWidth: CGFloat = 174
    static let sliceHeight: CGFloat = 208
    static let outerCornerRadius: CGFloat = 20
    static let innerPageCornerRadius: CGFloat = 14
    static let haloRadius: CGFloat = 116

    let item: SLGlassArchiveItem
    /// Signed distance `index - q` from continuous scroll focus.
    let signedDistance: Double
    /// Smoothstep focus weight `t = clamp(1 - |d|/0.80, 0, 1)`, `focus = t²(3 - 2t)`.
    let focusWeight: CGFloat
    /// Theme color of whichever module currently holds focal spotlight (drives 18% / 7% neighbor side bleed).
    let activeFocalColor: Color
    /// Subtle spring settle multiplier (`~1.0`) triggered when magnetic docking completes.
    let settleMultiplier: CGFloat
    /// Close-up inspect interpolation (`0` in browse state, `1` in `1.18x` inspect state).
    var inspectProgress: CGFloat = 0
    let lowPower: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var absDistance: Double { abs(signedDistance) }

    private var moduleColor: Color {
        SLStudyPalette.moduleColor(item.kind, for: scheme)
    }

    /// Neighbor side color bleed: 1st neighbor `18%`, 2nd neighbor `7%`, `>= 2.6` pure neutral white; off in Low Power.
    private var neighborBleedOpacity: Double {
        guard !lowPower, !reduceTransparency else { return 0 }
        let r = absDistance
        guard r >= 0.45 && r < 2.60 else { return 0 }
        if r <= 1.0 {
            let u = (r - 0.45) / 0.55
            return 0.18 * u
        }
        if r <= 2.0 {
            let u = (r - 1.0) / 1.0
            return 0.18 + (0.07 - 0.18) * u
        }
        let u = (r - 2.0) / 0.60
        return 0.07 * (1.0 - u)
    }

    var body: some View {
        let glassShape = SLCurvedArchiveShape(cornerRadius: Self.outerCornerRadius)

        ZStack {
            // Layer 1: Focal-only radial color halo (radius 116pt, peak opacity 22%)
            if focusWeight > 0.01 && !reduceTransparency && !lowPower {
                Circle()
                    .fill(
                        RadialGradient(
                            stops: [
                                .init(color: moduleColor.opacity(0.22 * Double(focusWeight)), location: 0.0),
                                .init(color: moduleColor.opacity(0.08 * Double(focusWeight)), location: 0.54),
                                .init(color: .clear, location: 1.0)
                            ],
                            center: .center,
                            startRadius: 6,
                            endRadius: Self.haloRadius
                        )
                    )
                    .frame(width: Self.haloRadius * 2, height: Self.haloRadius * 2)
                    .allowsHitTesting(false)
            }

            // Layers 2..7 composed inside the 174 × 208 curved glass folder
            ZStack(alignment: .bottom) {
                // Layer 2: Back tinted glass plate + neighbor 18% / 7% edge color transmission
                backGlassPlate(shape: glassShape)

                // Layers 3, 4, 5: Bottom-anchored 3-tier inner pages strictly clipped along folder bottom
                innerPagesStack
                    .frame(width: Self.sliceWidth, height: Self.sliceHeight, alignment: .bottom)
                    .clipShape(SLArchiveInnerMouthClip(headroom: 50, bottomCornerRadius: Self.outerCornerRadius))

                // Layers 6 & 7: Front curved translucent glass film + 4-tier curved thick rim
                frontCurvedGlassAndThickRim

                // Single-layer crisp module metadata etched onto the front glass lower face
                frontGlassMetadataOverlay
            }
            .frame(width: Self.sliceWidth, height: Self.sliceHeight)
            .shadow(
                color: lowPower ? .clear : SLStudyPalette.ambientShadow(for: scheme),
                radius: lowPower ? 0 : (14 + 6 * focusWeight),
                x: 0,
                y: lowPower ? 0 : (8 + 4 * focusWeight)
            )
        }
        .frame(width: Self.sliceWidth, height: Self.sliceHeight)
    }

    // MARK: Layer 2 — Back Tinted Glass Plate

    @ViewBuilder
    private func backGlassPlate(shape: SLCurvedArchiveShape) -> some View {
        let isDark = scheme == .dark
        let baseNeutral = SLStudyPalette.neutralGlass(for: scheme)
        let baseAlpha: Double = reduceTransparency ? 0.96 : (isDark ? 0.34 : 0.42)
        let focalTintAlpha: Double = Double(focusWeight) * (isDark ? 0.26 : 0.18)
        let bleed = neighborBleedOpacity
        let bleedFromLeading = signedDistance > 0

        ZStack {
            shape.fill(baseNeutral.opacity(baseAlpha))

            if focalTintAlpha > 0.005 {
                shape.fill(moduleColor.opacity(focalTintAlpha))
            }

            if bleed > 0.003 && !reduceTransparency {
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: activeFocalColor.opacity(bleed), location: 0.0),
                            .init(color: activeFocalColor.opacity(bleed * 0.32), location: 0.42),
                            .init(color: .clear, location: 0.85)
                        ],
                        startPoint: bleedFromLeading ? .leading : .trailing,
                        endPoint: bleedFromLeading ? .trailing : .leading
                    )
                )
            }
        }
    }

    // MARK: Layers 3..5 — Three-Tier Fanning Inner Pages

    @ViewBuilder
    private var innerPagesStack: some View {
        let inspectBoost: CGFloat = 1.0 + 0.18 * min(1.0, max(0.0, inspectProgress))
        let fan: CGFloat = reduceMotion ? 0.0 : min(1.32, max(0.0, focusWeight * settleMultiplier * inspectBoost))
        if focusWeight > 0.02 && !lowPower && !reduceMotion {
            ZStack(alignment: .bottom) {
                // Back page: 146 × 180, dx -10, dy -24, extraY +10°, extraZ -4°, scale 0.95 (ruled texture only)
                SLArchiveRuledSheetView(
                    width: 146,
                    height: 180,
                    tier: 2,
                    accent: moduleColor,
                    kind: nil
                )
                .scaleEffect(1.0 - 0.05 * fan, anchor: .bottom)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(-4.0 * fan)), anchor: .bottom)
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0 : Double(10.0 * fan)),
                    axis: (x: 0, y: 1, z: 0),
                    anchor: .bottom,
                    perspective: 0.34
                )
                .offset(x: -10.0 * fan, y: -24.0 * fan)

                // Middle page: 148 × 182, dx -5, dy -16, extraY +5°, extraZ -2°, scale 0.975 (ruled texture only)
                SLArchiveRuledSheetView(
                    width: 148,
                    height: 182,
                    tier: 1,
                    accent: moduleColor,
                    kind: nil
                )
                .scaleEffect(1.0 - 0.025 * fan, anchor: .bottom)
                .rotationEffect(.degrees(reduceMotion ? 0 : Double(-2.0 * fan)), anchor: .bottom)
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0 : Double(5.0 * fan)),
                    axis: (x: 0, y: 1, z: 0),
                    anchor: .bottom,
                    perspective: 0.34
                )
                .offset(x: -5.0 * fan, y: -16.0 * fan)

                // Front page: 150 × 184, dx 0, dy -8, extraY 0°, extraZ 0°, scale 1.00 (minimal diagram + short lines)
                SLArchiveRuledSheetView(
                    width: 150,
                    height: 184,
                    tier: 0,
                    accent: moduleColor,
                    kind: item.kind
                )
                .offset(x: 0, y: -8.0 * fan)
            }
            .padding(.bottom, 10)
        } else {
            // Non-focus simplified lightweight paper silhouette (zero 3D sub-transforms)
            SLArchiveSimplifiedPaperView(width: 148, height: 178)
                .padding(.bottom, 10)
        }
    }

    // MARK: Layers 6 & 7 — Front Curved Translucent Glass & Four-Tier Thick Rim

    private var frontCurvedGlassAndThickRim: some View {
        let isDark = scheme == .dark
        let f = Double(min(1, max(0, focusWeight)))
        let hairline = 1.0 / max(1.0, displayScale)
        let theme = moduleColor
        let focalTint = activeFocalColor
        let bleed = neighborBleedOpacity
        let bleedLeading = signedDistance > 0

        // Exact Section 4.3 front coat opacities
        let neutralTopAlpha: Double = isDark ? 0.18 : 0.34
        let neutralMistAlpha: Double = isDark ? 0.12 : 0.16
        let focusTopAlpha: Double = isDark ? 0.42 : 0.32
        let focusBottomAlpha: Double = isDark ? 0.56 : 0.40

        // Exact Section 4.3 four-tier thick rim opacities
        let primarySpecAlpha: Double = isDark ? 0.72 : 0.88
        let secondarySpecAlpha: Double = isDark ? 0.28 : 0.46
        let backlitDarkAlpha: Double = isDark ? 0.23 : 0.13

        return Canvas { context, size in
            let fullRect = CGRect(origin: .zero, size: size)
            let outerShape = SLCurvedArchiveShape(cornerRadius: Self.outerCornerRadius)
            let outerPath = outerShape.path(in: fullRect)

            if reduceTransparency {
                let solidBase = isDark ? SLStudyPalette.darkGlassBase : SLStudyPalette.lightSkyMid
                context.fill(outerPath, with: .color(solidBase.opacity(0.92)))
                if f > 0.01 {
                    context.fill(outerPath, with: .color(theme.opacity(0.28 * f)))
                }
            } else {
                // Non-focus neutral translucent coat + inner mist
                let nonFocusWeight = 1.0 - f
                if nonFocusWeight > 0.005 {
                    context.fill(
                        outerPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.white.opacity(neutralTopAlpha * nonFocusWeight),
                                Color.white.opacity(neutralMistAlpha * nonFocusWeight)
                            ]),
                            startPoint: CGPoint(x: size.width * 0.5, y: 0),
                            endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                        )
                    )
                }

                // Focus module theme coat (42% / 32% top -> 56% / 40% bottom depth)
                if f > 0.005 {
                    context.fill(
                        outerPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                theme.opacity(focusTopAlpha * f),
                                theme.opacity(focusBottomAlpha * f)
                            ]),
                            startPoint: CGPoint(x: size.width * 0.5, y: 12),
                            endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                        )
                    )
                }

                // Diagonal specular glass sheen across curved front plate
                context.fill(
                    outerPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color.white.opacity(isDark ? 0.14 : 0.28), location: 0.0),
                            .init(color: .clear, location: 0.42),
                            .init(color: Color.white.opacity(isDark ? 0.04 : 0.10), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: size.width * 0.85, y: 0),
                        endPoint: CGPoint(x: size.width * 0.15, y: size.height)
                    )
                )

                // Subtle neighbor side rim bleed (18% on 1st neighbor, 7% on 2nd neighbor)
                if bleed > 0.003 {
                    let edgePath = outerShape.inset(by: 1.2).path(in: fullRect)
                    context.stroke(
                        edgePath,
                        with: .linearGradient(
                            Gradient(colors: [
                                focalTint.opacity(min(0.65, bleed * 2.2)),
                                .clear
                            ]),
                            startPoint: CGPoint(x: bleedLeading ? 0 : size.width, y: size.height * 0.45),
                            endPoint: CGPoint(x: bleedLeading ? size.width * 0.55 : size.width * 0.45, y: size.height * 0.55)
                        ),
                        lineWidth: 2.2
                    )
                }
            }

            // Tier 3 of Thick Rim: 2.8pt translucent curved edge thickness band
            let bandPath = outerShape.inset(by: 1.4).path(in: fullRect)
            let bandTint = f > 0.2 ? theme : Color.white
            context.stroke(
                bandPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(isDark ? 0.16 : 0.30), location: 0.0),
                        .init(color: bandTint.opacity(isDark ? 0.13 : 0.18), location: 0.52),
                        .init(color: Color.white.opacity(isDark ? 0.04 : 0.08), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: size.width * 0.85, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                ),
                lineWidth: 2.8
            )

            // Tier 4 of Thick Rim: Backlit side dark rim (Dark 23% / Light 13% along receding left & bottom edge)
            let darkRimPath = outerShape.inset(by: 0.7).path(in: fullRect)
            context.stroke(
                darkRimPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: Color.black.opacity(backlitDarkAlpha * 0.55), location: 0.48),
                        .init(color: Color.black.opacity(backlitDarkAlpha), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: size.width, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                ),
                lineWidth: 1.1
            )

            // Tier 2 of Thick Rim: Inward 0.8pt secondary specular reflection (Dark 28% / Light 46%)
            let secondaryPath = outerShape.inset(by: hairline + 0.9).path(in: fullRect)
            context.stroke(
                secondaryPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(secondarySpecAlpha), location: 0.0),
                        .init(color: Color.white.opacity(secondarySpecAlpha * 0.65), location: 0.46),
                        .init(color: .clear, location: 0.88)
                    ]),
                    startPoint: CGPoint(x: size.width * 0.82, y: 0),
                    endPoint: CGPoint(x: size.width * 0.12, y: size.height)
                ),
                lineWidth: 0.8
            )

            // Tier 1 of Thick Rim: Outermost 1/displayScale primary specular reflection (Dark 72% / Light 88%)
            let primaryPath = outerShape.inset(by: hairline * 0.5).path(in: fullRect)
            context.stroke(
                primaryPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color.white.opacity(primarySpecAlpha), location: 0.0),
                        .init(color: Color.white.opacity(primarySpecAlpha * 0.76), location: 0.36),
                        .init(color: Color.white.opacity(primarySpecAlpha * 0.22), location: 0.78),
                        .init(color: Color.white.opacity(primarySpecAlpha * 0.08), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: size.width * 0.78, y: 0),
                    endPoint: CGPoint(x: size.width * 0.16, y: size.height)
                ),
                lineWidth: hairline
            )
        }
        .allowsHitTesting(false)
    }

    // MARK: Single-Layer Front Glass Metadata

    private var frontGlassMetadataOverlay: some View {
        let isDark = scheme == .dark
        let f = Double(focusWeight)
        let edgeAttenuation = max(0.28, 1.0 - max(0, absDistance - 0.6) * 0.28)
        let titleColor: Color = f > 0.35
            ? (isDark ? SLStudyPalette.darkPrimaryInk : Color.white)
            : SLStudyPalette.ink(for: scheme).opacity(edgeAttenuation)
        let subColor: Color = f > 0.35
            ? (isDark ? Color.white.opacity(0.84) : Color.white.opacity(0.92))
            : SLStudyPalette.secondaryInk(for: scheme).opacity(edgeAttenuation * 0.9)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.code)
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .foregroundStyle(titleColor.opacity(0.86))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule(style: .continuous)
                            .fill(f > 0.35 ? Color.black.opacity(0.20) : moduleColor.opacity(isDark ? 0.24 : 0.16))
                    )

                Spacer(minLength: 4)

                Image(systemName: item.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(titleColor.opacity(0.92))
            }

            Spacer(minLength: 0)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)

                if absDistance < 1.65 {
                    Text(item.shortBadge)
                        .font(.caption2.monospacedDigit().weight(.medium))
                        .foregroundStyle(subColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .opacity(max(0.16, 1.0 - 0.84 * Double(focusWeight)))
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 14)
        .frame(width: Self.sliceWidth, height: Self.sliceHeight, alignment: .bottomLeading)
        .background(alignment: .bottom) {
            if f > 0.15 {
                // Subtle lower legibility scrim inside the curved glass bottom
                SLCurvedArchiveShape(cornerRadius: Self.outerCornerRadius)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.42),
                                .init(color: Color.black.opacity((isDark ? 0.26 : 0.22) * f), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 3. Inner Sheet Textures (Front Minimal Vector Motif + Back/Mid Document Rules, Zero Text Overlap)

private struct SLArchiveRuledSheetView: View {
    let width: CGFloat
    let height: CGFloat
    let tier: Int // 0 = front, 1 = middle, 2 = back
    let accent: Color
    let kind: SLStudyModuleKind?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let isDark = scheme == .dark
        let hairline = 1.0 / max(1.0, displayScale)
        let paperAlpha: Double = {
            switch tier {
            case 0: return isDark ? 0.90 : 0.96
            case 1: return isDark ? 0.74 : 0.86
            default: return isDark ? 0.58 : 0.74
            }
        }()
        let paperTone = isDark
            ? Color(red: 236.0 / 255.0, green: 241.0 / 255.0, blue: 244.0 / 255.0).opacity(paperAlpha)
            : Color(red: 253.0 / 255.0, green: 251.0 / 255.0, blue: 247.0 / 255.0).opacity(paperAlpha)

        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let sheetPath = Path(roundedRect: rect, cornerRadius: SLArchiveSliceSurface.innerPageCornerRadius)
            context.fill(sheetPath, with: .color(paperTone))

            // Crisp paper edge stroke
            context.stroke(
                sheetPath,
                with: .color(isDark ? Color.white.opacity(0.32) : SLStudyPalette.lightPrimaryInk.opacity(0.10)),
                lineWidth: hairline
            )

            // Top accent header bar on each sheet
            let topBarRect = CGRect(x: 14, y: 13, width: tier == 0 ? 38 : 28, height: 3.5)
            context.fill(
                Path(roundedRect: topBarRect, cornerRadius: 1.75),
                with: .color(accent.opacity(tier == 0 ? 0.88 : 0.48))
            )

            let ruleColor = SLStudyPalette.lightPrimaryInk.opacity(tier == 0 ? 0.13 : 0.09)
            if tier == 0, let kind {
                drawFrontMinimalMotif(in: &context, size: size, kind: kind, accent: accent, ruleColor: ruleColor)
            } else {
                // Middle & back pages: pure document ruled texture lines only
                var rules = Path()
                let rows: [CGFloat] = [28, 39, 50, 64, 75]
                for (i, y) in rows.enumerated() {
                    let rightMargin: CGFloat = (i % 2 == 0) ? 18 : 34
                    rules.move(to: CGPoint(x: 14, y: y))
                    rules.addLine(to: CGPoint(x: size.width - rightMargin, y: y))
                }
                context.stroke(rules, with: .color(ruleColor), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func drawFrontMinimalMotif(
        in context: inout GraphicsContext,
        size: CGSize,
        kind: SLStudyModuleKind,
        accent: Color,
        ruleColor: Color
    ) {
        let cx = size.width * 0.5
        let motifTop: CGFloat = 28

        switch kind {
        case .notes:
            // Minimalist margin spine + three short notebook lines
            var margin = Path()
            margin.move(to: CGPoint(x: 24, y: motifTop))
            margin.addLine(to: CGPoint(x: 24, y: motifTop + 44))
            context.stroke(margin, with: .color(accent.opacity(0.65)), lineWidth: 1.5)

            var lines = Path()
            for (idx, y) in [motifTop + 6, motifTop + 18, motifTop + 30, motifTop + 42].enumerated() {
                lines.move(to: CGPoint(x: 32, y: y))
                lines.addLine(to: CGPoint(x: size.width - (idx == 3 ? 42 : 20), y: y))
            }
            context.stroke(lines, with: .color(ruleColor), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

        case .knowledgeMap:
            // Minimalist 4-node graph constellation
            let p0 = CGPoint(x: cx - 26, y: motifTop + 26)
            let p1 = CGPoint(x: cx + 2, y: motifTop + 10)
            let p2 = CGPoint(x: cx + 28, y: motifTop + 24)
            let p3 = CGPoint(x: cx - 2, y: motifTop + 38)
            var edges = Path()
            edges.move(to: p0); edges.addLine(to: p1); edges.addLine(to: p2)
            edges.move(to: p1); edges.addLine(to: p3); edges.addLine(to: p0)
            context.stroke(edges, with: .color(accent.opacity(0.62)), lineWidth: 1.4)
            for (idx, pt) in [p0, p1, p2, p3].enumerated() {
                let r: CGFloat = idx == 1 ? 4.5 : 3.2
                context.fill(
                    Path(ellipseIn: CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)),
                    with: .color(idx == 1 ? accent : accent.opacity(0.75))
                )
            }

        case .flashcards:
            // Overlapping flashcard silhouettes
            let backCard = CGRect(x: cx - 24, y: motifTop + 4, width: 52, height: 34)
            let frontCard = CGRect(x: cx - 30, y: motifTop + 10, width: 52, height: 34)
            context.stroke(Path(roundedRect: backCard, cornerRadius: 6), with: .color(accent.opacity(0.45)), lineWidth: 1.3)
            let fp = Path(roundedRect: frontCard, cornerRadius: 6)
            context.fill(fp, with: .color(accent.opacity(0.14)))
            context.stroke(fp, with: .color(accent.opacity(0.85)), lineWidth: 1.4)

        case .practice:
            // Three choice dots + crisp check stroke
            for row in 0..<3 {
                let y = motifTop + 8 + CGFloat(row) * 13
                let dotRect = CGRect(x: 18, y: y - 3, width: 6, height: 6)
                context.fill(
                    Path(ellipseIn: dotRect),
                    with: .color(row == 1 ? accent : ruleColor)
                )
                var bar = Path()
                bar.move(to: CGPoint(x: 30, y: y))
                bar.addLine(to: CGPoint(x: size.width - (row == 1 ? 26 : 38), y: y))
                context.stroke(
                    bar,
                    with: .color(row == 1 ? accent.opacity(0.72) : ruleColor),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                )
            }

        case .mistakes:
            // Bookmark ribbon flag + short review bars
            var flag = Path()
            let fx = size.width - 30
            flag.move(to: CGPoint(x: fx, y: motifTop))
            flag.addLine(to: CGPoint(x: fx + 14, y: motifTop))
            flag.addLine(to: CGPoint(x: fx + 14, y: motifTop + 24))
            flag.addLine(to: CGPoint(x: fx + 7, y: motifTop + 18))
            flag.addLine(to: CGPoint(x: fx, y: motifTop + 24))
            flag.closeSubpath()
            context.fill(flag, with: .color(accent.opacity(0.82)))

            var bars = Path()
            bars.move(to: CGPoint(x: 16, y: motifTop + 14)); bars.addLine(to: CGPoint(x: fx - 12, y: motifTop + 14))
            bars.move(to: CGPoint(x: 16, y: motifTop + 28)); bars.addLine(to: CGPoint(x: size.width - 26, y: motifTop + 28))
            context.stroke(bars, with: .color(ruleColor), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

        case .mockExam:
            // 500-point dial gauge arc
            let dialCenter = CGPoint(x: cx, y: motifTop + 26)
            var track = Path()
            track.addArc(center: dialCenter, radius: 19, startAngle: .degrees(145), endAngle: .degrees(395), clockwise: false)
            context.stroke(track, with: .color(ruleColor), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            var activeArc = Path()
            activeArc.addArc(center: dialCenter, radius: 19, startAngle: .degrees(145), endAngle: .degrees(325), clockwise: false)
            context.stroke(activeArc, with: .color(accent.opacity(0.88)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

        case .mathLab:
            // Smooth curve + tangent line segment
            var axis = Path()
            axis.move(to: CGPoint(x: 18, y: motifTop + 26))
            axis.addLine(to: CGPoint(x: size.width - 18, y: motifTop + 26))
            context.stroke(axis, with: .color(ruleColor), lineWidth: 1.0)

            var wave = Path()
            let x0: CGFloat = 20
            let span: CGFloat = size.width - 40
            for step in 0...20 {
                let u = CGFloat(step) / 20.0
                let x = x0 + span * u
                let y = motifTop + 26 - sin((u - 0.5) * .pi * 1.4) * 14
                if step == 0 { wave.move(to: CGPoint(x: x, y: y)) }
                else { wave.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(wave, with: .color(accent.opacity(0.90)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

        case .itLab:
            // 2×4 minimalist bit register cells
            let cellW: CGFloat = 12
            let cellH: CGFloat = 12
            let gap: CGFloat = 4
            let startX = cx - (4 * cellW + 3 * gap) * 0.5
            for row in 0..<2 {
                for col in 0..<4 {
                    let on = (row + col) % 2 == 1
                    let r = CGRect(
                        x: startX + CGFloat(col) * (cellW + gap),
                        y: motifTop + 6 + CGFloat(row) * (cellH + gap),
                        width: cellW,
                        height: cellH
                    )
                    let p = Path(roundedRect: r, cornerRadius: 3)
                    context.fill(p, with: .color(on ? accent.opacity(0.75) : ruleColor))
                }
            }
        }
    }
}

private struct SLArchiveSimplifiedPaperView: View {
    let width: CGFloat
    let height: CGFloat

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        let fill = isDark
            ? Color.white.opacity(0.24)
            : Color.white.opacity(0.76)
        RoundedRectangle(cornerRadius: SLArchiveSliceSurface.innerPageCornerRadius, style: .continuous)
            .fill(fill)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    Capsule()
                        .fill(Color.primary.opacity(0.14))
                        .frame(width: 28, height: 3)
                    Capsule()
                        .fill(Color.primary.opacity(0.09))
                        .frame(width: width - 36, height: 2.5)
                }
                .padding(14)
            }
            .frame(width: width, height: height)
            .allowsHitTesting(false)
    }
}
