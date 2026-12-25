import ActivityKit
import Foundation

enum SLRemoteActivityPhase: String, Codable, Hashable {
    case connecting
    case waiting
    case locked
    case awaitingLogin
    case viewing
    case controlling
    case suspended
    case agentDone

    var shortLabel: String {
        switch self {
        case .connecting: return "连接中"
        case .waiting: return "待批准"
        case .locked: return "已锁定"
        case .awaitingLogin: return "待登录"
        case .viewing: return "只看"
        case .controlling: return "可控"
        case .suspended: return "待机"
        case .agentDone: return "已完工"
        }
    }

    var compactLabel: String {
        switch self {
        case .connecting: return "连接"
        case .waiting: return "待批"
        case .locked: return "已锁"
        case .awaitingLogin: return "待登"
        case .viewing: return "只看"
        case .controlling: return "可控"
        case .suspended: return "待机"
        case .agentDone: return "完工"
        }
    }

    var symbolName: String {
        switch self {
        case .viewing: return "eye.fill"
        case .controlling: return "cursorarrow.click"
        case .agentDone: return "checkmark.circle.fill"
        case .suspended: return "moon.zzz.fill"
        case .locked, .awaitingLogin: return "lock.fill"
        case .connecting, .waiting: return "desktopcomputer"
        }
    }
}

struct SLDispatch: Identifiable, Codable, Hashable {
    enum Status: String, Codable {
        case ready = "在线", sending = "待回执", submitted = "已回车", pasted = "已粘贴"
        case running = "输出中", review = "待查看", uncertain = "待核对", rejected = "未粘贴"

        var needsAttention: Bool { self == .review || self == .uncertain || self == .rejected }
    }

    let id: String
    let name: String
    let status: Status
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
        var completedSlotId: String? = nil
        var completedAgentName: String? = nil
        var dispatches: [SLDispatch]? = nil
        var retry: Bool? = nil

        var attention: [SLDispatch] { (dispatches ?? []).filter { $0.status.needsAttention } }
        var destination: String { attention.first?.id ?? slotId }

        var actionTitle: String {
            if retry == true { return "连接中断，轻点重试" }
            switch phase {
            case .waiting: return "请在电脑上批准配对"
            case .locked: return "请先解锁电脑"
            case .awaitingLogin: return "请先登录电脑"
            default: break
            }
            if let first = attention.first {
                let more = attention.count > 1 ? " · 另有 \(attention.count - 1) 项" : ""
                return "\(first.name) \(first.status.rawValue)\(more)"
            }
            return "暂无待办"
        }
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
    var phase: SLRemoteActivityPhase = .viewing
    var isConnected: Bool = true
    var completedSlot: String? = nil
    var completedAgent: String? = nil
    var expiresAt: TimeInterval? = nil

    enum CodingKeys: String, CodingKey {
        case hostName, activeAgent, activeSlot, statusDetail, onlineCount, updatedAt
        case phase, isConnected, completedSlot, completedAgent, expiresAt
    }

    init(
        hostName: String,
        activeAgent: String,
        activeSlot: String,
        statusDetail: String,
        onlineCount: Int,
        updatedAt: TimeInterval,
        phase: SLRemoteActivityPhase = .viewing,
        isConnected: Bool = true,
        completedSlot: String? = nil,
        completedAgent: String? = nil,
        expiresAt: TimeInterval? = nil
    ) {
        self.hostName = hostName
        self.activeAgent = activeAgent
        self.activeSlot = activeSlot
        self.statusDetail = statusDetail
        self.onlineCount = onlineCount
        self.updatedAt = updatedAt
        self.phase = phase
        self.isConnected = isConnected
        self.completedSlot = completedSlot
        self.completedAgent = completedAgent
        self.expiresAt = expiresAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hostName = try c.decode(String.self, forKey: .hostName)
        activeAgent = try c.decode(String.self, forKey: .activeAgent)
        activeSlot = try c.decode(String.self, forKey: .activeSlot)
        statusDetail = try c.decode(String.self, forKey: .statusDetail)
        onlineCount = try c.decode(Int.self, forKey: .onlineCount)
        updatedAt = try c.decode(TimeInterval.self, forKey: .updatedAt)
        phase = try c.decodeIfPresent(SLRemoteActivityPhase.self, forKey: .phase) ?? .viewing
        isConnected = try c.decodeIfPresent(Bool.self, forKey: .isConnected) ?? true
        completedSlot = try c.decodeIfPresent(String.self, forKey: .completedSlot)
        completedAgent = try c.decodeIfPresent(String.self, forKey: .completedAgent)
        expiresAt = try c.decodeIfPresent(TimeInterval.self, forKey: .expiresAt)
    }

    func isLive(at now: Date = .now, maxAge: TimeInterval = 180) -> Bool {
        guard isConnected else { return false }
        let ts = now.timeIntervalSince1970
        if let exp = expiresAt, ts > exp { return false }
        return ts >= updatedAt - 5 && (ts - updatedAt) <= maxAge
    }

    private static let suiteName = "group.com.li2nengnai.sl"
    private static let key = "sl_remote_widget_snapshot_v1"

    static func save(_ snapshot: SLWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    static func clear() {
        UserDefaults(suiteName: suiteName)?.removeObject(forKey: key)
    }

    static func load() -> SLWidgetSnapshot? {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: key),
              let snap = try? JSONDecoder().decode(SLWidgetSnapshot.self, from: data) else { return nil }
        return snap
    }
}
