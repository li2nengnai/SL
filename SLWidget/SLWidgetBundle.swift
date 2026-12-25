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
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SLActivityAttributes.self) { context in
            SLDispatchView(state: context.state, stale: context.isStale, lockScreen: true)
                .padding(6)
                .widgetURL(SLRemoteDeepLink.url(slot: context.state.destination))
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(.primary)
        } dynamicIsland: { context in
            let state = context.state
            let count = state.attention.count
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("SL", systemImage: "cloud.fill").font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(stale ? "已过期" : count > 0 ? "\(count) 项待处理" : state.phase.shortLabel)
                        .font(.caption.weight(.medium))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    SLDispatchView(state: state, stale: stale, lockScreen: false)
                }
            } compactLeading: {
                Image(systemName: stale ? "arrow.clockwise" : count > 0 ? "tray.full.fill" : "cloud.fill")
            } compactTrailing: {
                Text(stale ? "刷新" : count > 0 ? "待\(count)" : state.phase.compactLabel)
                    .font(.caption2.weight(.semibold))
            } minimal: {
                Image(systemName: stale ? "arrow.clockwise" : count > 0 ? "tray.full.fill" : "cloud.fill")
                    .accessibilityLabel(stale ? "状态已过期" : state.actionTitle)
            }
            .widgetURL(SLRemoteDeepLink.url(slot: state.destination))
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
