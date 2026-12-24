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
    private let doneAccent = Color(red: 0.204, green: 0.780, blue: 0.349) // #34C759

    private func accentColor(for phase: SLRemoteActivityPhase) -> Color {
        switch phase {
        case .viewing, .controlling: return viewAccent
        case .agentDone: return doneAccent
        case .connecting, .waiting, .locked, .awaitingLogin, .suspended: return waitAccent
        }
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SLActivityAttributes.self) { context in
            let accent = context.isStale ? waitAccent : accentColor(for: context.state.phase)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: context.isStale ? "wifi.slash" : context.state.phase.symbolName)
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
                        Text(context.isStale ? "状态已过期 · 轻点重连" : "\(context.state.agentName) · \(context.state.connectionState)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(context.isStale ? "已过期" : context.state.statusDetail)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.16), in: Capsule())
                }
                if !context.isStale, let doneName = context.state.completedAgentName, let doneSlot = context.state.completedSlotId {
                    Link(destination: SLRemoteDeepLink.url(slot: doneSlot)) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(doneAccent)
                            Text("\(doneName) 已完工 · 轻点查看")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(doneAccent.opacity(0.14), in: Capsule())
                    }
                }
                if !context.isStale && context.state.taskProgress < 1.0 {
                    ProgressView(value: min(1.0, max(0.0, context.state.taskProgress)))
                        .tint(accent)
                }
            }
            .padding(14)
            .widgetURL(SLRemoteDeepLink.url(slot: context.state.slotId))
            .activityBackgroundTint(.clear)
            .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let accent = context.isStale ? waitAccent : accentColor(for: context.state.phase)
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
                    if !context.isStale, let doneSlot = context.state.completedSlotId, let doneName = context.state.completedAgentName {
                        Link(destination: SLRemoteDeepLink.url(slot: doneSlot)) {
                            Text("\(doneName)完工")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(doneAccent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(doneAccent.opacity(0.18), in: Capsule())
                        }
                    } else {
                        Link(destination: SLRemoteDeepLink.url(slot: context.state.slotId)) {
                            Text("直达窗口")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(accent.opacity(0.18), in: Capsule())
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(context.isStale ? "状态已过期 · 轻点重连" : context.state.connectionState)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(context.isStale ? "已过期" : context.state.statusDetail)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if !context.isStale && context.state.taskProgress < 1.0 {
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
                Text(context.isStale ? "过期" : context.state.phase.compactLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } minimal: {
                Image(systemName: "cloud.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityLabel(context.isStale ? "连接状态已过期" : context.state.connectionState)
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
        let now = Date()
        let snap = SLWidgetSnapshot.load()
        var entries = [SLQuickEntry(date: now, snapshot: snap)]
        if let snap, snap.isLive(at: now) {
            let expTs = snap.expiresAt ?? (snap.updatedAt + 180)
            let expDate = Date(timeIntervalSince1970: expTs + 1)
            if expDate > now {
                entries.append(SLQuickEntry(date: expDate, snapshot: snap))
            }
        }
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: now) ?? now.addingTimeInterval(900)
        completion(Timeline(entries: entries, policy: .after(next)))
    }
}

struct SLAgentQuickWidget: Widget {
    let kind: String = "SLAgentQuickWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SLQuickProvider()) { entry in
            SLAgentQuickWidgetView(date: entry.date, snapshot: entry.snapshot)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("SL 多 Agent 直达")
        .description("一瞥查看电脑延迟，点击直达对应 Agent 窗口。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}
