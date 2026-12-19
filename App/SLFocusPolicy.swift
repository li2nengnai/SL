import Foundation

/// Pure calculation. It does not own a clock, persistence, or ActivityKit.
enum SLFocusPolicy {
    struct Snapshot: Equatable {
        var end: Date?
        var completed: [Date]
    }

    static func reconcile(_ before: Snapshot, at now: Date) -> Snapshot {
        guard let end = before.end, end <= now else { return before }
        var next = before
        next.end = nil
        if !next.completed.contains(end) { next.completed.append(end) }
        return next
    }

    static func start(_ before: Snapshot, minutes: Int, at now: Date) -> Snapshot {
        var next = reconcile(before, at: now)
        guard next.end == nil, (1...120).contains(minutes) else { return next }
        next.end = now.addingTimeInterval(Double(minutes) * 60)
        return next
    }

    static func stop(_ before: Snapshot, at now: Date) -> Snapshot {
        var next = reconcile(before, at: now)
        next.end = nil
        return next
    }

    static func secondsLeft(ending: Date, at now: Date) -> Int {
        let delta = ending.timeIntervalSince(now)
        guard delta.isFinite, delta > 0 else { return 0 }
        return Int(min(delta.rounded(.up), 120 * 60))
    }
}
