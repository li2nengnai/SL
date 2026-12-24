import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SLWidgetBundle: WidgetBundle {
    var body: some Widget {
        SLRemoteLiveActivity()
        SLAgentQuickWidget()
    }
}

struct SLRemoteLiveActivity: Widget {
    private let viewAccent = Color(red: 0.494, green: 0.608, blue: 0.710) // #7E9BB5
    private let waitAccent = Color(red: 0.769, green: 0.643, blue: 0.424) // #C4A46C

    private func accentColor(for phase: SLRemoteActivityPhase) -> Color {
        phase == .viewing ? viewAccent : waitAccent
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SLActivityAttributes.self) { context in
            let accent = accentColor(for: context.state.phase)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: context.state.phase.symbolName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 34, height: 34)
                        .background(accent.opacity(0.18), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.onlineCount > 0 ? "\(context.state.onlineCount) 在线 · \(context.state.agentName)" : context.attributes.hostName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(context.state.agentName) · \(context.state.connectionState)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(context.state.statusDetail)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.16), in: Capsule())
                }
                if context.state.taskProgress < 1.0 {
                    ProgressView(value: min(1.0, max(0.0, context.state.taskProgress)))
                        .tint(accent)
                }
            }
            .padding(14)
            .widgetURL(SLRemoteDeepLink.url(slot: context.state.slotId))
            .activityBackgroundTint(.clear)
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let accent = accentColor(for: context.state.phase)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: "cloud.fill")
                            .foregroundStyle(accent)
                        Text(context.state.agentName)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Link(destination: SLRemoteDeepLink.url(slot: context.state.slotId)) {
                        Text("直达窗口")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.18), in: Capsule())
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(context.state.connectionState)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(context.state.statusDetail)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if context.state.taskProgress < 1.0 {
                            ProgressView(value: min(1.0, max(0.0, context.state.taskProgress)))
                                .tint(accent)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "cloud.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text(context.state.phase.compactLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } minimal: {
                Image(systemName: "cloud.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityLabel(context.state.connectionState)
            }
            .widgetURL(SLRemoteDeepLink.url(slot: context.state.slotId))
            .keylineTint(viewAccent.opacity(0.55))
        }
    }
}

private struct SLQuickEntry: TimelineEntry {
    let date: Date
    let snapshot: SLWidgetSnapshot?
}

private struct SLQuickProvider: TimelineProvider {
    func placeholder(in context: Context) -> SLQuickEntry {
        SLQuickEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (SLQuickEntry) -> Void) {
        completion(SLQuickEntry(date: .now, snapshot: SLWidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SLQuickEntry>) -> Void) {
        let entry = SLQuickEntry(date: .now, snapshot: SLWidgetSnapshot.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct SLAgentQuickWidget: Widget {
    let kind: String = "SLAgentQuickWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SLQuickProvider()) { entry in
            SLAgentQuickWidgetView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("SL 多 Agent 直达")
        .description("一瞥查看电脑延迟，点击直达对应 Agent 窗口。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

private struct SLAgentQuickWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SLQuickEntry

    private let quickSlots: [(slot: String, name: String, icon: String)] = [
        ("antigravity", "反重力", "sparkles"),
        ("gemini", "Gemini", "wand.and.stars"),
        ("dsh", "DSH", "bolt"),
        ("doubao", "豆包", "bubble.left.and.bubble.right"),
    ]

    var body: some View {
        switch family {
        case .accessoryInline:
            Label(
                entry.snapshot.map { "SL · \($0.statusDetail)" } ?? "SL 远程",
                systemImage: "cloud.fill"
            )
            .widgetURL(SLRemoteDeepLink.url(slot: entry.snapshot?.activeSlot ?? "full_screen"))

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "cloud.fill").font(.caption2)
                    Text(entry.snapshot?.activeAgent ?? "SL 远程").font(.caption.weight(.semibold)).lineLimit(1)
                }
                Text(entry.snapshot.map { "在线 · \($0.statusDetail)" } ?? "轻点直达电脑工作区")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SLRemoteDeepLink.url(slot: entry.snapshot?.activeSlot ?? "full_screen"))

        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "cloud.fill")
                        .font(.title3.weight(.semibold))
                        .widgetAccentable()
                    Spacer()
                    Text(entry.snapshot?.statusDetail ?? "就绪")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(entry.snapshot?.activeAgent ?? "远程工作台")
                    .font(.headline)
                    .lineLimit(1)
                Text(entry.snapshot.map { "\($0.hostName)" } ?? "轻点连接电脑")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(2)
            .widgetURL(SLRemoteDeepLink.url(slot: entry.snapshot?.activeSlot ?? "full_screen"))

        default:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(entry.snapshot?.hostName ?? "SL 远程控制台", systemImage: "cloud.fill")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .widgetAccentable()
                    Spacer()
                    Text(entry.snapshot?.statusDetail ?? "点谁进谁")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    ForEach(quickSlots, id: \.slot) { item in
                        Link(destination: SLRemoteDeepLink.url(slot: item.slot)) {
                            VStack(spacing: 6) {
                                ZStack(alignment: .topTrailing) {
                                    Image(systemName: item.icon)
                                        .font(.system(size: 16, weight: .semibold))
                                        .frame(width: 34, height: 34)
                                        .background(Color.primary.opacity(0.08), in: Circle())
                                        .widgetAccentable()
                                    if entry.snapshot?.activeSlot == item.slot {
                                        Circle()
                                            .fill(Color.green)
                                            .frame(width: 6, height: 6)
                                    }
                                }
                                Text(item.name)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.vertical, 6)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }
            .padding(2)
        }
    }
}
