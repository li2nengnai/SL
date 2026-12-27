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
        scheme == .dark ? Color.black.opacity(0.24) : Color.white.opacity(0.28)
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

private struct PanelBackgroundClearer: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            // 只沿当前弹层的容器链清底，不进入 presentingViewController。
            var host: UIViewController? = self
            while let current = host {
                current.viewIfLoaded?.backgroundColor = .clear
                host = current.parent
            }
            navigationController?.view.backgroundColor = .clear
            #if compiler(>=6.2)
            if #available(iOS 26.0, *), let item = navigationController?.topViewController?.navigationItem {
                for button in (item.leftBarButtonItems ?? []) + (item.rightBarButtonItems ?? []) {
                    if !button.hidesSharedBackground { button.hidesSharedBackground = true }
                }
            }
            #endif
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
}

extension View {
    func slPanelSheet() -> some View {
        let shell = RoundedRectangle(cornerRadius: 32, style: .continuous)
        return NavigationStack {
            self.scrollContentBackground(.hidden)
                .toolbarBackground(.hidden, for: .navigationBar)
                .background { PanelBackgroundClearer().allowsHitTesting(false) }
        }
        .background {
            Color.clear.slGlass(in: shell, style: .homeThin)
                .ignoresSafeArea(.container)
                .allowsHitTesting(false)
        }
        .presentationBackground(.clear)
        .presentationCornerRadius(32)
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
