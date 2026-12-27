import SwiftUI

enum SLPalette {
    static let paper = Color(red: 248.0 / 255.0, green: 247.0 / 255.0, blue: 243.0 / 255.0)
    static let charcoal = Color(red: 16.0 / 255.0, green: 18.0 / 255.0, blue: 20.0 / 255.0)

    static func cardFill(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 26.0 / 255.0, green: 29.0 / 255.0, blue: 33.0 / 255.0)
            : Color.white
    }

    static func cardStroke(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)
    }

    static func sheetFill(for scheme: ColorScheme, reduceTransparency: Bool, legacyOpacity: Double) -> Color {
        if reduceTransparency { return cardFill(for: scheme) }
        return cardFill(for: scheme).opacity(0.14)
    }

    static func divider(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)
    }

    static func mistCyan(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.45, green: 0.78, blue: 0.82)
            : Color(red: 0.16, green: 0.52, blue: 0.58)
    }
}

private struct SLSheetSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content.presentationBackground(scheme == .dark ? SLPalette.charcoal : SLPalette.paper)
        } else {
            let rim = UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
            content
                .presentationBackground(.clear)
                .background {
                    Color.clear.slGlass(in: rim, style: .clear).ignoresSafeArea()
                }
        }
    }
}

extension View {
    func slPanelSheet() -> some View {
        scrollContentBackground(.hidden)
            .slSheetSurface()
            .presentationDetents([.fraction(0.92), .large])
            .presentationContentInteraction(.scrolls)
            .presentationDragIndicator(.visible)
    }

    func slSheetSurface() -> some View {
        modifier(SLSheetSurfaceModifier())
    }
}

struct SLSheetCard<Content: View>: View {
    let header: String?
    let footer: String?
    @ViewBuilder let content: () -> Content

    private let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    init(
        header: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.header = header
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header, !header.isEmpty {
                Text(header)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
            }
            VStack(spacing: 0) {
                content()
            }
            .clipShape(shape)
            .slGlass(in: shape, style: .sheetCard)
            .contentShape(shape)

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
            }
        }
    }
}
