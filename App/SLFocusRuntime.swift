import ActivityKit
import SwiftUI
import UIKit

extension Learning {
    private var focusSnapshot: SLFocusPolicy.Snapshot {
        .init(end: progress.focusEnd, completed: progress.focusLog)
    }
    private func applyFocus(_ next: SLFocusPolicy.Snapshot) {
        guard next != focusSnapshot else { return }
        // Keep the existing storage schema. A single ProgressData assignment
        // preserves the due date and completion as one atomic file replacement.
        var copy = progress
        copy.focusEnd = next.end
        copy.focusLog = next.completed
        progress = copy
    }

    func startFocus(minutes: Int, at now: Date = .now) {
        applyFocus(SLFocusPolicy.start(focusSnapshot, minutes: minutes, at: now))
    }
    func endFocus(at now: Date = .now) {
        applyFocus(SLFocusPolicy.stop(focusSnapshot, at: now))
    }
    func reconcileFocus(at now: Date = .now) {
        applyFocus(SLFocusPolicy.reconcile(focusSnapshot, at: now))
    }
}

@MainActor
final class SLFocusActivities: ObservableObject {
    enum Display: Equatable {
        case idle, requested, unavailable
    }
    @Published private(set) var display: Display = .idle
    private var wanted: Date?
    private var canRequest = false
    private var revision = 0
    private var loop: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var timerDue: Date?

    func synchronize(_ model: Learning, foreground: Bool) {
        model.reconcileFocus()
        let due = model.progress.focusEnd
        if timerDue != due {
            timer?.cancel()
            timerDue = due
            timer = nil
            if let due {
                // App-owned work, not tied to whether Home or the Focus sheet is visible.
                timer = Task { [weak self, weak model] in
                    while !Task.isCancelled {
                        let left = due.timeIntervalSinceNow
                        if left <= 0 {
                            guard let self, let model, self.timerDue == due,
                                  model.progress.focusEnd == due else { return }
                            self.synchronize(model, foreground: self.canRequest)
                            return
                        }
                        do { try await Task.sleep(for: .seconds(min(left, 30))) }
                        catch { return }
                    }
                }
            }
        }
        update(due: due, foreground: foreground)
    }

    private func update(due: Date?, foreground: Bool) {
        wanted = due
        canRequest = foreground
        revision &+= 1
        guard loop == nil else { return }
        loop = Task { [weak self] in
            guard let self else { return }
            await self.reconcile()
        }
    }

    private func reconcile() async {
        while !Task.isCancelled {
            let snapshot = revision, end = wanted
            let authorized = ActivityAuthorizationInfo().areActivitiesEnabled
            var retained = false
            for current in Activity<SLFocusAttributes>.activities {
                let currentDue = current.content.state.due
                let keep = !retained && authorized && currentDue == end
                    && currentDue > .now && current.activityState == .active
                if keep {
                    retained = true
                } else {
                    let completed = currentDue <= .now
                    let final = SLFocusAttributes.ContentState(
                        due: currentDue, phase: completed ? .complete : .cancelled)
                    await current.end(ActivityContent(state: final, staleDate: nil),
                                      dismissalPolicy: .immediate)
                }
            }
            if snapshot != revision { continue }
            if let end, end > .now {
                if retained {
                    display = .requested
                } else if authorized && canRequest && UIApplication.shared.applicationState == .active {
                    do {
                        let state = SLFocusAttributes.ContentState(due: end, phase: .timing)
                        _ = try Activity.request(
                            attributes: SLFocusAttributes(began: min(end, .now)),
                            content: ActivityContent(state: state, staleDate: end),
                            pushType: nil
                        )
                        display = .requested
                    } catch {
                        display = .unavailable
                    }
                } else if !authorized {
                    display = .unavailable
                }
            } else {
                display = .idle
            }
            loop = nil
            return
        }
        loop = nil
    }
}

@MainActor
struct SLFocusLifecycle: ViewModifier {
    @EnvironmentObject private var model: Learning
    @EnvironmentObject private var activities: SLFocusActivities
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onAppear { synchronize() }
            .onChange(of: phase) { _, _ in synchronize() }
            .onChange(of: model.progress.focusEnd) { _, _ in synchronize() }

    }

    private func synchronize() {
        activities.synchronize(model, foreground: phase == .active)
    }
}
