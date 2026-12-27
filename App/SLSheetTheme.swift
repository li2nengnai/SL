import SwiftUI
import UIKit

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

    static func sheetFill(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.black.opacity(0.14) : Color.white.opacity(0.08)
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
        NavigationStack {
            self.scrollContentBackground(.hidden)
                .toolbarBackground(.hidden, for: .navigationBar)
        }
        .presentationBackground(.clear)
        .presentationCornerRadius(32)
        .presentationDetents([.large])
        .presentationContentInteraction(.scrolls)
        .presentationDragIndicator(.visible)
    }

    func slSheetSurface() -> some View {
        modifier(SLSheetSurfaceModifier())
    }
}

struct SLPanelOverlay<Header: View, Content: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let onDismiss: () -> Void
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    @State private var dragOffset: CGFloat = 0

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                let dy = value.translation.height
                dragOffset = dy > 0 ? dy : dy * 0.12
            }
            .onEnded { value in
                if value.translation.height > 110 || value.predictedEndTranslation.height > 200 {
                    onDismiss()
                } else {
                    withAnimation(reduceMotion ? nil : .interactiveSpring(response: 0.28, dampingFraction: 0.86)) {
                        dragOffset = 0
                    }
                }
            }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Capsule()
                    .fill(Color.primary.opacity(0.32))
                    .frame(width: 36, height: 5)
                    .padding(.top, 10)
                header()
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }
            .contentShape(Rectangle())
            .gesture(dismissGesture)

            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(y: dragOffset)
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
                    .foregroundStyle(.primary.opacity(0.75))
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
                    .foregroundStyle(.primary.opacity(0.72))
                    .padding(.horizontal, 14)
            }
        }
    }
}
