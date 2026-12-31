import SwiftUI

/// Adaptive Alabaster & Frosted Ceramic palette dedicated to Study modules.
/// Reuses `SLMistPalette` in light mode and adapts cleanly to dark mode without forcing `.preferredColorScheme(.light)`.
enum SLStudyPalette {
    // Canonical 4-subject mineral pigments (used by pockets, translucent color bleed, glyphs & knowledge map).
    static let politics = Color(red: 173.0 / 255.0, green: 112.0 / 255.0, blue: 100.0 / 255.0) // #AD7064
    static let english  = Color(red: 112.0 / 255.0, green: 140.0 / 255.0, blue: 163.0 / 255.0) // #708CA3
    static let math1    = Color(red: 137.0 / 255.0, green: 129.0 / 255.0, blue: 159.0 / 255.0) // #89819F
    static let itIntro  = Color(red: 127.0 / 255.0, green: 149.0 / 255.0, blue: 134.0 / 255.0) // #7F9586

    // Pocket base fills
    static let obsidianTop    = Color(red: 24.0 / 255.0, green: 24.0 / 255.0, blue: 23.0 / 255.0)   // #181817
    static let obsidianBottom = Color(red: 15.0 / 255.0, green: 15.0 / 255.0, blue: 16.0 / 255.0)   // #0F0F10
    static let porcelainFill  = Color(red: 245.0 / 255.0, green: 244.0 / 255.0, blue: 240.0 / 255.0) // #F5F4F0
    static let ceramicFill    = Color(red: 240.0 / 255.0, green: 235.0 / 255.0, blue: 232.0 / 255.0) // #F0EBE8

    static func subjectColor(code: String) -> Color {
        switch code {
        case "politics": return politics
        case "english": return english
        case "math1": return math1
        case "it_intro": return itIntro
        default: return SLMistPalette.secondaryInk
        }
    }

    static func subjectColor(id: Int) -> Color {
        switch id {
        case 1: return politics
        case 2: return english
        case 3: return math1
        case 4: return itIntro
        default: return SLMistPalette.secondaryInk
        }
    }

    static func ink(for scheme: ColorScheme) -> Color {
        scheme == .dark ? SLMistPalette.obsidianText : SLMistPalette.ink
    }

    static func secondaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.68) : SLMistPalette.secondaryInk
    }

    static func tertiaryInk(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.45) : SLMistPalette.tertiaryInk
    }

    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 154.0 / 255.0, green: 179.0 / 255.0, blue: 162.0 / 255.0) : itIntro
    }

    static func warning(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 214.0 / 255.0, green: 146.0 / 255.0, blue: 132.0 / 255.0) : politics
    }

    static func darkPanelFill(reduceTransparency: Bool) -> Color {
        reduceTransparency
            ? Color(red: 27.0 / 255.0, green: 27.0 / 255.0, blue: 26.0 / 255.0)
            : Color(red: 30.0 / 255.0, green: 30.0 / 255.0, blue: 29.0 / 255.0).opacity(0.84)
    }

    static func darkInsetFill() -> Color {
        Color.white.opacity(0.07)
    }

    static func darkStroke() -> Color {
        Color.white.opacity(0.11)
    }

    static func darkDivider() -> Color {
        Color.white.opacity(0.09)
    }

    static func primaryFill(for scheme: ColorScheme) -> Color {
        scheme == .dark ? SLMistPalette.obsidianText : SLMistPalette.obsidian
    }

    static func primaryText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? SLMistPalette.obsidian : SLMistPalette.obsidianText
    }
}

extension View {
    /// Study-scoped Alabaster & 12pt micro-grid backdrop respecting system light/dark mode.
    func slStudyBackdrop(_ style: SLRemoteLightStyle = .studioPaper) -> some View {
        background { SLAlabasterGridCanvas(style: style) }
    }

    /// Minimal List/Form ceramic row background that adapts cleanly in both light and dark modes.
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
                : (reduceTransparency ? SLMistPalette.panelSolid : SLMistPalette.panelFill)
        )
    }
}

/// Primary frosted ceramic card for Study pages. Delegates directly to `SLCeramicPanel` in light mode.
struct SLStudyCard<Content: View>: View {
    var cornerRadius: CGFloat = 24
    var padding: CGFloat = 18
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if scheme == .dark {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content()
                .padding(padding)
                .background {
                    shape
                        .fill(SLStudyPalette.darkPanelFill(reduceTransparency: reduceTransparency))
                        .overlay(shape.strokeBorder(SLStudyPalette.darkStroke(), lineWidth: 1))
                        .shadow(color: .black.opacity(0.32), radius: 16, x: 0, y: 8)
                }
        } else {
            SLCeramicPanel(cornerRadius: cornerRadius, padding: padding) {
                content()
            }
        }
    }
}

/// Secondary recessed surface inside `SLStudyCard` or standalone strip. Delegates to `SLCeramicInsetGroup` in light mode.
struct SLStudyInset<Content: View>: View {
    var cornerRadius: CGFloat = 18
    var padding: CGFloat = 14
    @ViewBuilder let content: () -> Content

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .dark {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content()
                .padding(padding)
                .background(SLStudyPalette.darkInsetFill(), in: shape)
        } else {
            SLCeramicInsetGroup(cornerRadius: cornerRadius, padding: padding) {
                content()
            }
        }
    }
}

/// Adaptive hairline divider reusing `SLCeramicInsetDivider` in light mode.
struct SLStudyDivider: View {
    var horizontalInset: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if scheme == .dark {
            Rectangle()
                .fill(SLStudyPalette.darkDivider())
                .frame(height: 1.0 / max(1.0, displayScale))
                .padding(.horizontal, horizontalInset)
        } else {
            SLCeramicInsetDivider(horizontalInset: horizontalInset)
        }
    }
}

/// Adaptive hairline pill reusing `SLMistPill` in light mode.
struct SLStudyPill<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if scheme == .dark {
            content()
                .font(.footnote.weight(.medium))
                .foregroundStyle(SLMistPalette.obsidianText)
                .padding(.horizontal, 13)
                .frame(minHeight: 36)
                .background {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                        }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        } else {
            SLMistPill {
                content()
            }
        }
    }
}

/// Adaptive capsule segmented control delegating to `SLCeramicSegmentedControl` in light mode.
struct SLStudySegmented<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option

    @Namespace private var darkSegmentNS
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if scheme == .dark {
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
                            .foregroundStyle(active ? SLMistPalette.obsidian : Color.white.opacity(0.72))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 32)
                            .background {
                                if active {
                                    Capsule()
                                        .fill(SLMistPalette.obsidianText)
                                        .matchedGeometryEffect(id: "sl-study-dark-seg", in: darkSegmentNS)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(3)
            .background(Color.white.opacity(0.09), in: Capsule())
        } else {
            SLCeramicSegmentedControl(options: options, selection: $selection)
        }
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
                if scheme == .dark {
                    shape
                        .fill(SLStudyPalette.darkPanelFill(reduceTransparency: reduceTransparency))
                        .overlay(shape.strokeBorder(SLStudyPalette.darkStroke(), lineWidth: 1))
                        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                } else {
                    ZStack {
                        if reduceTransparency {
                            shape.fill(SLMistPalette.panelSolid)
                        } else {
                            shape.fill(.ultraThinMaterial)
                            shape.fill(SLMistPalette.panelFill)
                        }
                    }
                    .overlay(shape.strokeBorder(SLMistPalette.panelOuterStroke, lineWidth: 1))
                    .shadow(color: SLMistPalette.panelAmbientShadow, radius: 16, y: 8)
                }
            }
    }
}
