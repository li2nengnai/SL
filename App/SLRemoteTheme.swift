import SwiftUI

/// Porcelain-mist design tokens shared across Remote, Connection, and Studio screens.
enum SLMistPalette {
    static let canvas = Color(red: 0.968, green: 0.965, blue: 0.955)
    static let surface = Color.white.opacity(0.84)
    static let elevated = Color.white.opacity(0.95)
    static let ink = Color(red: 0.085, green: 0.095, blue: 0.115)
    static let secondaryInk = Color(red: 0.37, green: 0.40, blue: 0.44)
    static let tertiaryInk = Color(red: 0.55, green: 0.58, blue: 0.62)
    static let hairline = Color(red: 0.085, green: 0.095, blue: 0.115).opacity(0.09)
    static let pillBorder = Color(red: 0.085, green: 0.095, blue: 0.115).opacity(0.11)
    static let charcoal = Color(red: 0.098, green: 0.106, blue: 0.122)
    static let charcoalBorder = Color.white.opacity(0.10)
    static let online = Color(red: 0.15, green: 0.66, blue: 0.43)
    static let working = Color(red: 0.86, green: 0.54, blue: 0.14)
    static let danger = Color(red: 0.80, green: 0.25, blue: 0.24)
    static let cyan = Color(red: 0.10, green: 0.48, blue: 0.68)
}

/// Calm porcelain-mist canvas with a subtle hint of SkyLine's clouds, zero per-frame overhead.
private struct SLRemoteSky: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            SLMistPalette.canvas
            if !reduceTransparency {
                GeometryReader { bounds in
                    Image("Still.jpg")
                        .resizable()
                        .scaledToFill()
                        .frame(width: bounds.size.width, height: bounds.size.height)
                        .clipped()
                        .opacity(contrast == .increased ? 0.025 : 0.065)
                }
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.55), location: 0),
                        .init(color: SLMistPalette.canvas.opacity(0.15), location: 0.45),
                        .init(color: Color(red: 0.915, green: 0.922, blue: 0.935).opacity(0.32), location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .ignoresSafeArea(.container)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func slRemoteSky() -> some View {
        background { SLRemoteSky() }
            .preferredColorScheme(.light)
            .tint(SLMistPalette.ink)
    }
}

/// Primary deep-ink capsule action (or restrained hairline secondary pill when `prominent == false`).
struct SLRemoteAction: View {
    let title: String
    let symbol: String
    var prominent: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(prominent ? Color.white : SLMistPalette.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(pillBackground)
                .contentShape(Capsule())
        }
        .buttonStyle(SoftPress(fade: false))
    }

    @ViewBuilder
    private var pillBackground: some View {
        if prominent {
            Capsule()
                .fill(SLMistPalette.charcoal)
                .overlay { Capsule().strokeBorder(SLMistPalette.charcoalBorder, lineWidth: 0.5) }
                .shadow(color: Color.black.opacity(0.14), radius: 14, y: 6)
        } else {
            Capsule()
                .fill(SLMistPalette.surface)
                .overlay { Capsule().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.6) }
        }
    }
}

/// Lightweight porcelain pill reserved strictly for interactive selectors (screen/window, host).
struct SLMistPill<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .font(.footnote.weight(.medium))
            .foregroundStyle(SLMistPalette.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                Capsule()
                    .fill(SLMistPalette.surface)
                    .overlay { Capsule().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.6) }
                    .shadow(color: Color.black.opacity(0.04), radius: 5, y: 2)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// Minimalist centered heading on the porcelain canvas.
struct SLConnectionHeading: View {
    let symbol: String
    let accent: Color
    let title: String
    let subtitle: String
    let connecting: Bool

    var body: some View {
        VStack(spacing: 12) {
            emblem.padding(.bottom, 6)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(SLMistPalette.ink)
                .textSelection(.enabled)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(SLMistPalette.secondaryInk)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var emblem: some View {
        Image(systemName: symbol)
            .font(.system(size: 28, weight: .light))
            .foregroundStyle(accent)
            .frame(width: 72, height: 72)
            .background {
                Circle()
                    .fill(SLMistPalette.elevated)
                    .overlay { Circle().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.6) }
                    .shadow(color: Color.black.opacity(0.05), radius: 12, y: 4)
            }
            .overlay(alignment: .bottomTrailing) {
                if connecting {
                    ProgressView()
                        .tint(SLMistPalette.ink)
                        .controlSize(.small)
                        .frame(width: 24, height: 24)
                        .background(SLMistPalette.elevated, in: Circle())
                        .overlay { Circle().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.5) }
                }
            }
            .accessibilityHidden(true)
    }
}

enum SLProbeState: Equatable {
    case pending
    case probing
    case connected
    case failed
    case disabled

    var label: String {
        switch self {
        case .pending: "待探测"
        case .probing: "探测中"
        case .connected: "已连通"
        case .failed: "未连通"
        case .disabled: "未启用"
        }
    }

    var dotColor: Color {
        switch self {
        case .pending: Color.white.opacity(0.28)
        case .probing: Color(red: 0.96, green: 0.74, blue: 0.34)
        case .connected: Color(red: 0.34, green: 0.85, blue: 0.58)
        case .failed: Color(red: 0.95, green: 0.48, blue: 0.44)
        case .disabled: Color.white.opacity(0.18)
        }
    }

    var textColor: Color {
        switch self {
        case .pending, .disabled: Color.white.opacity(0.45)
        case .probing: Color(red: 0.98, green: 0.82, blue: 0.52)
        case .connected: Color(red: 0.45, green: 0.90, blue: 0.66)
        case .failed: Color(red: 0.97, green: 0.58, blue: 0.54)
        }
    }
}

struct SLProbeRow: Identifiable, Equatable {
    let id: String
    let title: String
    let detail: String
    let state: SLProbeState
}

/// High-contrast matte charcoal diagnostic card floated on the porcelain canvas during connection.
struct SLDiagnosticCard: View {
    let title: String
    let host: String
    let rows: [SLProbeRow]
    let footer: String

    private let cardShape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 14)

            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.5)

            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { index in
                    probeItem(rows[index])
                    if index < rows.count - 1 {
                        Rectangle()
                            .fill(Color.white.opacity(0.06))
                            .frame(height: 0.5)
                            .padding(.leading, 20)
                    }
                }
            }
            .padding(.vertical, 6)

            if !footer.isEmpty {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 0.5)
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(.white.opacity(0.75))
                        .controlSize(.mini)
                    Text(footer)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .background {
            cardShape
                .fill(SLMistPalette.charcoal)
                .overlay { cardShape.strokeBorder(SLMistPalette.charcoalBorder, lineWidth: 0.6) }
                .shadow(color: Color.black.opacity(0.20), radius: 28, y: 14)
        }
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Color(red: 0.45, green: 0.90, blue: 0.66))
                .frame(width: 7, height: 7)
            Text(title)
                .font(.headline)
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            if !host.isEmpty {
                Text(host)
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func probeItem(_ row: SLProbeRow) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(row.state == .disabled ? Color.white.opacity(0.42) : Color.white.opacity(0.92))
                if !row.detail.isEmpty {
                    Text(verbatim: row.detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.44))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if row.state == .probing {
                    ProgressView()
                        .tint(row.state.dotColor)
                        .controlSize(.mini)
                } else {
                    Circle()
                        .fill(row.state.dotColor)
                        .frame(width: 6, height: 6)
                }
                Text(row.state.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(row.state.textColor)
            }
            .fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
