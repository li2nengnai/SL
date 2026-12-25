import ActivityKit
import Foundation
import WidgetKit

@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    private var currentActivity: Activity<SLActivityAttributes>?

    private init() {}

    func update(
        hostName: String,
        phase: SLRemoteActivityPhase,
        connectionState: String,
        agentName: String = "SL 远程",
        taskProgress: Double,
        statusDetail: String,
        slotId: String = "full_screen",
        onlineCount: Int = 0,
        completedSlotId: String? = nil,
        completedAgentName: String? = nil,
        dispatches: [SLDispatch] = [],
        retry: Bool = false,
        isConnected: Bool = true,
        staleAfter: TimeInterval = 180
    ) {
        let now = Date()
        let staleDate = now.addingTimeInterval(max(30, staleAfter))
        SLWidgetSnapshot.save(
            SLWidgetSnapshot(
                hostName: hostName,
                activeAgent: agentName,
                activeSlot: slotId,
                statusDetail: statusDetail,
                onlineCount: onlineCount,
                updatedAt: now.timeIntervalSince1970,
                phase: phase,
                isConnected: isConnected,
                completedSlot: completedSlotId,
                completedAgent: completedAgentName,
                expiresAt: isConnected ? staleDate.timeIntervalSince1970 : now.timeIntervalSince1970
            )
        )
        WidgetCenter.shared.reloadTimelines(ofKind: "SLAgentQuickWidget")
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = SLActivityAttributes.ContentState(
            phase: phase,
            connectionState: connectionState,
            agentName: agentName,
            taskProgress: taskProgress,
            statusDetail: statusDetail,
            slotId: slotId,
            onlineCount: onlineCount,
            completedSlotId: completedSlotId,
            completedAgentName: completedAgentName,
            dispatches: dispatches,
            retry: retry
        )
        if let existing = currentActivity, existing.attributes.hostName != hostName {
            currentActivity = nil
            Task {
                await existing.end(nil, dismissalPolicy: .immediate)
            }
        }
        for act in Activity<SLActivityAttributes>.activities where act.attributes.hostName != hostName {
            Task {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
        if currentActivity == nil,
           let reusable = Activity<SLActivityAttributes>.activities.first(where: { $0.attributes.hostName == hostName }) {
            currentActivity = reusable
        }
        if let existing = currentActivity, existing.attributes.hostName == hostName {
            Task {
                await existing.update(ActivityContent(state: state, staleDate: staleDate))
            }
            return
        }
        let attrs = SLActivityAttributes(hostName: hostName)
        do {
            currentActivity = try Activity.request(
                attributes: attrs,
                content: ActivityContent(state: state, staleDate: staleDate),
                pushType: nil
            )
        } catch {
            // Local Live Activity unavailable or declined by user; never block remote session.
        }
    }

    func endAll() {
        SLWidgetSnapshot.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: "SLAgentQuickWidget")
        let active = currentActivity
        currentActivity = nil
        if let active {
            Task {
                await active.end(nil, dismissalPolicy: .immediate)
            }
        }
        for act in Activity<SLActivityAttributes>.activities {
            Task {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
