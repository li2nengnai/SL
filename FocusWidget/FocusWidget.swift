import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SLFocusWidget: WidgetBundle {
    var body: some Widget {
        SLQuickLaunch()
        SLCloudClock()
        SLFocusActivity()
    }
}

private struct SLWidgetTime: TimelineEntry {
    let date: Date
}

private struct SLTimeProvider: TimelineProvider {
    let clock: Bool

    func placeholder(in context: Context) -> SLWidgetTime { SLWidgetTime(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (SLWidgetTime) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SLWidgetTime>) -> Void) {
        guard clock || context.family == .systemMedium else {
            completion(Timeline(entries: [placeholder(in: context)], policy: .never))
            return
        }
        let start = Calendar.current.dateInterval(of: .minute, for: .now)!.start
        let entries = (0...60).map { SLWidgetTime(date: start.addingTimeInterval(Double($0 * 60))) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

private struct SLCloudClock: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SLCloudClock", provider: SLTimeProvider(clock: true)) { entry in
            SLWidgetClock(date: entry.date)
                .widgetURL(SLWidgetAction.focus.url)
                .containerBackground(for: .widget) { SLWidgetPaper() }
        }
        .configurationDisplayName("云时")
        .description("看时间与日期，轻点进入计划与专注。")
        .supportedFamilies([.systemSmall])
    }
}

private struct SLQuickLaunch: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "SLQuickLaunch", provider: SLTimeProvider(clock: false)) { entry in
            SLQuickLaunchView(date: entry.date)
                .containerBackground(for: .widget) { SLWidgetPaper() }
        }
        .configurationDisplayName("快捷启动")
        .description("随手记、远程电脑、专注和资料库。中号同时显示云时。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private struct SLQuickLaunchView: View {
    @Environment(\.widgetFamily) private var family
    let date: Date

    var body: some View {
        SLWidgetLaunchPad(date: date, showsClock: family == .systemMedium)
    }
}

private struct SLFocusActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SLFocusAttributes.self) { context in
            VStack(alignment: .leading, spacing: 9) {
                Label("SL · 专注", systemImage: "timer")
                    .font(.subheadline.weight(.semibold))
                value(context).font(.title2.weight(.semibold))
                if context.state.phase == .timing {
                    ProgressView(timerInterval: context.attributes.began...context.state.due, countsDown: true) {
                        EmptyView()
                    } currentValueLabel: {
                        EmptyView()
                    }
                    .tint(Color(red: 0.33, green: 0.70, blue: 0.62))
                    .accessibilityHidden(true)
                }
            }
            .padding(16)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("专注", systemImage: "timer").font(.subheadline.bold())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    value(context).font(.title3.weight(.semibold)).frame(maxWidth: 116, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.phase == .timing {
                        ProgressView(timerInterval: context.attributes.began...context.state.due, countsDown: true) {
                            EmptyView()
                        } currentValueLabel: { EmptyView() }
                        .tint(Color(red: 0.33, green: 0.70, blue: 0.62))
                        .accessibilityHidden(true)
                    }
                }
            } compactLeading: {
                Image(systemName: "timer").foregroundStyle(Color(red: 0.46, green: 0.78, blue: 0.70))
                    .accessibilityLabel("SL 专注")
            } compactTrailing: {
                value(context).font(.caption.weight(.semibold)).frame(width: 51)
            } minimal: {
                Image(systemName: "timer").accessibilityLabel("SL 专注")
            }
        }
    }

    @ViewBuilder
    private func value(_ context: ActivityViewContext<SLFocusAttributes>) -> some View {
        switch context.state.phase {
        case .timing:
            Text(timerInterval: context.attributes.began...context.state.due, countsDown: true, showsHours: true)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                .accessibilityLabel("专注剩余时间")
        case .complete:
            Text("完成")
        case .cancelled:
            Text("结束")
        }
    }
}
