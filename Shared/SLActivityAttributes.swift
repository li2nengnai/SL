import ActivityKit
import Foundation

enum SLRemoteActivityPhase: String, Codable, Hashable {
    case connecting
    case waiting
    case locked
    case awaitingLogin
    case viewing

    var shortLabel: String {
        switch self {
        case .connecting: return "连接中"
        case .waiting: return "待批准"
        case .locked: return "已锁定"
        case .awaitingLogin: return "待登录"
        case .viewing: return "只看"
        }
    }

    var compactLabel: String {
        switch self {
        case .connecting: return "连接"
        case .waiting: return "待批"
        case .locked: return "已锁"
        case .awaitingLogin: return "待登"
        case .viewing: return "只看"
        }
    }

    var symbolName: String {
        switch self {
        case .viewing: return "eye.fill"
        case .locked, .awaitingLogin: return "lock.fill"
        case .connecting, .waiting: return "desktopcomputer"
        }
    }
}

struct SLActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: SLRemoteActivityPhase
        var connectionState: String
        var agentName: String
        var taskProgress: Double
        var statusDetail: String
        var slotId: String = "full_screen"
        var onlineCount: Int = 0
    }

    var hostName: String
}

enum SLRemoteDeepLink {
    static let scheme = "sl"

    static func url(slot: String = "full_screen", pullClipboard: Bool = false) -> URL {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "remote"
        var items: [URLQueryItem] = []
        let clean = slot.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !clean.isEmpty {
            items.append(URLQueryItem(name: "slot", value: clean))
        }
        if pullClipboard {
            items.append(URLQueryItem(name: "pull_clip", value: "1"))
        }
        comps.queryItems = items.isEmpty ? nil : items
        return comps.url ?? URL(string: "sl://remote")!
    }

    static func parse(_ url: URL) -> (slot: String?, pullClipboard: Bool)? {
        guard url.scheme?.lowercased() == scheme,
              url.host?.lowercased() == "remote" else { return nil }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let q = comps?.queryItems ?? []
        let slot = q.first(where: { $0.name == "slot" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let pull = q.first(where: { $0.name == "pull_clip" })?.value == "1"
        return (slot: (slot?.isEmpty == false) ? slot : nil, pullClipboard: pull)
    }
}

struct SLWidgetSnapshot: Codable, Equatable {
    var hostName: String
    var activeAgent: String
    var activeSlot: String
    var statusDetail: String
    var onlineCount: Int
    var updatedAt: TimeInterval

    private static let suiteName = "group.com.li2nengnai.sl"
    private static let key = "sl_remote_widget_snapshot_v1"

    static func save(_ snapshot: SLWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func load() -> SLWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: key),
              let snap = try? JSONDecoder().decode(SLWidgetSnapshot.self, from: data) else { return nil }
        return snap
    }
}
