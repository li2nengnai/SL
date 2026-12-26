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
        if SLGlassStyle.usesNativeLiquidGlass {
            return Color.clear
        }
        return cardFill(for: scheme).opacity(legacyOpacity)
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
        let base = scheme == .dark ? SLPalette.charcoal : SLPalette.paper
        if reduceTransparency {
            content.presentationBackground(base)
        } else if SLGlassStyle.usesNativeLiquidGlass {
            content.scrollContentBackground(.hidden).background(Color.clear)
        } else {
            legacySheet(content, base: base)
        }
    }

    private func legacySheet(_ content: Content, base: Color) -> some View {
        let rim = UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
        return content.presentationBackground {
            LinearGradient(
                colors: [base.opacity(0.10), base.opacity(0.06), Color.primary.opacity(0.09)],
                startPoint: .top, endPoint: .bottom
            )
            .background(.thinMaterial)
            .overlay {
                LinearGradient(colors: [.white.opacity(0.08), .clear], startPoint: .top, endPoint: .center)
            }
            .clipShape(rim)
            .shadow(color: .black.opacity(0.12), radius: 22, y: 8)
            .overlay {
                rim.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.50), .clear, .white.opacity(0.18)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
            }
        }
    }
}

extension View {
    func slPanelSheet() -> some View {
        scrollContentBackground(.hidden)
            .presentationDetents([.fraction(0.92), .large])
            .presentationContentInteraction(.scrolls)
            .presentationDragIndicator(.visible)
    }

    func slSheetSurface() -> some View {
        modifier(SLSheetSurfaceModifier())
    }
}

struct SLSheetCard<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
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
            .background(SLPalette.sheetFill(for: scheme, reduceTransparency: reduceTransparency,
                                            legacyOpacity: 0.82), in: shape)
            .clipShape(shape)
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

struct SLPointerTestPad: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sensitivity: Double

    @State private var offset: CGSize = .zero
    @State private var active = false

    private let padHeight: CGFloat = 110
    private let dotSize: CGFloat = 18
    private let padShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var body: some View {
        GeometryReader { proxy in
            let maxX = max(0, (proxy.size.width - dotSize) * 0.5 - 10)
            let maxY = max(0, (padHeight - dotSize) * 0.5 - 10)
            let accent = SLPalette.mistCyan(for: scheme)

            ZStack {
                padShape
                    .fill(scheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.04))
                padShape
                    .strokeBorder(SLPalette.cardStroke(for: scheme), lineWidth: 0.75)

                Circle()
                    .strokeBorder(accent.opacity(0.25), lineWidth: 1)
                    .frame(width: 26, height: 26)

                Circle()
                    .fill(accent)
                    .frame(width: dotSize, height: dotSize)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(scheme == .dark ? 0.45 : 0.75), lineWidth: 1)
                    )
                    .scaleEffect(active ? 1.15 : 1.0)
                    .offset(offset)

                VStack {
                    HStack {
                        Text("试滑区")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f×", sensitivity))
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(accent)
                    }
                    Spacer()
                }
                .padding(10)
                .allowsHitTesting(false)
            }
            .contentShape(padShape)
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        active = true
                        let dx = value.translation.width * sensitivity
                        let dy = value.translation.height * sensitivity
                        offset = CGSize(
                            width: min(max(dx, -maxX), maxX),
                            height: min(max(dy, -maxY), maxY)
                        )
                    }
                    .onEnded { _ in
                        active = false
                        if reduceMotion {
                            offset = .zero
                        } else {
                            withAnimation(.spring(duration: 0.34, bounce: 0.24)) {
                                offset = .zero
                            }
                        }
                    }
            )
        }
        .frame(height: padHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("指针灵敏度试滑区")
        .accessibilityValue(String(format: "%.1f 倍", sensitivity))
    }
}
