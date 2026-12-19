import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SLFocusWidget: WidgetBundle {
    var body: some Widget { SLFocusActivity() }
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
