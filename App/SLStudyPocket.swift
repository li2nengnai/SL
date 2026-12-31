import SwiftUI

// MARK: - 1. Canonical Pocket Geometry (Continuous Closed Path + Lip Profile)

/// Continuous archival pocket contour:
/// - Left ear: `0.00W...0.32W`, raised by `16pt`, corner radius `14pt`
/// - Smooth S-transition: `0.32W...0.44W` down to main lip (`y = 16pt`)
/// - Right thumb notch: `0.72W...0.89W`, extra dip `7pt` (`y = 23pt`)
/// - Bottom corners: `26pt`
struct SLPocketShape: InsettableShape {
    static let earWidthRatio: CGFloat = 0.32
    static let transitionEndRatio: CGFloat = 0.44
    static let notchStartRatio: CGFloat = 0.72
    static let notchEndRatio: CGFloat = 0.89
    static let earRaise: CGFloat = 16
    static let earCornerRadius: CGFloat = 14
    static let notchExtraDepth: CGFloat = 7
    static let bottomCornerRadius: CGFloat = 26

    var earRaise: CGFloat = SLPocketShape.earRaise
    var notchDepth: CGFloat = SLPocketShape.notchExtraDepth
    var bottomCornerRadius: CGFloat = SLPocketShape.bottomCornerRadius
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(earRaise, notchDepth) }
        set {
            earRaise = newValue.first
            notchDepth = newValue.second
        }
    }

    func inset(by amount: CGFloat) -> SLPocketShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    /// Analytical Y coordinate of the pocket's top lip at horizontal position `x` in `[0, width]`.
    /// Used both for lip highlight and for the `clipToLayer` dual-blur gradient mask to prevent horizontal hard cuts.
    static func lipY(
        at x: CGFloat,
        width: CGFloat,
        earRaise: CGFloat = SLPocketShape.earRaise,
        notchDepth: CGFloat = SLPocketShape.notchExtraDepth
    ) -> CGFloat {
        guard width > 0 else { return earRaise }
        let u = min(1, max(0, x / width))
        if u <= earWidthRatio {
            return 0
        }
        if u < transitionEndRatio {
            let t = (u - earWidthRatio) / (transitionEndRatio - earWidthRatio)
            let smooth = t * t * (3 - 2 * t)
            return earRaise * smooth
        }
        if u <= notchStartRatio || u >= notchEndRatio {
            return earRaise
        }
        let t = (u - notchStartRatio) / (notchEndRatio - notchStartRatio)
        let dip = sin(t * .pi)
        return earRaise + notchDepth * dip * dip
    }

    /// Open curve tracing only the sculpted top lip (for `1 / displayScale` specular rim highlight).
    func lipPath(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let w = max(r.width, 0)
        let h = max(r.height, 0)
        let raise = min(earRaise, h * 0.30)
        let dip = min(notchDepth, h * 0.16)
        let earR = min(Self.earCornerRadius, w * 0.14, max(4, h * 0.25))
        let rightTopR = min(14, w * 0.09, max(4, (h - raise) * 0.35))

        let earEndX = r.minX + w * Self.earWidthRatio
        let transEndX = r.minX + w * Self.transitionEndRatio
        let notchStartX = r.minX + w * Self.notchStartRatio
        let notchEndX = r.minX + w * Self.notchEndRatio
        let notchMidX = (notchStartX + notchEndX) * 0.5
        let lipBaseY = r.minY + raise

        var path = Path()
        path.move(to: CGPoint(x: r.minX, y: r.minY + earR))
        path.addQuadCurve(
            to: CGPoint(x: r.minX + earR, y: r.minY),
            control: CGPoint(x: r.minX, y: r.minY)
        )
        path.addLine(to: CGPoint(x: max(r.minX + earR, earEndX - earR * 0.65), y: r.minY))
        // Left ear crown curving smoothly into 0.32W..0.44W descent
        path.addCurve(
            to: CGPoint(x: transEndX, y: lipBaseY),
            control1: CGPoint(x: earEndX + w * 0.045, y: r.minY),
            control2: CGPoint(x: transEndX - w * 0.055, y: lipBaseY)
        )
        path.addLine(to: CGPoint(x: notchStartX, y: lipBaseY))
        // Right recessed thumb notch (0.72W..0.89W, +7pt)
        let notchHalf = (notchEndX - notchStartX) * 0.5
        path.addCurve(
            to: CGPoint(x: notchMidX, y: lipBaseY + dip),
            control1: CGPoint(x: notchStartX + notchHalf * 0.45, y: lipBaseY),
            control2: CGPoint(x: notchMidX - notchHalf * 0.45, y: lipBaseY + dip)
        )
        path.addCurve(
            to: CGPoint(x: notchEndX, y: lipBaseY),
            control1: CGPoint(x: notchMidX + notchHalf * 0.45, y: lipBaseY + dip),
            control2: CGPoint(x: notchEndX - notchHalf * 0.45, y: lipBaseY)
        )
        path.addLine(to: CGPoint(x: max(notchEndX, r.maxX - rightTopR), y: lipBaseY))
        path.addQuadCurve(
            to: CGPoint(x: r.maxX, y: lipBaseY + rightTopR),
            control: CGPoint(x: r.maxX, y: lipBaseY)
        )
        return path
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let w = max(r.width, 0)
        let h = max(r.height, 0)
        let botR = min(max(0, bottomCornerRadius - insetAmount), w * 0.45, h * 0.45)

        var path = lipPath(in: rect)
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - botR))
        path.addQuadCurve(
            to: CGPoint(x: r.maxX - botR, y: r.maxY),
            control: CGPoint(x: r.maxX, y: r.maxY)
        )
        path.addLine(to: CGPoint(x: r.minX + botR, y: r.maxY))
        path.addQuadCurve(
            to: CGPoint(x: r.minX, y: r.maxY - botR),
            control: CGPoint(x: r.minX, y: r.maxY)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - 2. Pocket Models & Materials

enum SLStudyPocketID: String, CaseIterable, Identifiable {
    case practice
    case memory
    case lab

    var id: String { rawValue }

    var accessibilityID: String {
        switch self {
        case .practice: return "pocket-practice"
        case .memory: return "pocket-memory"
        case .lab: return "pocket-lab"
        }
    }

    var quickAccessibilityID: String {
        switch self {
        case .practice: return "pocket-quick-practice"
        case .memory: return "pocket-quick-cards"
        case .lab: return "pocket-quick-graph"
        }
    }

    var quickRoute: String {
        switch self {
        case .practice: return "/practice"
        case .memory: return "/flashcards"
        case .lab: return "/math"
        }
    }

    var quickSymbol: String {
        switch self {
        case .practice: return "pencil.line"
        case .memory: return "rectangle.stack"
        case .lab: return "waveform.path.ecg"
        }
    }

    var quickLabel: String {
        switch self {
        case .practice: return "快速刷题"
        case .memory: return "快速背卡"
        case .lab: return "快速函数实验室"
        }
    }
}

enum SLStudyPocketMaterial {
    case smokedObsidian // 01: #181817 -> #0F0F10 @ 0.72, top white 0.24
    case warmPorcelain  // 02: #F5F4F0 @ 0.65
    case paleCeramic    // 03: #F0EBE8 @ 0.68

    var isDarkSurface: Bool {
        self == .smokedObsidian
    }

    func fillGradient(scheme: ColorScheme, reduceTransparency: Bool) -> Gradient {
        switch self {
        case .smokedObsidian:
            let alpha: Double = reduceTransparency ? 0.98 : 0.72
            return Gradient(colors: [
                SLStudyPalette.obsidianTop.opacity(alpha),
                SLStudyPalette.obsidianBottom.opacity(min(1, alpha + 0.04))
            ])
        case .warmPorcelain:
            if scheme == .dark {
                let alpha: Double = reduceTransparency ? 0.96 : 0.76
                return Gradient(colors: [
                    Color(red: 40/255, green: 39/255, blue: 37/255).opacity(alpha),
                    Color(red: 30/255, green: 29/255, blue: 28/255).opacity(alpha)
                ])
            }
            let alpha: Double = reduceTransparency ? 0.97 : 0.65
            return Gradient(colors: [
                SLStudyPalette.porcelainFill.opacity(alpha),
                SLStudyPalette.porcelainFill.opacity(min(1, alpha + 0.06))
            ])
        case .paleCeramic:
            if scheme == .dark {
                let alpha: Double = reduceTransparency ? 0.96 : 0.78
                return Gradient(colors: [
                    Color(red: 43/255, green: 39/255, blue: 37/255).opacity(alpha),
                    Color(red: 32/255, green: 29/255, blue: 28/255).opacity(alpha)
                ])
            }
            let alpha: Double = reduceTransparency ? 0.97 : 0.68
            return Gradient(colors: [
                SLStudyPalette.ceramicFill.opacity(alpha),
                SLStudyPalette.ceramicFill.opacity(min(1, alpha + 0.05))
            ])
        }
    }

    func lipHighlightColor(scheme: ColorScheme) -> Color {
        switch self {
        case .smokedObsidian:
            return Color.white.opacity(0.24)
        case .warmPorcelain, .paleCeramic:
            return scheme == .dark ? Color.white.opacity(0.20) : Color.white.opacity(0.86)
        }
    }

    func outerStrokeColor(scheme: ColorScheme) -> Color {
        switch self {
        case .smokedObsidian:
            return Color.white.opacity(0.14)
        case .warmPorcelain, .paleCeramic:
            return scheme == .dark ? Color.white.opacity(0.11) : SLMistPalette.panelOuterStroke
        }
    }

    func primaryInk(scheme: ColorScheme) -> Color {
        if isDarkSurface { return SLMistPalette.obsidianText }
        return SLStudyPalette.ink(for: scheme)
    }

    func secondaryInk(scheme: ColorScheme) -> Color {
        if isDarkSurface { return Color.white.opacity(0.64) }
        return SLStudyPalette.secondaryInk(for: scheme)
    }
}

struct SLStudyPocketCardSpec: Identifiable {
    let route: String
    let title: String
    let detail: String
    let icon: String
    let subjectCode: String
    let pigment: Color
    var id: String { route }
}

/// Abstract color-block descriptor fed to the Canvas dual-blur translucency layer (no text relayout).
struct SLStudyPocketColorSource {
    let xOffset: CGFloat
    let yLift: CGFloat
    let angleDegrees: Double
    let width: CGFloat
    let height: CGFloat
    let pigment: Color
    let paperColor: Color
}

// MARK: - 3. Dual-Radius Frosted Pocket Surface (Canvas + drawLayer + clipToLayer)

struct SLFrostedPocketCanvas: View {
    let material: SLStudyPocketMaterial
    let colorSources: [SLStudyPocketColorSource]
    let earRaise: CGFloat
    let notchDepth: CGFloat
    let bottomCornerRadius: CGFloat
    let lowPower: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let shape = SLPocketShape(
                earRaise: earRaise,
                notchDepth: notchDepth,
                bottomCornerRadius: bottomCornerRadius
            )
            let pocketPath = shape.path(in: rect)

            // 1. Dual-radius frosted translucency through the pocket wall (5pt lip 25% + 26pt body 75%)
            if !reduceTransparency {
                context.drawLayer { clipped in
                    clipped.clip(to: pocketPath)

                    if lowPower {
                        // Low-power degradation: single light pass without dual blur layers
                        clipped.drawLayer { layer in
                            layer.addFilter(.blur(radius: 10))
                            drawColorSources(in: &layer, size: size)
                        }
                    } else {
                        // Heavy blur body (26pt, bottom ~75%)
                        clipped.drawLayer { heavy in
                            heavy.addFilter(.blur(radius: 26))
                            drawColorSources(in: &heavy, size: size)
                        }

                        // Light blur lip band (5pt, top ~25%) following analytical lipY(x) with smooth alpha ramp
                        clipped.drawLayer { lipLayer in
                            lipLayer.clipToLayer { maskContext in
                                drawLipBandMask(in: &maskContext, size: size)
                            }
                            lipLayer.addFilter(.blur(radius: 5))
                            drawColorSources(in: &lipLayer, size: size)
                        }
                    }
                }
            }

            // 2. Material tint coat preserving translucent bleed
            context.fill(
                pocketPath,
                with: .linearGradient(
                    material.fillGradient(scheme: scheme, reduceTransparency: reduceTransparency),
                    startPoint: CGPoint(x: size.width * 0.5, y: 0),
                    endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                )
            )

            // 3. Outer subtle border + 1/displayScale pt lip specular highlight
            let hairline = 1.0 / max(1.0, displayScale)
            context.stroke(
                pocketPath,
                with: .color(material.outerStrokeColor(scheme: scheme)),
                lineWidth: hairline
            )

            let lipCurve = shape.lipPath(in: rect.insetBy(dx: hairline * 0.5, dy: hairline * 0.5))
            context.stroke(
                lipCurve,
                with: .color(material.lipHighlightColor(scheme: scheme)),
                lineWidth: hairline
            )
        }
        .shadow(
            color: lowPower
                ? .clear
                : (material.isDarkSurface || scheme == .dark ? Color.black.opacity(0.28) : SLMistPalette.panelAmbientShadow),
            radius: lowPower ? 0 : 14,
            y: lowPower ? 0 : 7
        )
    }

    private func drawColorSources(in context: inout GraphicsContext, size: CGSize) {
        let baseCenterX = size.width * 0.5
        for src in colorSources {
            var local = context
            let cardCenterY = size.height * 0.56 - src.yLift * 0.52
            local.translateBy(x: baseCenterX + src.xOffset, y: cardCenterY)
            local.rotate(by: .degrees(src.angleDegrees))

            let cardRect = CGRect(x: -src.width * 0.5, y: -src.height * 0.5, width: src.width, height: src.height)
            let cardPath = Path(roundedRect: cardRect, cornerRadius: 16)
            local.fill(cardPath, with: .color(src.paperColor.opacity(0.88)))

            // Subject pigment top bar + subtle body wash (drives real-time color bleed without text relayout)
            let barRect = CGRect(x: cardRect.minX + 10, y: cardRect.minY + 10, width: cardRect.width - 20, height: 18)
            local.fill(Path(roundedRect: barRect, cornerRadius: 9), with: .color(src.pigment.opacity(0.95)))

            let washRect = CGRect(x: cardRect.minX + 10, y: cardRect.minY + 34, width: cardRect.width - 20, height: cardRect.height * 0.45)
            local.fill(Path(roundedRect: washRect, cornerRadius: 12), with: .color(src.pigment.opacity(0.45)))
        }
    }

    private func drawLipBandMask(in context: inout GraphicsContext, size: CGSize) {
        let bandDepth = size.height * 0.28
        let feather = size.height * 0.14
        let steps = 28

        // Build top-to-bottom contoured band that strictly follows lipY(x) across left ear & right notch
        var solidTop = Path()
        for i in 0...steps {
            let x = size.width * CGFloat(i) / CGFloat(steps)
            let y = SLPocketShape.lipY(at: x, width: size.width, earRaise: earRaise, notchDepth: notchDepth)
            if i == 0 { solidTop.move(to: CGPoint(x: x, y: max(0, y - 2))) }
            else { solidTop.addLine(to: CGPoint(x: x, y: max(0, y - 2))) }
        }
        for i in stride(from: steps, through: 0, by: -1) {
            let x = size.width * CGFloat(i) / CGFloat(steps)
            let y = SLPocketShape.lipY(at: x, width: size.width, earRaise: earRaise, notchDepth: notchDepth) + bandDepth
            solidTop.addLine(to: CGPoint(x: x, y: y))
        }
        solidTop.closeSubpath()
        context.fill(solidTop, with: .color(.white))

        // Feathered transition strip below bandDepth (multi-step opacity decay along lip contour)
        let strips = 6
        for s in 0..<strips {
            let f0 = CGFloat(s) / CGFloat(strips)
            let f1 = CGFloat(s + 1) / CGFloat(strips)
            let alpha = Double(1.0 - f1) * 0.85
            var strip = Path()
            for i in 0...steps {
                let x = size.width * CGFloat(i) / CGFloat(steps)
                let y = SLPocketShape.lipY(at: x, width: size.width, earRaise: earRaise, notchDepth: notchDepth) + bandDepth + feather * f0
                if i == 0 { strip.move(to: CGPoint(x: x, y: y)) }
                else { strip.addLine(to: CGPoint(x: x, y: y)) }
            }
            for i in stride(from: steps, through: 0, by: -1) {
                let x = size.width * CGFloat(i) / CGFloat(steps)
                let y = SLPocketShape.lipY(at: x, width: size.width, earRaise: earRaise, notchDepth: notchDepth) + bandDepth + feather * f1
                strip.addLine(to: CGPoint(x: x, y: y))
            }
            strip.closeSubpath()
            context.fill(strip, with: .color(.white.opacity(alpha)))
        }
    }
}

// MARK: - 4. Elastic Bent Paper Shape (Bottom anchored <= 3pt, staggered dual upper corners)

struct SLBentPaperShape: InsettableShape {
    var leftCornerLift: CGFloat
    var rightCornerLift: CGFloat
    var cornerRadius: CGFloat = 18
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(leftCornerLift, rightCornerLift) }
        set {
            leftCornerLift = newValue.first
            rightCornerLift = newValue.second
        }
    }

    func inset(by amount: CGFloat) -> SLBentPaperShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        let r = min(max(0, cornerRadius - insetAmount), rect.width * 0.28, rect.height * 0.28)
        let maxLift = max(leftCornerLift, rightCornerLift)
        let leftTopY = rect.minY + (maxLift - leftCornerLift)
        let rightTopY = rect.minY + (maxLift - rightCornerLift)
        let bendBow = (leftCornerLift - rightCornerLift) * 0.14
        let midTopY = (leftTopY + rightTopY) * 0.5 - abs(leftCornerLift - rightCornerLift) * 0.18

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: leftTopY + r))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + r, y: leftTopY),
            control: CGPoint(x: rect.minX, y: leftTopY)
        )
        // Elastic curved top edge between staggered left & right corners
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rightTopY),
            control: CGPoint(x: rect.midX + bendBow, y: midTopY)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rightTopY + r),
            control: CGPoint(x: rect.maxX, y: rightTopY)
        )
        // Slight inward elastic flex along side edges, bottom stays anchored inside pocket
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY - r),
            control: CGPoint(x: rect.maxX - bendBow * 0.18, y: rect.midY)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - r),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: leftTopY + r),
            control: CGPoint(x: rect.minX - bendBow * 0.18, y: rect.midY)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - 5. Interactive Archive Pocket Stack Component

struct SLArchivePocketView: View {
    static let bodyHeight: CGFloat = 124
    static let collapsedSlotHeight: CGFloat = 166
    static let expandedExtraHeight: CGFloat = 108 // within 96–124pt spec
    static let pullOutThreshold: CGFloat = 36

    let pocketID: SLStudyPocketID
    let indexLabel: String
    let title: String
    let subtitle: String
    let material: SLStudyPocketMaterial
    let cards: [SLStudyPocketCardSpec]
    let isExpanded: Bool
    let lowPower: Bool
    let onToggle: () -> Void
    let onOpenRoute: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var cardLeftProgress: [CGFloat] = [0, 0, 0]
    @State private var cardRightProgress: [CGFloat] = [0, 0, 0]
    @State private var staggerTasks: [Task<Void, Never>] = []
    @State private var dragCardRoute: String?
    @State private var dragPullUp: CGFloat = 0

    private var springMotion: Animation? {
        reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.80)
    }

    private func targetPose(for idx: Int, total: Int) -> (angle: Double, xOffset: CGFloat, lift: CGFloat, cornerDiff: CGFloat, cardDelayMs: UInt64, cornerDelayMs: UInt64) {
        if total >= 3 {
            switch idx {
            case 0: return (-11, -58, 76, 9, 0, 40)
            case 1: return (0, 0, 98, 6, 35, 30)
            default: return (11, 58, 82, 9, 70, 40)
            }
        } else if total == 2 {
            switch idx {
            case 0: return (-8, -42, 82, 7, 0, 35)
            default: return (8, 42, 86, 7, 40, 35)
            }
        } else {
            return (0, 0, 88, 6, 0, 30)
        }
    }

    private var colorSources: [SLStudyPocketColorSource] {
        let paperBg = scheme == .dark ? Color(red: 46/255, green: 45/255, blue: 43/255) : Color.white
        return cards.enumerated().map { idx, card in
            let pose = targetPose(for: idx, total: cards.count)
            let p = idx < cardLeftProgress.count ? max(cardLeftProgress[idx], cardRightProgress[idx]) : (isExpanded ? 1 : 0)
            let extraPull = (dragCardRoute == card.route) ? dragPullUp : 0
            return SLStudyPocketColorSource(
                xOffset: pose.xOffset * p,
                yLift: 24 + pose.lift * p + extraPull,
                angleDegrees: pose.angle * Double(p),
                width: cards.count >= 3 ? 116 : 138,
                height: 112,
                pigment: card.pigment,
                paperColor: paperBg
            )
        }
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilityVerticalLayout
            } else {
                standardPocketLayout
            }
        }
        .onAppear {
            syncProgressArrays(immediate: true)
        }
        .onChange(of: isExpanded) { _, _ in
            syncProgressArrays(immediate: reduceMotion)
        }
        .onDisappear {
            cancelStaggerTasks()
        }
    }

    private var standardPocketLayout: some View {
        let totalHeight = Self.collapsedSlotHeight + (isExpanded ? Self.expandedExtraHeight : 0)

        return ZStack(alignment: .bottom) {
            // Layer A: Fan-out elastic paper cards emerging from behind the frosted pocket wall
            ZStack(alignment: .bottom) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { idx, card in
                    paperCardView(card: card, index: idx)
                        .zIndex(dragCardRoute == card.route ? 10 : Double(idx == 1 ? 3 : idx))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

            // Layer B: Dual-radius frosted Canvas pocket shell (fixed 124pt height)
            ZStack(alignment: .topLeading) {
                SLFrostedPocketCanvas(
                    material: material,
                    colorSources: colorSources,
                    earRaise: SLPocketShape.earRaise,
                    notchDepth: SLPocketShape.notchExtraDepth,
                    bottomCornerRadius: SLPocketShape.bottomCornerRadius,
                    lowPower: lowPower
                )

                // Ear index badge & title copy inside pocket front
                VStack(alignment: .leading, spacing: 0) {
                    Text(indexLabel)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(material.primaryInk(scheme: scheme).opacity(0.82))
                        .padding(.leading, 18)
                        .padding(.top, 5)

                    Spacer(minLength: 6)

                    HStack(alignment: .bottom, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(material.primaryInk(scheme: scheme))
                            Text(isExpanded ? "向上抽卡或轻点进入" : subtitle)
                                .font(.caption)
                                .foregroundStyle(material.secondaryInk(scheme: scheme))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        quickActionButton
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 16)
                }
            }
            .frame(height: Self.bodyHeight)
            .contentShape(SLPocketShape())
            .onTapGesture {
                onToggle()
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(pocketID.accessibilityID)
            .accessibilityLabel("\(indexLabel) \(title)，\(isExpanded ? "已展开" : "已收起")")
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(isExpanded ? "轻点收起档案袋" : "轻点展开档案袋查看功能卡片")
        }
        .frame(height: totalHeight, alignment: .bottom)
        .animation(springMotion, value: isExpanded)
    }

    private func paperCardView(card: SLStudyPocketCardSpec, index idx: Int) -> some View {
        let pose = targetPose(for: idx, total: cards.count)
        let leftP = idx < cardLeftProgress.count ? cardLeftProgress[idx] : 0
        let rightP = idx < cardRightProgress.count ? cardRightProgress[idx] : 0
        let avgP = (leftP + rightP) * 0.5
        let isDragging = dragCardRoute == card.route
        let pullOffset = isDragging ? dragPullUp : 0

        let cardWidth: CGFloat = cards.count >= 3 ? 116 : 148
        let baseCardHeight: CGFloat = 104
        // Bottom edge stays anchored inside the pocket (drift <= 3pt); upper edge lifts elastically
        let bottomAnchorDrift: CGFloat = min(3.0, avgP * 2.5)
        let restPeek: CGFloat = CGFloat(idx) * 3.5 + 22
        let extraTopLift = pose.lift * avgP + pullOffset
        let dynamicHeight = baseCardHeight + restPeek + extraTopLift

        // Staggered dual-corner height difference peaks during transition and settles smoothly
        let cornerWave = reduceMotion || lowPower ? 0 : abs(leftP - rightP) * pose.cornerDiff * 1.8
        let leftLift = leftP >= rightP ? cornerWave : 0
        let rightLift = rightP > leftP ? cornerWave : 0

        let cardShape = SLBentPaperShape(leftCornerLift: leftLift, rightCornerLift: rightLift, cornerRadius: 18)
        let paperSurface = scheme == .dark
            ? Color(red: 36/255, green: 35/255, blue: 34/255)
            : Color(red: 252/255, green: 251/255, blue: 248/255)

        return Button {
            if isExpanded {
                onOpenRoute(card.route)
            } else {
                onToggle()
            }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(card.pigment)
                        .frame(width: 18, height: 4)
                    Spacer(minLength: 0)
                    SLSubjectGlyph(subjectCode: card.subjectCode, size: 18, tint: card.pigment)
                }

                Text(card.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)

                Text(card.detail)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.top, 12 + max(leftLift, rightLift) * 0.4)
            .padding(.bottom, 10)
            .frame(width: cardWidth, height: dynamicHeight, alignment: .topLeading)
            .background {
                cardShape
                    .fill(paperSurface)
                    .overlay(cardShape.strokeBorder(card.pigment.opacity(scheme == .dark ? 0.34 : 0.24), lineWidth: 0.9))
                    .shadow(
                        color: lowPower ? .clear : Color.black.opacity(scheme == .dark ? 0.26 : 0.08),
                        radius: 8,
                        y: 3
                    )
            }
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .rotationEffect(.degrees(pose.angle * Double(avgP)), anchor: .bottom)
        .offset(x: pose.xOffset * avgP, y: -bottomAnchorDrift)
        .gesture(
            DragGesture(minimumDistance: 10)
                .onChanged { value in
                    guard isExpanded else { return }
                    let upward = max(0, -value.translation.height)
                    guard upward > abs(value.translation.width) * 0.8 else { return }
                    dragCardRoute = card.route
                    dragPullUp = min(68, upward)
                }
                .onEnded { value in
                    let triggered = dragCardRoute == card.route && (-value.translation.height) > Self.pullOutThreshold
                    withAnimation(springMotion) {
                        dragCardRoute = nil
                        dragPullUp = 0
                    }
                    if triggered {
                        onOpenRoute(card.route)
                    }
                }
        )
        .accessibilityIdentifier("pocket-card-" + card.route)
        .accessibilityLabel("\(card.title)，\(card.detail)")
        .accessibilityHint("轻点或向上抽卡进入\(card.title)")
    }

    private var quickActionButton: some View {
        Button {
            onOpenRoute(pocketID.quickRoute)
        } label: {
            Image(systemName: pocketID.quickSymbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(material.primaryInk(scheme: scheme))
                .frame(width: 44, height: 44)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(material.isDarkSurface ? Color.white.opacity(0.12) : (scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(material.lipHighlightColor(scheme: scheme).opacity(0.65), lineWidth: 0.75)
                        }
                }
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(SLObsidianPressStyle())
        .accessibilityIdentifier(pocketID.quickAccessibilityID)
        .accessibilityLabel(pocketID.quickLabel)
    }

    /// Accessibility Extra-Large Dynamic Type layout: expands vertically with zero card overlap.
    private var accessibilityVerticalLayout: some View {
        SLStudyCard(cornerRadius: 24, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 10) {
                    Button(action: onToggle) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(indexLabel) · \(title)")
                                .font(.headline)
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            Text(subtitle)
                                .font(.subheadline)
                                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(pocketID.accessibilityID)

                    quickActionButton
                }

                if isExpanded {
                    SLStudyDivider()
                    VStack(spacing: 10) {
                        ForEach(cards) { card in
                            Button {
                                onOpenRoute(card.route)
                            } label: {
                                SLStudyInset(cornerRadius: 16, padding: 12) {
                                    HStack(spacing: 10) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(card.pigment)
                                            .frame(width: 4, height: 28)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(card.title)
                                                .font(.headline)
                                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                            Text(card.detail)
                                                .font(.subheadline)
                                                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("pocket-card-" + card.route)
                        }
                    }
                }
            }
        }
    }

    private func cancelStaggerTasks() {
        for task in staggerTasks { task.cancel() }
        staggerTasks.removeAll()
    }

    private func syncProgressArrays(immediate: Bool) {
        cancelStaggerTasks()
        let count = max(cards.count, 3)
        if cardLeftProgress.count != count { cardLeftProgress = Array(repeating: isExpanded ? 1 : 0, count: count) }
        if cardRightProgress.count != count { cardRightProgress = Array(repeating: isExpanded ? 1 : 0, count: count) }

        let target: CGFloat = isExpanded ? 1 : 0
        if immediate || reduceMotion {
            cardLeftProgress = Array(repeating: target, count: count)
            cardRightProgress = Array(repeating: target, count: count)
            return
        }

        for idx in 0..<cards.count {
            let pose = targetPose(for: idx, total: cards.count)
            let baseDelay = isExpanded ? pose.cardDelayMs : 0
            let cornerDelay = isExpanded ? pose.cornerDelayMs : 20

            let leftTask = Task { @MainActor in
                if baseDelay > 0 {
                    try? await Task.sleep(for: .milliseconds(baseDelay))
                }
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.80)) {
                    if idx < cardLeftProgress.count { cardLeftProgress[idx] = target }
                }
            }
            let rightTask = Task { @MainActor in
                let totalDelay = baseDelay + cornerDelay
                if totalDelay > 0 {
                    try? await Task.sleep(for: .milliseconds(totalDelay))
                }
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.80)) {
                    if idx < cardRightProgress.count { cardRightProgress[idx] = target }
                }
            }
            staggerTasks.append(contentsOf: [leftTask, rightTask])
        }
    }
}
