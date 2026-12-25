import SwiftUI

struct SLTopFloatingIsland: View {
    @Environment(\.colorScheme) private var scheme

    let spaceName: String
    let isMakeActive: Bool
    let onSpaces: () -> Void
    let onMake: () -> Void
    let onRemote: () -> Void
    let onOptions: () -> Void
    let onRecent: () -> Void
    let onEdit: () -> Void

    private var dividerColor: Color {
        Color.primary.opacity(scheme == .dark ? 0.16 : 0.12)
    }

    private func pillFill(active: Bool) -> Color {
        if active {
            return Color.primary.opacity(scheme == .dark ? 0.16 : 0.10)
        }
        return Color.primary.opacity(scheme == .dark ? 0.07 : 0.045)
    }

    var body: some View {
        SLGlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    Button(action: onSpaces) {
                        HStack(spacing: 6) {
                            Text(spaceName)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .contentTransition(.interpolate)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress(fade: false))
                    .accessibilityIdentifier("spaces")
                    .accessibilityHint("切换或新建空间")

                    Spacer(minLength: 4)

                    Rectangle()
                        .fill(dividerColor)
                        .frame(width: 0.5, height: 18)
                        .accessibilityHidden(true)

                    HStack(spacing: 4) {
                        Button(action: onMake) {
                            Text("创作")
                                .font(.footnote.weight(isMakeActive ? .semibold : .medium))
                                .foregroundStyle(isMakeActive ? .primary : .secondary)
                                .padding(.horizontal, 11)
                                .frame(height: 30)
                                .background(pillFill(active: isMakeActive), in: Capsule())
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false))
                        .accessibilityIdentifier("quick-make")

                        Button(action: onRemote) {
                            Text("远程")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 11)
                                .frame(height: 30)
                                .background(pillFill(active: false), in: Capsule())
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false))
                        .accessibilityIdentifier("quick-remote")
                    }
                    .padding(.leading, 8)
                    .padding(.trailing, 7)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .slGlass(in: Capsule(), style: .home, interactive: true)

                Button(action: onOptions) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17, weight: .medium))
                        .frame(width: 44, height: 44)
                        .slGlass(in: Circle(), style: .home, interactive: true)
                }
                .buttonStyle(SoftPress(fade: false))
                .accessibilityLabel("空间设置")
                .accessibilityIdentifier("options")
                .contextMenu {
                    Button("最近打开", systemImage: "clock.arrow.circlepath", action: onRecent)
                    Button("布置桌面", systemImage: "rectangle.3.group", action: onEdit)
                }
            }
        }
    }
}

struct SLHorizonBrandView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("sl.homeMotto") private var homeMotto = "云端常明"
    @State private var breathing = false
    @State private var sweepProgress: CGFloat = 0

    private let rulerWidth: CGFloat = 226
    private let rulerHeight: CGFloat = 0.75
    private let sweepBandWidth: CGFloat = 56

    private var brandInk: Color {
        scheme == .dark
            ? Color(red: 0.722, green: 0.831, blue: 0.847)
            : Color(red: 0.176, green: 0.278, blue: 0.294)
    }

    private var secondaryInk: Color {
        brandInk.opacity(scheme == .dark ? 0.78 : 0.72)
    }

    private var sweepHighlight: Color {
        scheme == .dark ? .white.opacity(0.88) : .white.opacity(0.95)
    }

    private var trimmedMotto: String {
        homeMotto.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text("S")
                        .font(.custom("Georgia-BoldItalic", size: 23, relativeTo: .title2))
                        .foregroundStyle(brandInk)
                    Text("ky")
                        .font(.system(size: 14, weight: .light))
                        .foregroundStyle(secondaryInk)
                    Text("L")
                        .font(.custom("Georgia-BoldItalic", size: 23, relativeTo: .title2))
                        .foregroundStyle(brandInk)
                        .padding(.leading, 1)
                    Text("ine")
                        .font(.system(size: 14, weight: .light))
                        .foregroundStyle(secondaryInk)
                }

                Circle()
                    .fill(brandInk)
                    .frame(width: 6, height: 6)
                    .scaleEffect(reduceMotion ? 1.0 : (breathing ? 1.16 : 0.84))
                    .opacity(reduceMotion ? 0.84 : (breathing ? 1.0 : 0.42))
                    .shadow(color: brandInk.opacity(reduceMotion ? 0.2 : (breathing ? 0.45 : 0.1)), radius: 4, x: 0, y: 0)

                if !trimmedMotto.isEmpty {
                    Text(trimmedMotto)
                        .font(.caption.weight(.medium))
                        .tracking(1.2)
                        .foregroundStyle(secondaryInk)
                        .lineLimit(1)
                }
            }

            ZStack(alignment: .leading) {
                LinearGradient(
                    stops: [
                        .init(color: brandInk.opacity(scheme == .dark ? 0.56 : 0.44), location: 0.0),
                        .init(color: brandInk.opacity(scheme == .dark ? 0.26 : 0.18), location: 0.58),
                        .init(color: brandInk.opacity(0.0), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: rulerWidth, height: rulerHeight)

                if !reduceMotion {
                    LinearGradient(
                        colors: [.clear, sweepHighlight, .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: sweepBandWidth, height: rulerHeight)
                    .offset(x: -sweepBandWidth + sweepProgress * (rulerWidth + sweepBandWidth))
                }
            }
            .frame(width: rulerWidth, height: rulerHeight, alignment: .leading)
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0.0),
                        .init(color: .white.opacity(0.75), location: 0.65),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: rulerWidth, height: rulerHeight)
            )
        }
        .id(reduceMotion)
        .task(id: reduceMotion) {
            breathing = false
            sweepProgress = 0
            guard !reduceMotion else { return }
            await Task.yield()
            guard !Task.isCancelled, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) {
                breathing = true
            }
            withAnimation(.linear(duration: 4.4).repeatForever(autoreverses: false)) {
                sweepProgress = 1
            }
        }
        .accessibilityHidden(true)
    }
}
