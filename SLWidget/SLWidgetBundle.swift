import ActivityKit
import SwiftUI
import WidgetKit

@main
struct SLWidgetBundle: WidgetBundle {
    var body: some Widget {
        SLRemoteLiveActivity()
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
                        Text(context.attributes.hostName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("\(context.state.agentName) · \(context.state.connectionState)")
                            .font(.caption)
                            .foregroundStyle(Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(context.state.statusDetail)
                        .font(.caption2.monospacedDigit())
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
            .activityBackgroundTint(Color(red: 0.078, green: 0.114, blue: 0.157).opacity(0.68))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let accent = accentColor(for: context.state.phase)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.state.phase.symbolName)
                            .foregroundStyle(accent)
                        Text(context.state.agentName)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.phase.shortLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(context.attributes.hostName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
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
                Image(systemName: context.state.phase.symbolName)
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text(context.state.phase.compactLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            } minimal: {
                Image(systemName: context.state.phase.symbolName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                    .accessibilityLabel(context.state.connectionState)
            }
            .keylineTint(viewAccent.opacity(0.55))
        }
    }
}
