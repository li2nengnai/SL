import SwiftUI

struct RemoteAgentSlot: Identifiable, Codable, Equatable {
    let slot: String
    let name: String
    let online: Bool
    let manualOnly: Bool
    let activeOutput: Bool
    let collapseWhenOffline: Bool

    var id: String { slot }

    var state: String? = nil
    var onlineStatus: String { online ? (activeOutput ? "文字更新中" : "在线") : "离线" }

    func workState(_ dispatch: SLDispatch.Status?) -> StudioAgentWorkState {
        guard online else { return .resting }
        switch state {
        case "overworked": return .overworked()
        case "streaming": return .streaming()
        case "thinking": return .thinking()
        case "resting": return .resting
        case "idle": return .idle
        default:
            if activeOutput { return .streaming() }
            if dispatch == .submitted || dispatch == .sending { return .thinking() }
            return .idle
        }
    }

    static let defaults: [RemoteAgentSlot] = [
        RemoteAgentSlot(slot: "antigravity", name: "反重力", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "gemini", name: "Gemini", online: false, manualOnly: true, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "dsh", name: "DSH", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "doubao", name: "豆包", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "codex", name: "Codex", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: true),
    ]
}

struct RemoteClipboardPayload: Equatable {
    let text: String
    let sha256: String
    let utf8Bytes: Int
    let charCount: Int
    let preview: String
}

extension StudioAgentID {
    var title: String { StudioCharacterSkin.defaultSkins[self]?.displayName ?? rawValue }
}

struct StudioLine: Identifiable {
    let id = UUID()
    let time = Date()
    let text: String
    let sent: Bool
}
