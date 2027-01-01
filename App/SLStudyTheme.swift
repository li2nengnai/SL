import SwiftUI

/// Eight canonical study archive modules for SkyLine V3.0 Study Hall.
enum SLStudyModuleKind: Int, CaseIterable, Identifiable {
    case notes = 0
    case knowledgeMap = 1
    case flashcards = 2
    case practice = 3
    case mistakes = 4
    case mockExam = 5
    case mathLab = 6
    case itLab = 7

    var id: Int { rawValue }
}

/// V3.0 Dual-State Atmospheric Palette ("深空雾光" Dark & "暖瓷微光" Light) + 8-Module Theme Tokens.
/// Preserves the 4 subject mineral colors for question badges, filters, and knowledge graph nodes.
enum SLStudyPalette {
    // Canonical 4-subject mineral pigments (preserved for questions, graph nodes, and subject filters)
    static let politics = Color(red: 173.0 / 255.0, green: 112.0 / 255.0, blue: 100.0 / 255.0) // #AD7064
    static let english  = Color(red: 112.0 / 255.0, green: 140.0 / 255.0, blue: 163.0 / 255.0) // #708CA3
    static let math1    = Color(red: 137.0 / 255.0, green: 129.0 / 255.0, blue: 159.0 / 255.0) // #89819F
    static let itIntro  = Color(red: 127.0 / 255.0, green: 149.0 / 255.0, blue: 134.0 / 255.0) // #7F9586

    // Legacy pocket base fills (preserved for A1 pull-up preview compatibility in SLStudyPocket.swift)
    static let obsidianTop    = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0)   // #181817
    static let obsidianBottom = Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 16.0 / 255.0)   // #0F0F10
    static let porcelainFill  = Color(red: 245.0 / 255.0, green: 244.0 / 255.0, blue: 240.0 / 255.0) // #F5F4F0
    static let ceramicFill    = Color(red: 240.0 / 255.0, green: 235.0 / 255.0, blue: 232.0 / 255.0) // #F0EBE8

    // V3.0 Dark Atmosphere ("深空雾光")
    static let darkSkyTop     = Color(red: 16.0 / 255.0, green: 24.0 / 255.0, blue: 35.0 / 255.0)    // #101823
    static let darkSkyMid     = Color(red: 25.0 / 255.0, green: 39.0 / 255.0, blue: 53.0 / 255.0)    // #192735
    static let darkSkyBottom  = Color(red: 13.0 / 255.0, green: 20.0 / 255.0, blue: 30.0 / 255.0)    // #0D141E
    static let darkPrimaryInk = Color(red: 246.0 / 255.0, green: 248.0 / 255.0, blue: 248.0 / 255.0) // #F6F8F8
    static let darkSecondInk  = Color(red: 184.0 / 255.0, green: 201.0 / 255.0, blue: 209.0 / 255.0) // #B8C9D1
    static let darkGlassBase  = Color(red: 38.0 / 255.0, green: 58.0 / 255.0, blue: 72.0 / 255.0)    // #263A48
    static let darkMistGlow   = Color(red: 112.0 / 255.0, green: 149.0 / 255.0, blue: 168.0 / 255.0) // #7095A8

    // V3.0 Light Atmosphere ("暖瓷微光")
    static let lightSkyTop     = Color(red: 248.0 / 255.0, green: 245.0 / 255.0, blue: 239.0 / 255.0) // #F8F5EF
    static let lightSkyMid     = Color(red: 242.0 / 255.0, green: 238.0 / 255.0, blue: 231.0 / 255.0) // #F2EEE7
    static let lightSkyBottom  = Color(red: 234.0 / 255.0, green: 230.0 / 255.0, blue: 223.0 / 255.0) // #EAE6DF
    static let lightPrimaryInk = Color(red: 25.0 / 255.0, green: 39.0 / 255.0, blue: 52.0 / 255.0)    // #192734
    static let lightSecondInk  = Color(red: 80.0 / 255.0, green: 100.0 / 255.0, blue: 113.0 / 255.0)  // #506471
    static let lightGlassBase  = Color.white                                                          // #FFFFFF
    static let lightMistGlow   = Color(red: 255.0 / 255.0, green: 245.0 / 255.0, blue: 221.0 / 255.0) // #FFF5DD
    static let lightShadowTone = Color(red: 64.0 / 255.0, green: 57.0 / 255.0, blue: 47.0 / 255.0)    // #40392F

    // V3.0 8-Module Exclusive Theme Tokens (Dark / Light)
    static let notesDark  = Color(red: 231.0 / 255.0, green: 186.0 / 255.0, blue: 131.0 / 255.0) // #E7BA83
    static let notesLight = Color(red: 185.0 / 255.0, green: 130.0 / 255.0, blue: 66.0 / 255.0)  // #B98242

    static let mapDark    = Color(red: 114.0 / 255.0, green: 212.0 / 255.0, blue: 202.0 / 255.0) // #72D4CA
    static let mapLight   = Color(red: 52.0 / 255.0, green: 158.0 / 255.0, blue: 150.0 / 255.0)  // #349E96

    static let cardsDark  = Color(red: 130.0 / 255.0, green: 188.0 / 255.0, blue: 237.0 / 255.0) // #82BCED
    static let cardsLight = Color(red: 73.0 / 255.0, green: 139.0 / 255.0, blue: 202.0 / 255.0)  // #498BCA

    static let practiceDark  = Color(red: 88.0 / 255.0, green: 220.0 / 255.0, blue: 164.0 / 255.0) // #58DCA4
    static let practiceLight = Color(red: 35.0 / 255.0, green: 155.0 / 255.0, blue: 114.0 / 255.0) // #239B72

    static let mistakesDark  = Color(red: 237.0 / 255.0, green: 152.0 / 255.0, blue: 140.0 / 255.0) // #ED988C
    static let mistakesLight = Color(red: 195.0 / 255.0, green: 107.0 / 255.0, blue: 97.0 / 255.0)  // #C36B61

    static let examDark   = Color(red: 175.0 / 255.0, green: 156.0 / 255.0, blue: 233.0 / 255.0) // #AF9CE9
    static let examLight  = Color(red: 131.0 / 255.0, green: 107.0 / 255.0, blue: 197.0 / 255.0) // #836BC5

    static let mathDark   = Color(red: 147.0 / 255.0, green: 159.0 / 255.0, blue: 243.0 / 255.0) // #939FF3
    static let mathLight  = Color(red: 98.0 / 255.0, green: 117.0 / 255.0, blue: 204.0 / 255.0)  // #6275CC

    static let itDark     = Color(red: 105.0 / 255.0, green: 212.0 / 255.0, blue: 214.0 / 255.0) // #69D4D6
    static let itLight    = Color(red: 48.0 / 255.0, green: 159.0 / 255.0, blue: 165.0 / 255.0)  // #309FA5

    static func moduleRGB(_ module: SLStudyModuleKind, for scheme: ColorScheme) -> (Double, Double, Double) {
        let dark = scheme == .dark
        switch module {
        case .notes:        return dark ? (231.0 / 255.0, 186.0 / 255.0, 131.0 / 255.0) : (185.0 / 255.0, 130.0 / 255.0, 66.0 / 255.0)
        case .knowledgeMap: return dark ? (114.0 / 255.0, 212.0 / 255.0, 202.0 / 255.0) : (52.0 / 255.0, 158.0 / 255.0, 150.0 / 255.0)
        case .flashcards:   return dark ? (130.0 / 255.0, 188.0 / 255.0, 237.0 / 255.0) : (73.0 / 255.0, 139.0 / 255.0, 202.0 / 255.0)
        case .practice:     return dark ? (88.0 / 255.0, 220.0 / 255.0, 164.0 / 255.0)  : (35.0 / 255.0, 155.0 / 255.0, 114.0 / 255.0)
        case .mistakes:     return dark ? (237.0 / 255.0, 152.0 / 255.0, 140.0 / 255.0) : (195.0 / 255.0, 107.0 / 255.0, 97.0 / 255.0)
        case .mockExam:     return dark ? (175.0 / 255.0, 156.0 / 255.0, 233.0 / 255.0) : (131.0 / 255.0, 107.0 / 255.0, 197.0 / 255.0)
        case .mathLab:      return dark ? (147.0 / 255.0, 159.0 / 255.0, 243.0 / 255.0) : (98.0 / 255.0, 117.0 / 255.0, 204.0 / 255.0)
        case .itLab:        return dark ? (105.0 / 255.0, 212.0 / 255.0, 214.0 / 255.0) : (48.0 / 255.0, 159.0 / 255.0, 165.0 / 255.0)
        }
    }

    static func moduleColor(_ module: SLStudyModuleKind, for scheme: ColorScheme) -> Color {
        let rgb = moduleRGB(module, for: scheme)
        return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    /// Zero-allocation continuous RGB interpolation across adjacent archive modules.
    static func interpolatedModuleColor(
        from start: SLStudyModuleKind,
        to end: SLStudyModuleKind,
        fraction: Double,
        for scheme: ColorScheme
    ) -> Color {
        let t = min(1.0, max(0.0, fraction))
        let a = moduleRGB(start, for: scheme)
        let b = moduleRGB(end, for: scheme)
        return Color(
            red: a.0 + (b.0 - a.0) * t,
            green: a.1 + (b.1 - a.1) * t,
            blue: a.2 + (b.2 - a.2) * t
        )
    }

    static func subjectColor(code: String) -> Color {
        switch code {
        case "politics": return politics
        case "english": return english
        case "math1": return math1
        case "it_intro": return itIntro
        default: return lightSecondInk
        }
    }

    static func subjectColor(id: Int) -> Color {
        switch id {
        case 1: return politics
        case 2: return english
        case 3: return math1
        case 4: return itIntro
        default: return lightSecondInk
        }
    }

    static func ink(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkPrimaryInk : lightPrimaryInk
    }

    static func secondaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkSecondInk : lightSecondInk
    }

    static func tertiaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkSecondInk.opacity(0.64) : lightSecondInk.opacity(0.66)
    }

    static func neutralGlass(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkGlassBase : lightGlassBase
    }

    static func ambientMist(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkMistGlow : lightMistGlow
    }

    static func dividerColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.12) : lightPrimaryInk.opacity(0.10)
    }

    static func topHighlight(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.44) : Color.white.opacity(0.88)
    }

    static func ambientShadow(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.20) : lightShadowTone.opacity(0.08)
    }

    static func accent(for scheme: ColorScheme) -> Color {
        moduleColor(.practice, for: scheme)
    }

    static func warning(for scheme: ColorScheme) -> Color {
        moduleColor(.mistakes, for: scheme)
    }

    static func darkPanelFill(reduceTransparency: Bool) -> Color {
        reduceTransparency ? darkGlassBase : darkGlassBase.opacity(0.76)
    }

    static func lightPanelFill(reduceTransparency: Bool) -> Color {
        reduceTransparency ? lightGlassBase : lightGlassBase.opacity(0.78)
    }

    static func darkInsetFill() -> Color {
        Color.white.opacity(0.08)
    }

    static func lightInsetFill() -> Color {
        lightPrimaryInk.opacity(0.045)
    }

    static func darkStroke() -> Color {
        Color.white.opacity(0.14)
    }

    static func darkDivider() -> Color {
        Color.white.opacity(0.12)
    }

    static func primaryFill(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkPrimaryInk : lightPrimaryInk
    }

    static func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkSkyBottom : lightSkyTop
    }
}

/// Hall-scoped dark optical palette for Reference A curved glass archive (Spec 5.1).
/// Strictly isolated from general `SLStudyPalette` so practice, notes, and library screens keep their warm paper theme.
enum SLArchiveOpticalPalette {
    // Deep optical void backdrop: #09080C -> #100F14 -> #08080B
    static let voidTop    = Color(red: 9.0 / 255.0, green: 8.0 / 255.0, blue: 12.0 / 255.0)
    static let voidMid    = Color(red: 16.0 / 255.0, green: 15.0 / 255.0, blue: 20.0 / 255.0)
    static let voidBottom = Color(red: 8.0 / 255.0, green: 8.0 / 255.0, blue: 11.0 / 255.0)

    static let neutralHighlight = Color(red: 217.0 / 255.0, green: 218.0 / 255.0, blue: 226.0 / 255.0) // #D9DAE2
    static let rimSpecular      = Color(red: 248.0 / 255.0, green: 251.0 / 255.0, blue: 255.0 / 255.0) // #F8FBFF
    static let backlitEdge      = Color(red: 37.0 / 255.0, green: 38.0 / 255.0, blue: 45.0 / 255.0)    // #25262D
    static let labelInk         = Color(red: 16.0 / 255.0, green: 19.0 / 255.0, blue: 23.0 / 255.0)    // #101317

    /// Exact sRGB (0...1) light source color for each of the 8 modules (Spec 5.1).
    static func lightSRGB(_ module: SLStudyModuleKind) -> (Double, Double, Double) {
        switch module {
        case .notes:        return (255.0 / 255.0, 180.0 / 255.0, 83.0 / 255.0)  // #FFB453
        case .knowledgeMap: return (57.0 / 255.0, 233.0 / 255.0, 223.0 / 255.0)  // #39E9DF
        case .flashcards:   return (101.0 / 255.0, 188.0 / 255.0, 255.0 / 255.0) // #65BCFF
        case .practice:     return (24.0 / 255.0, 214.0 / 255.0, 120.0 / 255.0)  // #18D678
        case .mistakes:     return (255.0 / 255.0, 105.0 / 255.0, 86.0 / 255.0)  // #FF6956
        case .mockExam:     return (184.0 / 255.0, 145.0 / 255.0, 255.0 / 255.0) // #B891FF
        case .mathLab:      return (132.0 / 255.0, 149.0 / 255.0, 255.0 / 255.0) // #8495FF
        case .itLab:        return (49.0 / 255.0, 213.0 / 255.0, 252.0 / 255.0)  // #31D5FC
        }
    }

    /// Exact sRGB (0...1) transmitted dark tint for each of the 8 modules (Spec 5.1).
    static func darkSRGB(_ module: SLStudyModuleKind) -> (Double, Double, Double) {
        switch module {
        case .notes:        return (139.0 / 255.0, 67.0 / 255.0, 18.0 / 255.0)   // #8B4312
        case .knowledgeMap: return (8.0 / 255.0, 99.0 / 255.0, 95.0 / 255.0)     // #08635F
        case .flashcards:   return (24.0 / 255.0, 76.0 / 255.0, 156.0 / 255.0)   // #184C9C
        case .practice:     return (8.0 / 255.0, 58.0 / 255.0, 34.0 / 255.0)     // #083A22
        case .mistakes:     return (134.0 / 255.0, 38.0 / 255.0, 56.0 / 255.0)   // #862638
        case .mockExam:     return (76.0 / 255.0, 38.0 / 255.0, 139.0 / 255.0)   // #4C268B
        case .mathLab:      return (40.0 / 255.0, 45.0 / 255.0, 148.0 / 255.0)   // #282D94
        case .itLab:        return (7.0 / 255.0, 83.0 / 255.0, 116.0 / 255.0)    // #075374
        }
    }

    static func sRGBToLinear(_ c: Double) -> Double {
        c <= 0.04045 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
    }

    static func lightColor(_ module: SLStudyModuleKind) -> Color {
        let rgb = lightSRGB(module)
        return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    static func darkColor(_ module: SLStudyModuleKind) -> Color {
        let rgb = darkSRGB(module)
        return Color(red: rgb.0, green: rgb.1, blue: rgb.2)
    }

    static func interpolatedLightColor(from a: SLStudyModuleKind, to b: SLStudyModuleKind, fraction: Double) -> Color {
        let t = min(1.0, max(0.0, fraction))
        let ca = lightSRGB(a)
        let cb = lightSRGB(b)
        return Color(
            red: ca.0 + (cb.0 - ca.0) * t,
            green: ca.1 + (cb.1 - ca.1) * t,
            blue: ca.2 + (cb.2 - ca.2) * t
        )
    }

    static func linearLightRGB(_ module: SLStudyModuleKind) -> SIMD3<Float> {
        let c = lightSRGB(module)
        return SIMD3<Float>(
            Float(sRGBToLinear(c.0)),
            Float(sRGBToLinear(c.1)),
            Float(sRGBToLinear(c.2))
        )
    }

    static func linearDarkRGB(_ module: SLStudyModuleKind) -> SIMD3<Float> {
        let c = darkSRGB(module)
        return SIMD3<Float>(
            Float(sRGBToLinear(c.0)),
            Float(sRGBToLinear(c.1)),
            Float(sRGBToLinear(c.2))
        )
    }

    /// Spec 5.3 absorption coefficient `sigmaA (/pt)` interpolated between neutral and theme-lit glass.
    static func absorptionSigmaA(for module: SLStudyModuleKind, focusWeight: Float) -> SIMD3<Float> {
        let neutral = SIMD3<Float>(0.030, 0.026, 0.022)
        let lin = linearLightRGB(module)
        let maxComp = max(1e-4, max(lin.x, max(lin.y, lin.z)))
        let normA = lin / maxComp
        let focal = SIMD3<Float>(0.055, 0.055, 0.055) + 0.72 * (SIMD3<Float>(1.0, 1.0, 1.0) - normA)
        let w = min(1.0, max(0.0, focusWeight))
        return neutral + (focal - neutral) * w
    }
}

/// V3.0 Dual-State Atmospheric Backdrop for all Study pages — zero 12pt mechanical grid.
private struct SLStudyAtmosphereBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let isDark = scheme == .dark
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: isDark ? SLStudyPalette.darkSkyTop : SLStudyPalette.lightSkyTop, location: 0.0),
                    .init(color: isDark ? SLStudyPalette.darkSkyMid : SLStudyPalette.lightSkyMid, location: 0.50),
                    .init(color: isDark ? SLStudyPalette.darkSkyBottom : SLStudyPalette.lightSkyBottom, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            if !reduceTransparency {
                RadialGradient(
                    stops: [
                        .init(
                            color: SLStudyPalette.ambientMist(for: scheme).opacity(isDark ? 0.20 : 0.72),
                            location: 0.0
                        ),
                        .init(
                            color: SLStudyPalette.ambientMist(for: scheme).opacity(isDark ? 0.06 : 0.24),
                            location: 0.52
                        ),
                        .init(color: .clear, location: 1.0)
                    ],
                    center: UnitPoint(x: 0.50, y: 0.24),
                    startRadius: 16,
                    endRadius: 340
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Study-scoped V3.0 atmospheric backdrop ("深空雾光" / "暖瓷微光") without any grid lines.
    func slStudyBackdrop(_ style: SLRemoteLightStyle = .studioPaper) -> some View {
        background { SLStudyAtmosphereBackdrop() }
    }

    /// Minimal List/Form row background matching V3.0 Study atmosphere.
    func slStudyRowSurface() -> some View {
        modifier(SLStudyRowSurfaceModifier())
    }
}

private struct SLStudyRowSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.listRowBackground(
            scheme == .dark
                ? SLStudyPalette.darkPanelFill(reduceTransparency: reduceTransparency)
                : SLStudyPalette.lightPanelFill(reduceTransparency: reduceTransparency)
        )
    }
}

/// Primary atmospheric glass card for Study pages with 1px top highlight and soft ambient shadow.
struct SLStudyCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let hairline = 1.0 / max(1.0, displayScale)
        content()
            .padding(padding)
            .background {
                shape
                    .fill(
                        scheme == .dark
                            ? SLStudyPalette.darkPanelFill(reduceTransparency: reduceTransparency)
                            : SLStudyPalette.lightPanelFill(reduceTransparency: reduceTransparency)
                    )
                    .overlay {
                        shape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: SLStudyPalette.topHighlight(for: scheme), location: 0.0),
                                    .init(color: SLStudyPalette.dividerColor(for: scheme), location: 0.35),
                                    .init(color: SLStudyPalette.dividerColor(for: scheme), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: max(0.75, hairline)
                        )
                    }
                    .shadow(color: SLStudyPalette.ambientShadow(for: scheme), radius: 18, x: 0, y: 10)
            }
    }
}

/// Secondary recessed surface inside `SLStudyCard` or standalone strip.
struct SLStudyInset<Content: View>: View {
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 14
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content()
            .padding(padding)
            .background(
                scheme == .dark ? SLStudyPalette.darkInsetFill() : SLStudyPalette.lightInsetFill(),
                in: shape
            )
    }
}

/// Adaptive 1-pixel hairline divider matching V3.0 Study atmosphere (Dark white 12% / Light deep-blue 10%).
struct SLStudyDivider: View {
    var horizontalInset: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(SLStudyPalette.dividerColor(for: scheme))
            .frame(height: 1.0 / max(1.0, displayScale))
            .padding(.horizontal, horizontalInset)
    }
}

/// Adaptive hairline pill for Study filters and secondary actions.
struct SLStudyPill<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let hairline = 1.0 / max(1.0, displayScale)
        content()
            .font(.footnote.weight(.medium))
            .foregroundStyle(SLStudyPalette.ink(for: scheme))
            .padding(.horizontal, 13)
            .frame(minHeight: 36)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        scheme == .dark
                            ? SLStudyPalette.darkGlassBase.opacity(0.72)
                            : Color.white.opacity(0.78)
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(SLStudyPalette.dividerColor(for: scheme), lineWidth: max(0.75, hairline))
                    }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Adaptive capsule segmented control matching V3.0 Study atmosphere.
struct SLStudySegmented<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option

    @Namespace private var studySegNS
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { idx in
                let optValue = options[idx].0
                let optTitle = options[idx].1
                let active = selection == optValue
                Button {
                    withAnimation(SLMistMotion.animation(reduceMotion: reduceMotion)) {
                        selection = optValue
                    }
                } label: {
                    Text(optTitle)
                        .font(.caption.weight(active ? .semibold : .medium))
                        .foregroundStyle(
                            active
                                ? SLStudyPalette.primaryText(for: scheme)
                                : SLStudyPalette.secondaryInk(for: scheme)
                        )
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background {
                            if active {
                                Capsule(style: .continuous)
                                    .fill(SLStudyPalette.primaryFill(for: scheme))
                                    .matchedGeometryEffect(id: "sl-study-v3-seg", in: studySegNS)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(3)
        .background(
            scheme == .dark ? Color.white.opacity(0.09) : SLStudyPalette.lightPrimaryInk.opacity(0.065),
            in: Capsule(style: .continuous)
        )
    }
}

/// Shared bottom action dock background for Practice / Mock Exam pages.
struct SLStudyActionBar<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let shape = Capsule(style: .continuous)
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                shape
                    .fill(
                        scheme == .dark
                            ? SLStudyPalette.darkPanelFill(reduceTransparency: reduceTransparency)
                            : SLStudyPalette.lightPanelFill(reduceTransparency: reduceTransparency)
                    )
                    .overlay {
                        shape.strokeBorder(SLStudyPalette.dividerColor(for: scheme), lineWidth: 1)
                    }
                    .shadow(color: SLStudyPalette.ambientShadow(for: scheme), radius: 16, y: 8)
            }
    }
}
