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
    }

    var hostName: String
}
