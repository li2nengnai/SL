import SwiftUI

enum SLWidgetAction: String, CaseIterable {
    case note, remote, focus, library

    var url: URL { URL(string: "sl-widget://open/" + rawValue)! }

    init?(url: URL) {
        guard let match = Self.allCases.first(where: { $0.url == url }) else { return nil }
        self = match
    }

    var label: String {
        switch self {
        case .note: return "随手记"
        case .remote: return "远程电脑"
        case .focus: return "专注"
        case .library: return "资料库"
        }
    }

    var icon: String {
        switch self {
        case .note: return "square.and.pencil"
        case .remote: return "display"
        case .focus: return "timer"
        case .library: return "square.grid.2x2"
        }
    }
}

struct SLWidgetPaper: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        scheme == .dark ? Color(white: 0.09) : Color(red: 0.984, green: 0.978, blue: 0.957)
    }
}

struct SLWidgetClock: View {
    let date: Date
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("SL").font(.system(.headline, design: .serif).bold().italic())
                Spacer(minLength: 3)
                Text(date, format: .dateTime.weekday(.abbreviated))
                    .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
                .font(.system(size: 45, weight: .medium, design: .serif))
                .monospacedDigit().tracking(-1.5).minimumScaleFactor(0.58)
            Text(date, format: .dateTime.month(.defaultDigits).day())
                .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Canvas { context, size in
                for line in 0..<10 {
                    let y = size.height * CGFloat(line) / 16
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: y + 5))
                    path.addCurve(to: CGPoint(x: size.width, y: y + 3),
                                  control1: CGPoint(x: size.width * 0.39, y: y - 18 + CGFloat(line)),
                                  control2: CGPoint(x: size.width * 0.63, y: y + 21 - CGFloat(line)))
                    context.stroke(path, with: .color(.primary.opacity(0.65 - Double(line) * 0.05)), lineWidth: 0.8)
                }
            }.frame(height: 23).accessibilityHidden(true)
        }
        .lineLimit(1)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .accessibilityElement(children: .combine)
    }
}

struct SLWidgetLaunchPad: View {
    let date: Date
    let showsClock: Bool

    var body: some View {
        HStack(spacing: 20) {
            if showsClock {
                Link(destination: SLWidgetAction.focus.url) {
                    SLWidgetClock(date: date)
                }.foregroundStyle(.primary).frame(maxWidth: .infinity)
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow { action(.note); action(.remote) }
                GridRow { action(.focus); action(.library) }
            }.frame(maxWidth: .infinity)
        }
    }

    private func action(_ item: SLWidgetAction) -> some View {
        Link(destination: item.url) {
            VStack(spacing: 4) {
                Image(systemName: item.icon).font(.system(size: 19, weight: .medium))
                Text(item.label).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 17))
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityLabel(item.label)
        .accessibilityIdentifier("widget-" + item.rawValue)
    }
}

#if DEBUG && targetEnvironment(simulator)
struct SLWidgetProof: View {
    let open: (URL) -> Void

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 20) {
                SLWidgetClock(date: .now)
                    .padding(16).frame(width: 158, height: 158)
                    .background(SLWidgetPaper()).clipShape(RoundedRectangle(cornerRadius: 26))
                SLWidgetLaunchPad(date: .now, showsClock: false)
                    .padding(16).frame(width: 158, height: 158)
                    .background(SLWidgetPaper()).clipShape(RoundedRectangle(cornerRadius: 26))
            }
            SLWidgetLaunchPad(date: .now, showsClock: true)
                .padding(16).frame(width: 336, height: 158)
                .background(SLWidgetPaper()).clipShape(RoundedRectangle(cornerRadius: 26))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.gray.ignoresSafeArea())
        .environment(\.openURL, OpenURLAction { url in open(url); return .handled })
    }
}
#endif
