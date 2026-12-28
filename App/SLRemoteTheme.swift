import SwiftUI

/// Static sky for the studio and connection screens. The video canvas has its own background.
private struct SLRemoteSky: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { bounds in
            Image("Still.jpg")
                .resizable()
                .scaledToFill()
                .frame(width: bounds.size.width, height: bounds.size.height)
                .clipped()
                .opacity(reduceTransparency ? 0 : (contrast == .increased ? 0.22 : 0.48))
        }
        .background(Color(red: 0.085, green: 0.13, blue: 0.19))
        .overlay {
            LinearGradient(stops: [
                .init(color: Color(red: 0.08, green: 0.12, blue: 0.18).opacity(0.64), location: 0),
                .init(color: Color(red: 0.164, green: 0.16, blue: 0.181).opacity(0.45), location: 0.36),
                .init(color: Color(red: 0.035, green: 0.07, blue: 0.12).opacity(0.68), location: 1)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea(.container)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func slRemoteSky() -> some View {
        background { SLRemoteSky() }
            .preferredColorScheme(.dark)
            .tint(.white)
    }
}

struct SLRemoteAction: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.headline)
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 54)
                .contentShape(Capsule())
                .slGlass(in: Capsule(), style: .clearRimless, interactive: true)
        }
        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
    }
}

struct SLConnectionHeading: View {
    let symbol: String
    let accent: Color
    let title: String
    let subtitle: String
    let connecting: Bool

    var body: some View {
        VStack(spacing: 12) {
            emblem.padding(.bottom, 10)
            Text(title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .textSelection(.enabled)
            Text(subtitle)
                .font(.subheadline)
                .lineSpacing(4)
                .foregroundStyle(.white.opacity(0.86))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var emblem: some View {
        Image(systemName: symbol)
            .font(.system(size: 34, weight: .light))
            .foregroundStyle(accent)
            .frame(width: 86, height: 86)
            .slGlass(in: Circle(), style: .clearRimless)
            .overlay(alignment: .bottomTrailing) {
                if connecting {
                    ProgressView().tint(.white).controlSize(.small)
                        .frame(width: 26, height: 26)
                        .background(Color(red: 0.13, green: 0.18, blue: 0.23), in: Circle())
                }
            }
            .accessibilityHidden(true)
    }
}
