import SwiftUI
import UIKit
import Combine
import UserNotifications
import AVFoundation
import CryptoKit
import Network
import Security

enum RemoteStage: Equatable {
    case disconnected
    case scanning
    case connecting(host: String)
    case waiting(host: String, code: String)
    case hostStatus(host: String, desktopState: String)
    case viewOnly(host: String, code: String)
    case requestingControl(host: String, code: String)
    case controllable(host: String, code: String)
    case ended(reason: String)
    case failed(reason: String)
}

struct TrustedHostRecord: Codable, Equatable {
    let host: String
    let ep: String
    var lanEp: String? = nil
    var wanEp: String? = nil
    let fp: String
    let pairedAt: TimeInterval
    var lastConnected: TimeInterval?
}

struct RemoteDiagnostic: Equatable {
    var target: String = "—"
    var startedAt: Date?
    var elapsedMs: Int = 0
    var stage: String = "未开始"
    var errorDomain: String = "—"
    var errorCode: String = "—"
}

private enum KeychainError: Error {
    case readFailed(OSStatus)
    case writeFailed(OSStatus)
    case invalidData
}

private enum RemoteKeychain {
    private static let service = "com.li2nengnai.sl.remote.trust"
    private static let hostAccount = "trusted_host_v2"
    private static let devIdAccount = "device_id_v2"
    private static let keyTag = "com.li2nengnai.sl.remote.devkey.v2"

    static func loadHostResult() -> Result<TrustedHostRecord?, KeychainError> {
        switch readData(account: hostAccount) {
        case .failure(let err):
            return .failure(err)
        case .success(nil):
            return .success(nil)
        case .success(let data?):
            guard let rec = try? JSONDecoder().decode(TrustedHostRecord.self, from: data) else {
                return .failure(.invalidData)
            }
            return .success(rec)
        }
    }

    static func loadHost() -> TrustedHostRecord? {
        (try? loadHostResult().get()) ?? nil
    }

    static func saveHost(_ record: TrustedHostRecord) -> Result<Void, KeychainError> {
        guard let data = try? JSONEncoder().encode(record) else { return .failure(.invalidData) }
        return writeData(data, account: hostAccount)
    }

    static func clearHost() -> Result<Void, KeychainError> {
        deleteData(account: hostAccount)
    }

    static func deviceIdResult() -> Result<String, KeychainError> {
        switch readData(account: devIdAccount) {
        case .failure(let err):
            return .failure(err)
        case .success(let d?):
            guard let s = String(data: d, encoding: .utf8), !s.isEmpty else {
                return .failure(.invalidData)
            }
            return .success(s)
        case .success(nil):
            let id = "iphone-" + UUID().uuidString.lowercased()
            guard let d = id.data(using: .utf8) else { return .failure(.invalidData) }
            switch writeData(d, account: devIdAccount) {
            case .success:
                return .success(id)
            case .failure(let err):
                return .failure(err)
            }
        }
    }

    static func loadOrCreatePrivateKeyResult() -> Result<SecKey, KeychainError> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: keyTag.data(using: .utf8)!,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecReturnRef as String: true,
        ]
        var out: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &out)
        if status == errSecSuccess, let ref = out {
            return .success(ref as! SecKey)
        }
        guard status == errSecItemNotFound else {
            return .failure(.readFailed(status))
        }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: keyTag.data(using: .utf8)!,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ],
        ]
        var err: Unmanaged<CFError>?
        guard let created = SecKeyCreateRandomKey(attrs as CFDictionary, &err) else {
            return .failure(.writeFailed(errSecParam))
        }
        return .success(created)
    }

    static func publicKeyBase64() -> String? {
        guard case .success(let priv) = loadOrCreatePrivateKeyResult(),
              let pub = SecKeyCopyPublicKey(priv),
              let data = SecKeyCopyExternalRepresentation(pub, nil) as Data? else { return nil }
        return data.base64EncodedString()
    }

    static func signChallenge(fp: String, deviceId: String, clientNonce: String, serverNonce: String) -> String? {
        guard case .success(let priv) = loadOrCreatePrivateKeyResult(),
              let msg = "SL-R2-AUTH|\(fp)|\(deviceId)|\(clientNonce)|\(serverNonce)".data(using: .utf8) else { return nil }
        var err: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(priv, .ecdsaSignatureMessageX962SHA256, msg as CFData, &err) as Data? else {
            return nil
        }
        return sig.base64EncodedString()
    }

    private static func readData(account: String) -> Result<Data?, KeychainError> {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound {
            return .success(nil)
        }
        guard status == errSecSuccess else {
            return .failure(.readFailed(status))
        }
        guard let data = out as? Data else {
            return .failure(.invalidData)
        }
        return .success(data)
    }

    private static func writeData(_ data: Data, account: String) -> Result<Void, KeychainError> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attrs: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if updateStatus == errSecSuccess {
            return .success(())
        }
        if updateStatus != errSecItemNotFound {
            return .failure(.writeFailed(updateStatus))
        }
        var addQuery = query
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        addQuery[kSecValueData as String] = data
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            return .failure(.writeFailed(addStatus))
        }
        return .success(())
    }

    @discardableResult
    private static func deleteData(account: String) -> Result<Void, KeychainError> {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(q as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            return .failure(.writeFailed(status))
        }
        return .success(())
    }
}

private struct RemoteInvite: Decodable {
    let v: Int
    let mode: String?
    let ep: String
    let fp: String
    let tok: String
    let code: String
    let exp: TimeInterval
    let host: String
}

private struct RemoteSlotDTO: Decodable, Sendable {
    let slot: String
    let name: String
    let online: Bool
    let manual_only: Bool?
    let active_output: Bool?
    let state: String?
    let text: String?
    let messages: [StudioMessage]?
    let collapse_when_offline: Bool?
}

private struct StudioMessage: Decodable, Equatable, Sendable {
    enum Role: String, Decodable, Sendable { case user, assistant, tool }
    let role: Role
    let text: String
}

private struct StudioBubble: Equatable {
    let text: String
    let sent: Bool
    var isTool = false

    var code: Bool { text.contains("```") }

    var folds: Bool {
        isTool || code || text.prefix(361).count > 360 ||
            text.split(separator: "\n", maxSplits: 6, omittingEmptySubsequences: false).count > 6
    }

    private static let controls: Set<String> = [
        "最小化", "最大化", "还原", "关闭", "返回", "前进", "菜单", "设置", "帮助", "更多", "搜索",
        "首页", "新对话", "新建对话", "开启新对话", "历史对话", "最近对话", "搜索对话", "智能体", "我的收藏",
        "展开侧边栏", "收起侧边栏", "登录", "退出登录", "个人中心", "账户", "账号", "我的账号", "切换账号",
        "新建聊天", "历史记录", "最近使用", "文件", "编辑", "查看", "收藏", "下载", "清空对话", "深度思考", "联网搜索",
        "发送", "停止生成", "复制", "复制代码", "重新生成", "重新回答", "朗读", "点赞", "点踩", "分享",
        "minimize", "maximize", "close", "settings", "new chat", "search", "copy", "send", "regenerate"
    ]

    static func chat(_ output: String, agent: String, sent: [String], structured: [StudioMessage]? = nil) -> [Self] {
        if let structured {
            // A confirmed phone draft may appear in UIA before a role label is available.
            var next = 0
            var cards: [Self] = []
            for message in structured {
                var mine = message.role == .user
                if message.role != .tool, mine || agent != "Codex", let index = sent[next...].firstIndex(of: message.text) {
                    next = index + 1
                    mine = true
                }
                guard !message.text.isEmpty else { continue }
                let tool = message.role == .tool || message.text.hasPrefix("工具输出") || message.text.hasPrefix("Tool output:")
                cards.append(Self(text: message.text, sent: mine, isTool: tool))
            }
            return cards + sent[next...].map { Self(text: $0, sent: true) }
        }
        func lines(_ text: String) -> [String] {
            text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
        }

        var messages: [Self] = []
        let drafts = sent.map(lines)
        var nextDraft = 0
        var paragraph: [String] = []
        func flush() {
            guard !paragraph.isEmpty else { return }
            messages.append(Self(text: paragraph.joined(separator: "\n"), sent: false))
            paragraph.removeAll(keepingCapacity: true)
        }

        let rows = lines(output)
        var index = 0
        while index < rows.count {
            let row = rows[index]
            index += 1
            let mine = row.hasPrefix("我：") || row.hasPrefix("我:")
            let text = mine ? String(row.dropFirst(2)).trimmingCharacters(in: .whitespaces) : row
            // UIA can echo a confirmed draft, including several lines, between two replies.
            if !text.isEmpty, let match = drafts[nextDraft...].firstIndex(where: { parts in
                return parts.first == text && rows[index...].starts(with: parts.dropFirst())
            }) {
                flush()
                messages += sent[nextDraft...match].map { Self(text: $0, sent: true) }
                index += drafts[match].count - 1
                nextDraft = match + 1
            } else if mine && !text.isEmpty {
                flush()
                messages.append(Self(text: text, sent: true))
            } else if row.isEmpty || row == agent || controls.contains(row.lowercased())
                        || (row.count <= 12 && (row.hasSuffix(" 按钮") || row.hasSuffix(" button")))
                        || ["账号：", "账号:", "账户：", "账户:", "当前账号：", "已登录为", "Account:"].contains(where: row.hasPrefix) {
                flush()
            } else if row.hasPrefix(agent + "：") || row.hasPrefix(agent + ":") {
                flush()
                let reply = row.dropFirst(agent.count + 1).trimmingCharacters(in: .whitespaces)
                if !reply.isEmpty { paragraph.append(reply) }
            } else {
                paragraph.append(row)
            }
        }
        flush()
        let unseen = sent[nextDraft...].map { Self(text: $0, sent: true) }
        return nextDraft == 0 ? unseen + messages : messages + unseen
    }
}

private struct StudioTranscript: View, Equatable {
    let agent: String
    let output: String
    let sent: [String]
    let messages: [StudioMessage]?

    var body: some View {
        let bubbles = StudioBubble.chat(output, agent: agent, sent: sent, structured: messages)
        ForEach(bubbles.indices, id: \.self) { index in
            StudioReplyCard(bubble: bubbles[index], agent: agent)
        }
    }
}

private struct StudioReplyCard: View {
    let bubble: StudioBubble
    let agent: String
    @State private var expanded = false

    private let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

    var body: some View {
        let compact: Bool = bubble.folds && !expanded
        let technical: Bool = bubble.code || bubble.isTool
        let title: String = bubble.sent ? "我" : (bubble.isTool ? "工具输出" : agent)
        let icon: String = bubble.sent ? "person.fill" : (technical ? "terminal" : "bubble.left")
        let textColor: Color = bubble.sent ? SLMistPalette.obsidianText : SLMistPalette.ink
        let metaColor: Color = bubble.sent ? SLMistPalette.obsidianText.opacity(0.68) : SLMistPalette.secondaryInk
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(metaColor)
            Text(verbatim: compact ? String(bubble.text.prefix(240)) : bubble.text)
                .font(technical ? .footnote.monospaced() : .body)
                .foregroundStyle(textColor)
                .lineLimit(compact ? 4 : nil)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
            if bubble.folds {
                Button {
                    expanded.toggle()
                } label: {
                    Label(expanded ? "收起" : (technical ? "展开输出" : "阅读全文"),
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(bubble.sent ? SLMistPalette.obsidianText.opacity(0.86) : SLMistPalette.secondaryInk)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 15).padding(.vertical, 11)
        .background { cardBackground }
        .padding(bubble.sent ? .leading : .trailing, 28)
        .frame(maxWidth: .infinity, alignment: bubble.sent ? .trailing : .leading)
    }

    @ViewBuilder
    private var cardBackground: some View {
        if bubble.sent {
            cardShape
                .fill(SLMistPalette.obsidian)
                .shadow(color: SLMistPalette.obsidian.opacity(0.14), radius: 8, y: 3)
        } else {
            cardShape
                .fill(SLMistPalette.insetFill)
        }
    }
}

fileprivate extension RemoteAgentSlot {
    func workState(_ dispatch: SLDispatch.Status?, stateOverride: String?) -> StudioAgentWorkState {
        guard online else { return .resting }
        switch dispatch {
        case .review, .uncertain, .pasted: return .waiting
        case .done where !activeOutput && stateOverride != "overworked": return .completed
        case .sending, .submitted: return activeOutput ? .streaming() : .thinking()
        default: break
        }
        switch stateOverride {
        case "overworked": return .overworked()
        case "streaming": return .streaming()
        case "thinking": return .thinking()
        case "resting": return .resting
        case "idle": return .idle
        default:
            if activeOutput { return .streaming() }
            if dispatch == .running { return .streaming() }
            return .idle
        }
    }
}

private struct FlexibleJSONString: Decodable, Sendable {
    let value: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            value = str
        } else if let intVal = try? container.decode(Int64.self) {
            value = String(intVal)
        } else if let dblVal = try? container.decode(Double.self) {
            value = String(Int64(dblVal))
        } else {
            value = ""
        }
    }
}

struct StudioStatusSnapshot: Equatable {
    let ticket: String
    let stage: String
    let activeAgent: StudioAgentID?
    var agents: [String: String] = [:]
    let rawAgent: String
    let alive: Bool
    let lastPoll: String
    let isDemo: Bool
    let ts: Double?

    static let offlineDemo = StudioStatusSnapshot(
        ticket: "DEMO-STUDIO",
        stage: "离线演示态（未连接实时哨兵）",
        activeAgent: .antigravity,
        rawAgent: "antigravity",
        alive: false,
        lastPoll: "离线演示",
        isDemo: true,
        ts: nil
    )

    static func parseAgentID(_ raw: String?) -> StudioAgentID? {
        guard let cleaned = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !cleaned.isEmpty else {
            return nil
        }
        switch cleaned {
        case "muse": return .muse
        case "antigravity", "反重力", "gemini", "agy": return .antigravity
        case "codex": return .codex
        case "dsh": return .dsh
        case "doubao", "豆包": return .doubao
        default: return StudioAgentID(rawValue: cleaned)
        }
    }

    var lastPollDisplay: String {
        let trimmed = lastPoll.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "暂无" }
        if let epoch = Double(trimmed), epoch > 1_000_000_000 {
            let seconds = epoch > 10_000_000_000 ? epoch / 1000.0 : epoch
            let fmt = DateFormatter()
            fmt.dateFormat = "HH:mm:ss"
            return fmt.string(from: Date(timeIntervalSince1970: seconds))
        }
        return trimmed
    }

    var activeAgentTitle: String {
        if let activeAgent { return activeAgent.title }
        return rawAgent.isEmpty ? "待命" : rawAgent
    }
}

private struct RemotePacket: Decodable, Sendable {
    static func decode(_ text: String) -> Self? {
        try? JSONDecoder().decode(Self.self, from: Data(text.utf8))
    }


    let text_only: Bool?
    let video: Bool?
    let capabilities: [String]?
    let req_id: String?
    let pasted: Bool?
    let type: String
    let ok: Bool?
    let state: String?
    let desktop_state: String?
    let sid: String?
    let ver: Int?
    let host: String?
    let code: String?
    let reason: String?
    let nonce: String?
    let host_fp: String?
    let trusted: Bool?
    let ts: Double?
    let slot: String?
    let name: String?
    let locked_slot: String?
    let manual_only: Bool?
    let control_enabled: Bool?
    let slots: [RemoteSlotDTO]?
    let text: String?
    let sha256: String?
    let utf8_bytes: Int?
    let char_count: Int?
    let preview: String?
    let truncated: Bool?
    let auto_enter_applied: Bool?
    let ticket: String?
    let stage: String?
    let agent: String?
    let agents: [String: String]?
    let alive: Bool?
    let last_poll: FlexibleJSONString?
    let demo: Bool?
}

/// Isolated 1Hz FPS & heartbeat RTT observable so telemetry updates never invalidate `RemoteView`, trackpad, or Studio trees.
@MainActor
final class RemoteTelemetry: ObservableObject {
    @Published fileprivate(set) var videoFPS = 0
    @Published fileprivate(set) var rttMs: Int?
}

@MainActor
final class RemoteClient: NSObject, ObservableObject {
    private static var cachedPendingSaveRecord: TrustedHostRecord?

    let telemetry = RemoteTelemetry()
    var videoFPS: Int { telemetry.videoFPS }
    var rttMs: Int? { telemetry.rttMs }

    @Published var studioAgent: StudioAgentID = .muse {
        didSet {
            if studioAgent != oldValue, case .viewOnly = stage { requestWindowList() }
        }
    }
    @Published private(set) var studioReady = false
    @Published private(set) var videoDecoder: SLVideoDecoder?
    @Published private(set) var videoJPEG: UIImage?
    @Published private(set) var videoSize = CGSize.zero
    private var lastVideoSequence: UInt32 = 0
    private var videoFrames = 0
    private var sampleStart = Date()
    @Published private(set) var wantsVideo = false
    @Published private(set) var smoothVideo = false
    private var videoQuality: String { smoothVideo ? "smooth" : "clear" }
    private var videoFrameLimit: Int {
        let screen = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.screen
        return (screen?.maximumFramesPerSecond ?? 60) >= 120 && !ProcessInfo.processInfo.isLowPowerModeEnabled ? 120 : 60
    }
    @Published private(set) var studioStatus: StudioStatusSnapshot?
    @Published private(set) var output: [StudioAgentID: String] = [:]
    @Published fileprivate var conversations: [StudioAgentID: [StudioMessage]] = [:]
    @Published fileprivate var history: [StudioAgentID: [StudioLine]] = [:]
    private var slotStates: [String: String] = [:]

    var effectiveStudioStatus: StudioStatusSnapshot {
        if case .viewOnly = stage, let status = studioStatus {
            return status
        }
        return .offlineDemo
    }

    var isStudioDemoMode: Bool {
        effectiveStudioStatus.isDemo
    }

    var studioDemoAgentStates: [StudioAgentID: StudioAgentWorkState] {
        let demo = StudioStatusSnapshot.offlineDemo
        var result: [StudioAgentID: StudioAgentWorkState] = [:]
        for id in StudioAgentID.allCases {
            result[id] = (id == demo.activeAgent) ? .thinking(summary: "演示在岗") : .resting
        }
        return result
    }

    var agentStates: [StudioAgentID: StudioAgentWorkState] {
        if let status = studioStatus {
            let active = status.activeAgent ?? (status.isDemo ? .antigravity : nil)
            let summary = status.isDemo
                ? "演示在岗"
                : (status.stage.isEmpty ? "在岗" : status.stage)
            var result: [StudioAgentID: StudioAgentWorkState] = [:]
            for id in StudioAgentID.allCases {
                if let dispatch = dispatchStatus[id.rawValue],
                   let slot = slots.first(where: { $0.slot == id.rawValue && $0.online }),
                   dispatch != .ready && dispatch != .rejected {
                    result[id] = slot.workState(dispatch, stateOverride: slotStates[id.rawValue])
                } else if !status.isDemo && !status.alive {
                    result[id] = .resting
                } else if let work = status.agents[id.rawValue] {
                    switch work.lowercased() {
                    case "": result[id] = .resting
                    case "idle": result[id] = .idle
                    case "thinking": result[id] = .thinking()
                    case "waiting", "awaiting_reply", "needs_input": result[id] = .waiting
                    case "done", "completed": result[id] = .completed
                    default: result[id] = .streaming(summary: work)
                    }
                } else if id == active {
                    result[id] = status.isDemo ? .thinking(summary: summary) : .streaming(summary: summary)
                } else {
                    result[id] = .resting
                }
            }
            return result
        }
        var result: [StudioAgentID: StudioAgentWorkState] = [:]
        for id in StudioAgentID.allCases where id != .muse {
            let slot = slots.first { $0.slot == id.rawValue }
            result[id] = slot?.workState(dispatchStatus[id.rawValue], stateOverride: slotStates[id.rawValue]) ?? .resting
        }
        let working = result.values.filter(\.isWorking).count
        result[.muse] = working > 0 ? .thinking(summary: "跟进 \(working) 项") : .idle
        return result
    }

    private func appendLine(_ text: String, slot: String, sent: Bool = false) {
        guard let id = StudioAgentID(rawValue: slot) else { return }
        let line = StudioLine(text: text, sent: sent)
        history[id, default: []].append(line)
        if history[id, default: []].count > 80 { history[id]?.removeFirst() }
    }

    @Published private(set) var stage: RemoteStage = .disconnected
    @Published private(set) var trustedHost: TrustedHostRecord?
    @Published private(set) var keychainError: String?
    @Published private(set) var pendingSaveRecord: TrustedHostRecord?
    @Published private(set) var diagnostic = RemoteDiagnostic()
    @Published private(set) var needsRepair = false
    @Published private(set) var slots: [RemoteAgentSlot] = RemoteAgentSlot.defaults
    @Published private(set) var lockedSlot: String = "full_screen"
    @Published private(set) var lockedManualOnly: Bool = false
    @Published private(set) var controlEnabled: Bool = false
    @Published private(set) var clipboardPayload: RemoteClipboardPayload?
    @Published private var drafts: [String: String] = [:]
    var commandDraft: String {
        get { drafts[lockedSlot] ?? "" }
        set { drafts[lockedSlot] = newValue }
    }

    func draftText(for slot: String) -> String {
        if let text = drafts[slot], !text.isEmpty { return text }
        return commandDraft
    }

    func writeDraftOnly(_ text: String, for slot: String) {
        commandDraft = text
        if slot != lockedSlot, StudioAgentID(rawValue: slot) != nil {
            drafts[slot] = text
        }
    }

    private enum PasteSource { case draft, phone, computer }
    private var identifiesPastes = false
    private var pendingPaste: (id: String, enter: Bool, slot: String, source: PasteSource, text: String, sourceText: String, digest: String, started: Date)?
    @Published private(set) var transitionBanner: String?
    @Published private(set) var actionFeedback: String?
    @Published private(set) var isSilentReconnecting: Bool = false
    @Published private(set) var activeRouteLabel: String = ""
    @Published private(set) var directProbeState: SLProbeState = .pending
    @Published private(set) var relayProbeState: SLProbeState = .pending
    @Published private(set) var authProbeState: SLProbeState = .pending
    @Published private(set) var directProbeHost: String = ""
    @Published private(set) var relayProbeHost: String = ""
    @Published private(set) var directPreviewMs: Int?
    @Published private(set) var relayPreviewMs: Int?
    @Published private(set) var isProbingHomeRoutes: Bool = false
    @Published private(set) var lastSessionSummary: SLSessionSummary?

    private var homePreviewProbes: [NWConnection] = []
    private var homePreviewTask: Task<Void, Never>?
    private var homePreviewGeneration: UInt64 = 0

    var pendingInitialSlot: String?
    var pendingPullClipboard: Bool = false

    private var bannerTask: Task<Void, Never>?
    private var feedbackTask: Task<Void, Never>?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var backgroundExpiryTask: Task<Void, Never>?
    @Published private(set) var inputPaused = false
    private var isInBackground = false
    private var suspendedInBackground = false
    @Published private var resumePingAt: Date?
    private var windowWaitStartedAt: Date?
    private var resumeTargetSlot: String?
    @Published private var selectingSlot: String?
    @Published private(set) var dispatchStatus: [String: SLDispatch.Status] = [:] {
        didSet {
            for (slot, status) in dispatchStatus where oldValue[slot] != status {
                appendLine(status.rawValue, slot: slot)
            }
        }
    }

    private var dispatches: [SLDispatch] {
        slots.compactMap { slot -> SLDispatch? in
            guard slot.slot != "full_screen", slot.activeOutput || dispatchStatus[slot.slot] != nil else { return nil }
            let status = dispatchStatus[slot.slot] ?? (slot.activeOutput ? .running : .ready)
            return SLDispatch(id: slot.slot, name: String(slot.name.prefix(12)), status: status)
        }.prefix(5).sorted { $0.status.needsAttention && !$1.status.needsAttention }
    }
    private var pendingFallbackEndpoints: [(url: URL, label: String)] = []
    private var activeFpBytes: Data?
    private var routeProbes: [NWConnection] = []

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var connectionGeneration: UInt64 = 0
    private var expectedSid: String?
    private var expectedVer: Int?
    private var expectedHost = ""
    private var expectedFpHex = ""
    private var pendingRecordEndpoint = ""
    private var activeCode = ""
    private var clientNonce = ""
    private var lastInboundAt = Date()
    private var connectStartedAt = Date()
    private var hasReceivedServerResponse = false
    private var sentProof = false
    private var hasTerminalError = false
    private var isPairingFlow = false
    private var heartbeatTask: Task<Void, Never>?
    private var initialBudgetTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?
    private var autoReconnectAttempts = 0
    private var autoReconnectTask: Task<Void, Never>?

    override init() {
        super.init()
        pendingSaveRecord = Self.cachedPendingSaveRecord
        reloadTrustedHost()
    }

    func reloadTrustedHost() {
        switch RemoteKeychain.loadHostResult() {
        case .success(let rec):
            trustedHost = rec
            keychainError = nil
        case .failure:
            keychainError = "无法读取本机已配对电脑记录，请重试读取（切勿重复扫码）。"
        }
    }

    func retrySaveTrustedHost() {
        guard let rec = pendingSaveRecord else { return }
        if case .success = RemoteKeychain.saveHost(rec) {
            trustedHost = rec
            pendingSaveRecord = nil
            Self.cachedPendingSaveRecord = nil
            keychainError = nil
            stage = .disconnected
        } else {
            keychainError = "信任记录写入仍未成功，请确认设备已解锁后重试。"
        }
    }

    func beginPairScan() {
        wantsVideo = false
        autoReconnectTask?.cancel()
        autoReconnectTask = nil
        autoReconnectAttempts = 0
        clearSession()
        drafts.removeAll()
        SLNotifications.clearReviews()
        pendingInitialSlot = nil
        pendingPullClipboard = false
        pendingFallbackEndpoints.removeAll()
        hasTerminalError = false
        needsRepair = false
        diagnostic = RemoteDiagnostic()
        stage = .scanning
    }

    func connectTrustedHost(silentResume: Bool = false, video: Bool = false) {
        guard let rec = pendingSaveRecord ?? trustedHost,
              let fpBytes = Data(hexString: rec.fp) else {
            isSilentReconnecting = false
            needsRepair = true
            recordTerminalError(domain: "SLRemote", code: "invalid_saved_host", reason: "已保存的电脑记录无效，请重新配对。")
            return
        }
        let candidates = Self.orderedCandidates(for: rec)
        guard !candidates.isEmpty else {
            isSilentReconnecting = false
            needsRepair = true
            recordTerminalError(domain: "SLRemote", code: "invalid_saved_host", reason: "已保存的电脑地址无效，请检查双地址设置或重新配对。")
            return
        }
        if !silentResume {
            wantsVideo = video
            smoothVideo = Self.resolveSmoothVideo(
                storedMode: UserDefaults.standard.string(forKey: "sl.videoQuality") ?? "auto",
                isRelay: false
            )
            autoReconnectTask?.cancel()
            autoReconnectTask = nil
            autoReconnectAttempts = 0
        }
        isPairingFlow = false
        needsRepair = false
        isSilentReconnecting = silentResume
        activeFpBytes = fpBytes
        clearSession(endLiveActivity: false, preserveStudio: silentResume)
        let directCandidate = candidates.first(where: { $0.label == "直连" })
        let relayCandidate = candidates.first(where: { $0.label == "ECS 中转" })
        directProbeHost = directCandidate?.url.host ?? ""
        relayProbeHost = relayCandidate?.url.host ?? ""
        directProbeState = directCandidate != nil ? .pending : .disabled
        relayProbeState = relayCandidate != nil ? .pending : .disabled
        authProbeState = .pending
        let generation = connectionGeneration
        let connect: @MainActor (Int) -> Void = { [weak self] index in
            guard let self, self.connectionGeneration == generation else { return }
            self.pendingFallbackEndpoints = candidates
            let route = self.pendingFallbackEndpoints.remove(at: index)
            self.activeRouteLabel = route.label
            self.smoothVideo = Self.resolveSmoothVideo(
                storedMode: UserDefaults.standard.string(forKey: "sl.videoQuality") ?? "auto",
                isRelay: route.label == "ECS 中转"
            )
            self.startConnection(url: route.url, host: rec.host, fpBytes: fpBytes, code: "已配对",
                                 pairToken: nil, preserveStudio: silentResume)
        }
        guard candidates.count > 1 else { connect(0); return }
        if silentResume, autoReconnectAttempts == 1, activeRouteLabel == "直连",
           let relay = candidates.firstIndex(where: { $0.label == "ECS 中转" }) {
            connect(relay)
            return
        }

        // Race TCP only. Exactly one pinned WSS connection may authenticate the paired device.
        stage = .connecting(host: rec.host)
        activeRouteLabel = "探测最快线路"
        for (index, route) in candidates.prefix(2).enumerated() {
            if route.label == "直连" { directProbeState = .probing }
            if route.label == "ECS 中转" { relayProbeState = .probing }
            guard let host = route.url.host else { continue }
            let probe = NWConnection(host: NWEndpoint.Host(host), port: 47831, using: .tcp)
            routeProbes.append(probe)
            let routeLabel = route.label
            probe.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    Task { @MainActor in
                        if let self, self.connectionGeneration == generation {
                            if routeLabel == "直连" { self.directProbeState = .connected }
                            if routeLabel == "ECS 中转" { self.relayProbeState = .connected }
                        }
                        // Give the preferred route a small tie-break advantage.
                        if index != 0 { try? await Task.sleep(for: .milliseconds(10)) }
                        connect(index)
                    }
                case .failed, .waiting:
                    Task { @MainActor in
                        guard let self, self.connectionGeneration == generation else { return }
                        if routeLabel == "直连", self.directProbeState == .probing { self.directProbeState = .failed }
                        if routeLabel == "ECS 中转", self.relayProbeState == .probing { self.relayProbeState = .failed }
                    }
                default:
                    break
                }
            }
            probe.start(queue: .main)
        }
        initialBudgetTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { connect(0) }
        }
    }

    func updateDualEndpoints(lanRaw: String, wanRaw: String) -> String? {
        guard var rec = trustedHost else { return "尚未配对电脑。" }
        let lanClean = lanRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanClean = wanRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        var newLan: String? = nil
        var newWan: String? = nil
        if !lanClean.isEmpty {
            guard let ep = Self.normalizeEndpointInput(lanClean) else {
                return "局域网地址无效（可填电脑的局域网 IP 或完整 wss://…:47831/ws）。"
            }
            newLan = ep
        }
        if !wanClean.isEmpty {
            guard let ep = Self.normalizeEndpointInput(wanClean) else {
                return "外网 ECS 地址无效（可填香港 ECS 公网 IP/域名或完整 wss://…:47831/ws）。"
            }
            newWan = ep
        }
        rec.lanEp = newLan
        rec.wanEp = newWan
        if case .failure = RemoteKeychain.saveHost(rec) {
            return "保存双地址到钥匙串失败，请确认设备已解锁后重试。"
        }
        trustedHost = rec
        probeHomeRouteLatencies()
        return nil
    }

    static func normalizeEndpointInput(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let rawURL = trimmed.contains("://") ? trimmed : "wss://" + trimmed
        guard var parts = URLComponents(string: rawURL),
              let scheme = parts.scheme?.lowercased(), ["wss", "https", "http"].contains(scheme),
              ["", "/", "/ws"].contains(parts.percentEncodedPath) else { return nil }
        parts.scheme = "wss"
        parts.port = parts.port ?? 47831
        parts.path = "/ws"
        guard let url = parts.url, isValidRemoteEndpoint(url) else { return nil }
        return url.absoluteString
    }

    static let defaultDirectEndpoint = "wss://100.91.5.8:47831/ws"
    static let defaultRelayEndpoint = "wss://47.76.35.239:47831/ws"

    static func pairingEndpoint(_ url: URL) -> URL {
        url.absoluteString == defaultDirectEndpoint ? URL(string: defaultRelayEndpoint)! : url
    }

    static func shouldPromoteRelay(_ previous: TrustedHostRecord?, connectedEndpoint: String) -> Bool {
        guard connectedEndpoint == defaultRelayEndpoint else { return false }
        guard let previous else { return true }
        return normalizeEndpointInput(previous.ep) == defaultDirectEndpoint &&
            (previous.lanEp == nil || normalizeEndpointInput(previous.lanEp!) == defaultDirectEndpoint) &&
            (previous.wanEp == nil || normalizeEndpointInput(previous.wanEp!) == defaultRelayEndpoint)
    }

    static func directEndpoint(for rec: TrustedHostRecord) -> String {
        rec.lanEp ?? (rec.ep == (rec.wanEp ?? defaultRelayEndpoint) ? defaultDirectEndpoint : rec.ep)
    }

    private static func orderedCandidates(for rec: TrustedHostRecord, preferDirect: Bool? = nil) -> [(url: URL, label: String)] {
        let direct = preferDirect ?? UserDefaults.standard.bool(forKey: "sl.preferDirect")
        let routes = [(directEndpoint(for: rec), "直连"), (rec.wanEp ?? defaultRelayEndpoint, "ECS 中转")]
        var seen = Set<String>()
        let ordered = (direct ? routes : Array(routes.reversed())) + [(rec.ep, "备用地址")]
        return ordered.compactMap { raw, label in
            guard let url = URL(string: raw), isValidRemoteEndpoint(url),
                  seen.insert(url.absoluteString.lowercased()).inserted else { return nil }
            return (url, label)
        }
    }

    private var isBackgroundKeepAliveEnabled: Bool {
        (UserDefaults.standard.object(forKey: "sl.bgKeepAlive") as? Bool) ?? true
    }

    static func resolveSmoothVideo(storedMode: String, isRelay: Bool) -> Bool {
        switch storedMode {
        case "smooth": return true
        case "hd", "clear": return false
        default: return isRelay || ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .inactive: break
        case .background:
            isInBackground = true
            if isSilentReconnecting {
                autoReconnectTask?.cancel()
                suspendedInBackground = true
                clearSession(endLiveActivity: false, preserveStudio: true)
                return
            }
            switch stage {
            case .scanning, .connecting, .waiting:
                cancelToDisconnected()
            case .viewOnly, .hostStatus, .requestingControl, .controllable:
                inputPaused = true
                rememberResumeWindow()
                if isBackgroundKeepAliveEnabled {
                    syncLiveActivity()
                    beginBackgroundKeepAliveTask()
                } else if task != nil {
                    suspendSocketForBackground()
                } else {
                    syncLiveActivity()
                }
            default:
                break
            }
        case .active:
            let wasBackground = isInBackground
            isInBackground = false
            endBackgroundKeepAliveTask()
            guard wasBackground || suspendedInBackground else { return }
            if suspendedInBackground {
                suspendedInBackground = false
                guard pendingSaveRecord != nil || trustedHost != nil, !needsRepair else { return }
                pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot
                connectTrustedHost(silentResume: true)
            } else if let ws = task, ws.state == .running {
                lastInboundAt = Date()
                resumePingAt = lastInboundAt
                if windowWaitStartedAt != nil { windowWaitStartedAt = lastInboundAt }
                sendJSON(["type": "ping", "ts": Int(lastInboundAt.timeIntervalSince1970 * 1000)])
            } else if task != nil, pendingSaveRecord != nil || trustedHost != nil, !needsRepair {
                pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot
                connectTrustedHost(silentResume: true)
            }
        @unknown default:
            break
        }
    }

    private func beginBackgroundKeepAliveTask() {
        endBackgroundKeepAliveTask()
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "SLRemoteKeepAlive") { [weak self] in
            DispatchQueue.main.async {
                self?.suspendSocketForBackground()
            }
        }
        backgroundExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(29))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isInBackground else { return }
                self.suspendSocketForBackground()
            }
        }
    }

    private func endBackgroundKeepAliveTask() {
        backgroundExpiryTask?.cancel()
        backgroundExpiryTask = nil
        if backgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskID)
            backgroundTaskID = .invalid
        }
    }

    private func rememberResumeWindow() {
        let target = pendingInitialSlot ?? selectingSlot ?? lockedSlot
        resumeTargetSlot = target == "full_screen" ? nil : target
    }

    private func suspendSocketForBackground() {
        guard isInBackground, !suspendedInBackground, task != nil else { return }
        endBackgroundKeepAliveTask()
        rememberResumeWindow()
        suspendedInBackground = true
        if let paste = pendingPaste {
            dispatchStatus[paste.slot] = .uncertain
            pendingPaste = nil
        }
        syncLiveActivity(suspended: true)
        clearSession(endLiveActivity: false, preserveStudio: true)
    }

    private var lastActivityUpdate = Date.distantPast

    private func syncLiveActivity(suspended: Bool = false) {
        let host = expectedHost.isEmpty ? (trustedHost?.host ?? "") : expectedHost
        guard !host.isEmpty else { return }
        let activeName = slotDisplayName(lockedSlot)
        lastActivityUpdate = Date()
        let rows = dispatches
        let completed = rows.first { $0.status == .done }
        let online = slots.filter(\.online).count
        if suspended {
            LiveActivityManager.shared.update(
                hostName: host,
                phase: .suspended,
                connectionState: "后台待机 · 轻点重连",
                agentName: activeName,
                taskProgress: 1.0,
                statusDetail: "已挂起",
                slotId: lockedSlot,
                onlineCount: online,
                completedSlotId: completed?.id,
                completedAgentName: completed?.name,
                dispatches: rows,
                isConnected: false,
                staleAfter: 900
            )
            return
        }
        guard case .viewOnly = stage else { return }
        let awaitingPicture = wantsVideo && windowWaitStartedAt != nil
        let phase: SLRemoteActivityPhase = awaitingPicture ? .connecting : (isInputReady ? .controlling : .viewing)
        let state = awaitingPicture ? "等待窗口画面" : (isInputReady ? "可控操作" : "只读查看中")
        LiveActivityManager.shared.update(
            hostName: host,
            phase: phase,
            connectionState: state,
            agentName: activeName,
            taskProgress: awaitingPicture ? 0.75 : 1,
            statusDetail: rttMs.map { "\($0)ms" } ?? "已连接",
            slotId: lockedSlot,
            onlineCount: online,
            completedSlotId: completed?.id,
            completedAgentName: completed?.name,
            dispatches: rows,
            isConnected: !awaitingPicture,
            staleAfter: 180
        )
    }

    func forgetTrustedHost() {
        switch RemoteKeychain.clearHost() {
        case .success:
            hasTerminalError = false
            diagnostic = RemoteDiagnostic()
            cancelToDisconnected()
            drafts.removeAll()
            SLNotifications.clearReviews()
            trustedHost = nil
            pendingSaveRecord = nil
            Self.cachedPendingSaveRecord = nil
            keychainError = nil
            needsRepair = false
        case .failure:
            keychainError = "清除本机信任记录失败，已保留原记录。"
        }
    }

    func reportFailure(_ reason: String, domain: String = "SLRemote", code: String = "client_error") {
        recordTerminalError(domain: domain, code: code, reason: reason)
    }

    func cancelToDisconnected() {
        sendStopAndClose(nextStage: .disconnected, announce: nil)
    }

    func disconnect(reason: String = "已主动断开连接") {
        sendStopAndClose(nextStage: .ended(reason: reason), announce: "已断开连接")
    }

    func handleScannedPayload(_ raw: String) {
        guard case .scanning = stage else { return }
        guard let json = raw.data(using: .utf8),
              let invite = try? JSONDecoder().decode(RemoteInvite.self, from: json),
              invite.v == 2,
              invite.mode == "pair",
              !invite.tok.isEmpty,
              let fpBytes = Data(hexString: invite.fp),
              let url = URL(string: invite.ep),
              Self.isValidRemoteEndpoint(url) else {
            reportFailure("配对二维码格式无效或版本不受支持。", domain: "SLPair", code: "invalid_qr")
            return
        }
        if Date().timeIntervalSince1970 > invite.exp {
            reportFailure("配对二维码已过期，请在电脑端重新开启配对。", domain: "SLPair", code: "expired")
            return
        }
        isPairingFlow = true
        needsRepair = false
        let hostName = invite.host.isEmpty ? (url.host ?? "Windows 电脑") : invite.host
        let endpoint = Self.pairingEndpoint(url)
        let isRelay = endpoint.absoluteString == Self.defaultRelayEndpoint
        activeRouteLabel = isRelay ? "ECS 中转" : "直连"
        directProbeHost = isRelay ? "" : (endpoint.host ?? "")
        relayProbeHost = isRelay ? (endpoint.host ?? "") : ""
        directProbeState = isRelay ? .disabled : .probing
        relayProbeState = isRelay ? .probing : .disabled
        authProbeState = .pending
        startConnection(url: endpoint, host: hostName, fpBytes: fpBytes, code: invite.code, pairToken: invite.tok)
    }

    private func startConnection(url: URL, host: String, fpBytes: Data, code: String, pairToken: String?, preserveStudio: Bool = false) {
        clearSession(endLiveActivity: false, preserveStudio: preserveStudio)
        connectionGeneration &+= 1
        let gen = connectionGeneration
        expectedHost = host
        expectedFpHex = fpBytes.pinHex
        pendingRecordEndpoint = url.absoluteString
        activeCode = code
        connectStartedAt = Date()
        lastInboundAt = connectStartedAt
        hasReceivedServerResponse = false
        sentProof = false
        hasTerminalError = false
        if activeRouteLabel == "直连" {
            if directProbeState != .connected { directProbeState = .probing }
            if directProbeHost.isEmpty { directProbeHost = url.host ?? "" }
        } else if activeRouteLabel == "ECS 中转" {
            if relayProbeState != .connected { relayProbeState = .probing }
            if relayProbeHost.isEmpty { relayProbeHost = url.host ?? "" }
        }
        authProbeState = .probing
        diagnostic = RemoteDiagnostic(
            target: "\(url.host ?? ""):\(url.port ?? 47831)",
            startedAt: connectStartedAt,
            elapsedMs: 0,
            stage: "TCP/TLS 握手中",
            errorDomain: "—",
            errorCode: "—"
        )
        stage = .connecting(host: host)
        LiveActivityManager.shared.update(hostName: host, phase: .connecting, connectionState: "连接中", taskProgress: 0.25, statusDetail: "安全握手中", isConnected: false, staleAfter: 60)

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 12
        let delegate = PinningDelegate(expectedFingerprint: fpBytes) { [weak self] actual in
            guard let self, self.connectionGeneration == gen else { return }
            self.rejectFingerprint(actual)
        }
        let urlSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        let ws = urlSession.webSocketTask(with: url)
        self.session = urlSession
        self.task = ws
        ws.resume()

        let devId: String
        switch RemoteKeychain.deviceIdResult() {
        case .success(let id):
            devId = id
        case .failure:
            reportFailure("无法读取或保存本机设备标识，请检查钥匙串状态后重试。", domain: "SLKeychain", code: "device_id_failed")
            return
        }

        let helloObj: [String: Any]
        if let tok = pairToken {
            guard let pub = RemoteKeychain.publicKeyBase64() else {
                reportFailure("无法生成本机设备密钥。", domain: "SLKeychain", code: "key_error")
                return
            }
            helloObj = [
                "type": "pair_hello",
                "v": 2,
                "token": tok,
                "device_id": devId,
                "device_name": UIDevice.current.name,
                "pubkey": pub,
                "text_only": true,
            ]
        } else {
            clientNonce = Self.randomNonce()
            helloObj = [
                "type": "auth_hello",
                "v": 2,
                "device_id": devId,
                "client_nonce": clientNonce,
                "text_only": !wantsVideo,
                "bin_frames": wantsVideo,
                "frame_ack": wantsVideo,
                "max_fps": videoFrameLimit,
                "relay": activeRouteLabel == "ECS 中转",
                "video_quality": videoQuality,
            ]
        }

        if let payload = try? JSONSerialization.data(withJSONObject: helloObj),
           let text = String(data: payload, encoding: .utf8) {
            ws.send(.string(text)) { [weak self] err in
                if let err {
                    Task { @MainActor in
                        guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                        let ns = err as NSError
                        self.recordTerminalError(
                            domain: ns.domain,
                            code: "\(ns.code)",
                            reason: ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut
                                ? "连接超时（\(self.diagnostic.target)），请确认电脑伴随服务和 ECS 中转在线。"
                                : "连接失败（\(ns.domain):\(ns.code)），请检查电脑端监听或证书身份。"
                        )
                    }
                }
            }
        }

        // A responsive TCP listener can still fail to forward the TLS handshake.
        let hasFallback = !isPairingFlow && !pendingFallbackEndpoints.isEmpty
        initialBudgetTask = Task { [weak self] in
            if hasFallback {
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled else { return }
                guard let self, self.connectionGeneration == gen, self.task === ws, !self.hasReceivedServerResponse else { return }
                self.recordTerminalError(domain: "SLTimeout", code: "route_timeout", reason: "握手超时，正在切换备用线路。")
            } else {
                try? await Task.sleep(for: .seconds(10.0))
                guard !Task.isCancelled else { return }
                guard let self, self.connectionGeneration == gen, self.task === ws, !self.hasReceivedServerResponse else { return }
                self.recordTerminalError(domain: "SLTimeout", code: "initial_10s", reason: "10 秒内未收到电脑端首个响应，请重试。")
            }
        }

        startReceiveLoop(ws, gen: gen)
    }

    private func startReceiveLoop(_ ws: URLSessionWebSocketTask, gen: UInt64) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await ws.receive()
                } catch {
                    guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                    if case .ended = self.stage { return }
                    if case .disconnected = self.stage { return }
                    let ns = error as NSError
                    self.recordTerminalError(domain: ns.domain, code: "\(ns.code)", reason: "连接已中断（\(ns.domain):\(ns.code)）。")
                    return
                }
                // Await large transcripts in wire order. Video never pays for a detached task.
                if case .string(let text) = message, text.utf8.count > 4096 {
                    let packet = await Task.detached(priority: .userInitiated) { RemotePacket.decode(text) }.value
                    guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                    if let packet { self.handleDecodedPacket(packet, ws: ws, gen: gen) }
                } else {
                    guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                    self.handleMessage(message, ws: ws, gen: gen)
                }
            }
        }
    }

    private func startHeartbeat(_ ws: URLSessionWebSocketTask, gen: UInt64) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { break }
                guard let self, self.connectionGeneration == gen, self.task === ws, self.hasReceivedServerResponse else { break }
                switch self.stage {
                case .connecting, .waiting, .hostStatus, .viewOnly:
                    let now = Date()
                    if self.wantsVideo { self.sampleVideoFPS(at: now) }
                    if let paste = self.pendingPaste, now.timeIntervalSince(paste.started) > 12 {
                        self.recordTerminalError(domain: "SLProtocol", code: "paste_timeout", reason: "未收到粘贴回执，请先核对电脑上的内容再重试。")
                        return
                    }
                    if !self.isInBackground && self.failIfWindowTimedOut(at: now) { return }
                    if self.wantsVideo, !self.isInBackground, case .viewOnly = self.stage,
                       now.timeIntervalSince(self.resumePingAt ?? self.lastInboundAt) > 4.5 {
                        self.recordTerminalError(domain: "SLHeartbeat", code: "video_link_timeout", reason: "远程画面连接超时，正在重新连接。")
                        return
                    }
                    if now.timeIntervalSince(self.resumePingAt ?? self.lastInboundAt) > 12.0 {
                        self.recordTerminalError(domain: "SLHeartbeat", code: "timeout_12s", reason: "与电脑端失去心跳，已安全断开。")
                        return
                    }
                default:
                    break
                }
                if ticks > 0, ticks % 8 == 0, case .viewOnly = self.stage, self.selectingSlot == nil {
                    self.requestWindowList()
                }
                if ticks % 6 == 0 {
                    let tsMs = Int(Date().timeIntervalSince1970 * 1000)
                    ws.send(.string("{\"type\":\"ping\",\"ts\":\(tsMs)}")) { [weak self] err in
                        if let err {
                            Task { @MainActor in
                                guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                                let ns = err as NSError
                                self.recordTerminalError(domain: ns.domain, code: "\(ns.code)", reason: "心跳发送失败，已断开。")
                            }
                        }
                    }
                }
                ticks += 1
            }
        }
    }

    private func sampleVideoFPS(at now: Date) {
        let elapsed = now.timeIntervalSince(sampleStart)
        guard elapsed >= 1 else { return }
        let fps = Int((Double(videoFrames) / elapsed).rounded())
        if fps != telemetry.videoFPS { telemetry.videoFPS = fps }
        videoFrames = 0
        sampleStart = now
    }

    private func acceptPicture(size: CGSize, sequence: UInt32) {
        if videoSize != size { videoSize = size }
        lastVideoSequence = sequence
        videoFrames += 1
        guard let start = windowWaitStartedAt else { return }
        diagnostic.elapsedMs = Int(Date().timeIntervalSince(start) * 1000)
        windowWaitStartedAt = nil
        autoReconnectAttempts = 0
        isSilentReconnecting = false
        diagnostic.stage = "远程画面已连接"
        syncLiveActivity()
    }

    private func acknowledgeFrame(_ sequence: UInt32) {
        sendJSON(["type": "frame_ack", "seq": sequence, "rtt_ms": rttMs ?? 0])
    }

    private func failIfWindowTimedOut(at now: Date) -> Bool {
        guard let start = windowWaitStartedAt, now.timeIntervalSince(start) > 12 else { return false }
        if selectingSlot != nil {
            recordTerminalError(domain: "SLProtocol", code: "selection_timeout", reason: "电脑未确认目标窗口，请重新连接。")
        } else if wantsVideo {
            recordTerminalError(domain: "SLTimeout", code: "video_timeout", reason: "未收到远程画面，请检查电脑端视频服务。")
        } else {
            recordTerminalError(domain: "SLProtocol", code: "studio_timeout", reason: "未收到工作室状态，请重新连接。")
        }
        return true
    }

    private func markValidProtocolResponse(_ ws: URLSessionWebSocketTask, gen: UInt64) {
        lastInboundAt = Date()
        if !hasReceivedServerResponse {
            hasReceivedServerResponse = true
            pendingFallbackEndpoints.removeAll()
            initialBudgetTask?.cancel()
            initialBudgetTask = nil
            startHeartbeat(ws, gen: gen)
        }
    }

    private func decodeSLF2(_ data: Data, sid: String) -> UIImage? {
        guard data.count > 24, data.starts(with: "SLF2".utf8), let version = expectedVer else { return nil }
        let start = data.startIndex
        func u16(_ offset: Int) -> Int {
            Int(data[start + offset]) << 8 | Int(data[start + offset + 1])
        }
        let sidLength = Int(data[start + 23])
        guard u16(5) == (version & 0xffff), data.count > 24 + sidLength,
              data.dropFirst(24).prefix(sidLength).elementsEqual(sid.utf8) else { return nil }
        let size = CGSize(width: u16(11), height: u16(13))
        let bounds = CGRect(origin: .zero, size: size)
        let rect = CGRect(x: u16(15), y: u16(17), width: u16(19), height: u16(21))
        guard size.width * size.height <= 16_777_216, !rect.isEmpty, bounds.contains(rect),
              let image = UIImage(data: data.dropFirst(24 + sidLength)), image.size == rect.size else { return nil }
        if data[start + 4] & 1 != 0 { return rect == bounds ? image : nil }

        // Native-resolution still tiles follow a scaled full frame.
        guard let base = videoJPEG else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            base.draw(in: bounds)
            image.draw(in: rect)
        }
    }

    private func handleMessage(_ message: URLSessionWebSocketTask.Message, ws: URLSessionWebSocketTask, gen: UInt64) {
        if case .data(let data) = message {
            guard wantsVideo, case .viewOnly = stage, !isInBackground, selectingSlot == nil,
                  resumePingAt == nil, let sid = expectedSid else { return }
            if let packet = SLVideoPacket(data, sid: sid) {
                let version = expectedVer
                if videoDecoder == nil {
                    videoDecoder = SLVideoDecoder { [weak self] decoder in
                        guard let self, self.videoDecoder === decoder, self.connectionGeneration == gen, self.expectedSid == sid,
                              self.expectedVer == version, self.selectingSlot == nil,
                              case .viewOnly = self.stage, !self.isInBackground else { return }
                        self.sendJSON(["type": "request_idr", "sid": sid])
                    }
                }
                if packet.isConfig {
                    videoDecoder?.handleAVCCConfig(packet.payload)
                    lastInboundAt = Date()
                    return
                }
                guard let decoder = videoDecoder else { return }
                let sequence = packet.sequence
                let size = packet.size
                decoder.enqueueAVCCFrame(packet.payload, ptsUs: packet.ptsUs, isIDR: packet.isIDR) { [weak self, weak decoder] accepted in
                    guard let self, let decoder, self.videoDecoder === decoder,
                          self.connectionGeneration == gen, self.expectedSid == sid,
                          self.expectedVer == version, self.selectingSlot == nil,
                          !self.isInBackground, self.resumePingAt == nil else { return }
                    self.acknowledgeFrame(sequence)
                    guard accepted else { return }
                    if self.videoJPEG != nil { self.videoJPEG = nil }
                    self.acceptPicture(size: size, sequence: sequence)
                }
            } else if let image = decodeSLF2(data, sid: sid) {
                if videoDecoder != nil { videoDecoder = nil }
                videoJPEG = image
                let sequence = data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 7, as: UInt32.self).bigEndian }
                acknowledgeFrame(sequence)
                if data[data.startIndex + 4] & 1 != 0 { acceptPicture(size: image.size, sequence: sequence) }
                else if videoSize != image.size { videoSize = image.size }
            } else {
                return
            }
            lastInboundAt = Date()
            return
        }
        guard case .string(let text) = message,
              let pkt = RemotePacket.decode(text) else { return }
        handleDecodedPacket(pkt, ws: ws, gen: gen)
    }

    private func handleDecodedPacket(_ pkt: RemotePacket, ws: URLSessionWebSocketTask, gen: UInt64) {

        switch pkt.type {
        case "challenge", "pair_pending", "welcome", "error", "stopped", "pong":
            break
        default:
            guard case .viewOnly = stage else { return }
            if let sid = pkt.sid, sid != expectedSid { return }
        }

        switch pkt.type {
        case "pong":
            guard hasReceivedServerResponse else { return }
            switch stage {
            case .waiting, .hostStatus, .viewOnly:
                let resuming = resumePingAt != nil
                if let probe = resumePingAt, pkt.ts != floor(probe.timeIntervalSince1970 * 1000) { return }
                markValidProtocolResponse(ws, gen: gen)
                if resuming {
                    resumePingAt = nil
                    // A healthy control socket can still be showing the last pre-suspend frame.
                    if wantsVideo, case .viewOnly = stage { windowWaitStartedAt = Date() }
                    showIslandDroplet("连接已恢复")
                    syncLiveActivity()
                }
                if resuming, let target = pendingInitialSlot, target != lockedSlot {
                    selectSlot(target)
                }
                if resuming {
                    if wantsVideo, selectingSlot == nil, let sid = expectedSid {
                        if let videoDecoder { videoDecoder.resetForForeground() }
                        else { sendJSON(["type": "request_idr", "sid": sid]) }
                    }
                    requestWindowList()
                }
                if let sentTs = pkt.ts, sentTs > 0, sentTs <= Date().timeIntervalSince1970 * 1000 {
                    let nowMs = Date().timeIntervalSince1970 * 1000
                    let nextRtt = max(1, Int(nowMs - sentTs))
                    if telemetry.rttMs != nextRtt { telemetry.rttMs = nextRtt }
                }
            default:
                return
            }

        case "pair_pending":
            guard isPairingFlow, case .connecting = stage else { return }
            markValidProtocolResponse(ws, gen: gen)
            let host = pkt.host ?? expectedHost
            let code = pkt.code ?? activeCode
            diagnostic.stage = "等待电脑批准"
            stage = .waiting(host: host, code: code)
            LiveActivityManager.shared.update(hostName: host, phase: .waiting, connectionState: "等待电脑批准", taskProgress: 0.5, statusDetail: "请在电脑确认", isConnected: false, staleAfter: 120)

        case "challenge":
            guard !isPairingFlow, !sentProof, case .connecting = stage,
                  let serverNonce = pkt.nonce, !serverNonce.isEmpty else { return }
            markValidProtocolResponse(ws, gen: gen)
            let actual = Data(hexString: pkt.host_fp ?? "")?.pinHex
            guard actual == expectedFpHex else {
                rejectFingerprint(actual ?? "无效")
                return
            }
            guard case .success(let devId) = RemoteKeychain.deviceIdResult(),
                  let sig = RemoteKeychain.signChallenge(
                    fp: expectedFpHex,
                    deviceId: devId,
                    clientNonce: clientNonce,
                    serverNonce: serverNonce
                  ) else {
                needsRepair = true
                recordTerminalError(domain: "SLKeychain", code: "sign_failed", reason: "设备签名失败，请重新配对。")
                return
            }
            diagnostic.stage = "设备签名验证中"
            if activeRouteLabel == "直连" { directProbeState = .connected }
            if activeRouteLabel == "ECS 中转" { relayProbeState = .connected }
            authProbeState = .probing
            let proof: [String: Any] = ["type": "auth_proof", "sig": sig]
            sentProof = true
            sendJSON(proof)

        case "welcome":
            let pktState = pkt.state ?? ""
            let validStageAndState: Bool = {
                if isPairingFlow {
                    if case .waiting = stage { return pktState == "view_only" }
                    return false
                } else {
                    switch stage {
                    case .connecting, .hostStatus:
                        guard sentProof else { return false }
                        return pktState == "view_only" || pktState == "status_only"
                    default:
                        return false
                    }
                }
            }()
            guard validStageAndState,
                  pkt.trusted == true,
                  let sid = pkt.sid, !sid.isEmpty,
                  let ver = pkt.ver, ver > 0 else {
                recordTerminalError(domain: "SLProtocol", code: "invalid_welcome", reason: "电脑端会话、状态或可信标志无效。")
                return
            }
            markValidProtocolResponse(ws, gen: gen)
            if activeRouteLabel == "直连" { directProbeState = .connected }
            if activeRouteLabel == "ECS 中转" { relayProbeState = .connected }
            authProbeState = .connected
            identifiesPastes = pkt.capabilities?.contains("paste_req_id") == true
            expectedSid = sid
            expectedVer = ver
            let host = pkt.host ?? expectedHost
            let code = pkt.code ?? activeCode
            studioReady = false

            let nowTs = Date().timeIntervalSince1970
            let previous = isPairingFlow ? nil : (pendingSaveRecord ?? trustedHost)
            let promoteRelay = Self.shouldPromoteRelay(previous, connectedEndpoint: pendingRecordEndpoint)
            let rec = TrustedHostRecord(
                host: host,
                ep: promoteRelay ? Self.defaultRelayEndpoint : (previous?.ep ?? pendingRecordEndpoint),
                lanEp: previous?.lanEp,
                wanEp: promoteRelay ? Self.defaultRelayEndpoint : previous?.wanEp,
                fp: expectedFpHex,
                pairedAt: previous?.pairedAt ?? nowTs,
                lastConnected: nowTs
            )
            if promoteRelay { UserDefaults.standard.set(false, forKey: "sl.preferDirect") }
            if case .failure = RemoteKeychain.saveHost(rec) {
                pendingSaveRecord = rec
                Self.cachedPendingSaveRecord = rec
                keychainError = "已批准连接，但写入本机钥匙串失败，可点击重试保存。"
            } else {
                trustedHost = rec
                pendingSaveRecord = nil
                Self.cachedPendingSaveRecord = nil
                keychainError = nil
            }

            if pkt.state == "status_only" {
                let dstate = pkt.desktop_state ?? "locked"
                let label = dstate == "awaiting_login" ? "已连接 · 等待 Windows 登录" : "已连接 · 电脑已锁定"
                isSilentReconnecting = false
                output.removeAll()
                conversations.removeAll()
                history.removeAll()
                controlEnabled = false
                clipboardPayload = nil
                diagnostic.stage = label
                diagnostic.elapsedMs = Int(Date().timeIntervalSince(connectStartedAt) * 1000)
                stage = .hostStatus(host: host, desktopState: dstate)
                let phase: SLRemoteActivityPhase = dstate == "awaiting_login" ? .awaitingLogin : .locked
                LiveActivityManager.shared.update(hostName: host, phase: phase, connectionState: label, taskProgress: 1.0, statusDetail: "零抓帧", isConnected: true, staleAfter: 300)
                UIAccessibility.post(notification: .announcement, argument: label)
            } else {
                guard pkt.text_only == true || wantsVideo else {
                    recordTerminalError(domain: "SLProtocol", code: "studio_required", reason: "请先更新电脑伴随端以支持纯文字工作室。")
                    return
                }
                if wantsVideo && pkt.text_only == true {
                    recordTerminalError(domain: "SLProtocol", code: "video_unavailable", reason: "电脑端只提供文字连接，请开启远程视频后重试。")
                    return
                }
                diagnostic.stage = wantsVideo ? "等待远程画面" : "同步工作室"
                windowWaitStartedAt = Date()
                controlEnabled = pkt.control_enabled ?? false
                updateWindow(slot: pkt.locked_slot ?? "full_screen", manualOnly: pkt.manual_only)
                stage = .viewOnly(host: host, code: code)
                if wantsVideo { sendJSON(["type": "request_idr", "sid": sid]) }
                requestWindowList()
                if let targetSlot = pendingInitialSlot, targetSlot != lockedSlot {
                    resumeTargetSlot = targetSlot
                    selectSlot(targetSlot)
                }
            }

        case "studio_status":
            markValidProtocolResponse(ws, gen: gen)
            let isDemo = pkt.demo == true
            let rawAgent = pkt.agent?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let parsedAgent = StudioStatusSnapshot.parseAgentID(rawAgent)
            let ticket = pkt.ticket?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let stageText = pkt.stage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            studioStatus = StudioStatusSnapshot(
                ticket: ticket.isEmpty ? (isDemo ? "DEMO-STUDIO" : "待命") : ticket,
                stage: stageText.isEmpty ? (isDemo ? "离线演示态" : "待命") : stageText,
                activeAgent: parsedAgent ?? (isDemo ? .antigravity : nil),
                agents: pkt.agents ?? [:],
                rawAgent: rawAgent,
                alive: pkt.alive ?? false,
                lastPoll: pkt.last_poll?.value ?? (isDemo ? "演示态" : ""),
                isDemo: isDemo,
                ts: pkt.ts
            )

        case "window_list":
            markValidProtocolResponse(ws, gen: gen)
            guard pkt.ok != false, let list = pkt.slots else {
                showActionFeedback("暂时无法获取电脑状态")
                return
            }
            let previousRows = dispatches
            let previousControl = controlEnabled
            var nextSlotStates: [String: String] = [:]
            let updated = list.compactMap { row -> RemoteAgentSlot? in
                guard let id = StudioAgentID(rawValue: row.slot), id != .muse, row.manual_only != true else { return nil }
                let previous = slots.first { $0.slot == row.slot }
                let active = row.online && (row.active_output == true || row.state == "streaming" || row.state == "overworked")
                if previous?.online != row.online {
                    appendLine(row.online ? "已上线" : "已离线", slot: row.slot)
                } else if active && previous?.activeOutput != true {
                    appendLine("窗口文字更新中", slot: row.slot)
                }
                if row.messages != nil || row.text != nil || !row.online {
                    if output[id] != row.text { output[id] = row.text }
                    if conversations[id] != row.messages { conversations[id] = row.messages }
                }
                if let st = row.state { nextSlotStates[row.slot] = st }
                return RemoteAgentSlot(slot: row.slot, name: row.name, online: row.online, manualOnly: false,
                                       activeOutput: active, collapseWhenOffline: row.collapse_when_offline ?? false,
                                       inTray: row.slot == "antigravity" && row.state == "background")
            }
            if slotStates != nextSlotStates { slotStates = nextSlotStates }
            if slots != updated { slots = updated }
            for slot in slots where slot.activeOutput {
                switch dispatchStatus[slot.slot] {
                case .review, .submitted: dispatchStatus[slot.slot] = .running
                default: break
                }
            }
            if let ce = pkt.control_enabled, ce != controlEnabled { controlEnabled = ce }
            updateWindowStatus(pkt)
            if !studioReady, case .viewOnly = stage {
                studioReady = true
                if !wantsVideo {
                    autoReconnectAttempts = 0
                    isSilentReconnecting = false
                    diagnostic.stage = "工作室已连接"
                    diagnostic.elapsedMs = Int(Date().timeIntervalSince(connectStartedAt) * 1000)
                }
                finishSelection()
                syncLiveActivity()
            } else if studioReady, previousRows != dispatches || previousControl != controlEnabled || Date().timeIntervalSince(lastActivityUpdate) > 90 {
                syncLiveActivity()
            }

        case "window_selected":
            markValidProtocolResponse(ws, gen: gen)
            guard let newSlot = selectingSlot else {
                recordTerminalError(domain: "SLProtocol", code: "window_changed", reason: "目标窗口已失效，请重新连接。")
                return
            }
            let confirmedSlot = pkt.slot ?? pkt.locked_slot
            if let confirmedSlot, confirmedSlot != newSlot { return }
            selectingSlot = nil
            if pkt.ok == true {
                guard confirmedSlot != nil, let ver = pkt.ver, ver > 0 else {
                    recordTerminalError(domain: "SLProtocol", code: "invalid_selection", reason: "无法确认目标窗口，请重新连接。")
                    return
                }
                expectedVer = ver
                if pkt.video == true { wantsVideo = true }
                let prevName = slotDisplayName(lockedSlot)
                let newName = pkt.name ?? slotDisplayName(newSlot)
                if wantsVideo && newSlot == lockedSlot { clearVideo() }
                updateWindow(slot: newSlot, manualOnly: pkt.manual_only)
                if wantsVideo { diagnostic.stage = "等待窗口画面" }
                syncLiveActivity()
                showIslandDroplet("\(prevName) → \(newName)")
                if let queued = pendingInitialSlot, queued != lockedSlot {
                    selectSlot(queued)
                } else {
                    finishSelection()
                }
            } else if pkt.slot == nil {
                recordTerminalError(domain: "SLProtocol", code: "select_failed", reason: Self.mapReason(pkt.reason ?? "select_failed"))
            } else {
                windowWaitStartedAt = nil
                pendingPullClipboard = false
                if pendingInitialSlot == newSlot { pendingInitialSlot = nil }
                if wantsVideo, let sid = expectedSid { sendJSON(["type": "request_idr", "sid": sid]) }
                showActionFeedback(Self.mapReason(pkt.reason ?? "select_failed"))
            }

        case "control_mode":
            markValidProtocolResponse(ws, gen: gen)
            if let ce = pkt.control_enabled { controlEnabled = ce }
            showActionFeedback(controlEnabled ? "电脑端已开启受控模式" : "电脑端已切回只读模式")
            updateWindowStatus(pkt)
            if studioReady { syncLiveActivity() }

        case "clipboard_sync":
            markValidProtocolResponse(ws, gen: gen)
            if pkt.ok == true, let text = pkt.text, let sha = pkt.sha256 {
                let bytes = pkt.utf8_bytes ?? Data(text.utf8).count
                let chars = pkt.char_count ?? text.count
                let preview = pkt.preview ?? String(text.prefix(48))
                clipboardPayload = RemoteClipboardPayload(text: text, sha256: sha, utf8Bytes: bytes, charCount: chars, preview: preview)
                showActionFeedback("已取回电脑剪贴板 \(chars) 字（SHA-256 就绪）")
            } else if let reason = pkt.reason {
                showActionFeedback(Self.mapReason(reason))
            }

        case "paste_ack":
            guard let paste = pendingPaste else { return }
            if identifiesPastes || pkt.req_id != nil {
                guard pkt.req_id == paste.id else { return }
            }
            if pkt.ok == true {
                guard pkt.pasted == true, pkt.slot == paste.slot, pkt.sha256?.lowercased() == paste.digest else { return }
            }
            pendingPaste = nil
            defer { syncLiveActivity() }
            markValidProtocolResponse(ws, gen: gen)
            if pkt.ok == true {
                if paste.source == .draft { appendLine(paste.text, slot: paste.slot, sent: true) }
                if paste.enter && pkt.auto_enter_applied != true {
                    dispatchStatus[paste.slot] = .uncertain
                    showActionFeedback("已粘贴，未回车。已保留草稿，请核对电脑，勿重复粘贴。")
                    return
                }
                dispatchStatus[paste.slot] = pkt.auto_enter_applied == true ? .submitted : .pasted
                switch paste.source {
                case .draft:
                    if drafts[paste.slot]?.utf8.elementsEqual(paste.sourceText.utf8) == true {
                        drafts[paste.slot] = nil
                    }
                case .computer:
                    if clipboardPayload?.text.utf8.elementsEqual(paste.sourceText.utf8) == true {
                        clipboardPayload = nil
                    }
                case .phone:
                    break
                }
                showActionFeedback("已粘贴到 \(slotDisplayName(paste.slot))" + (pkt.auto_enter_applied == true ? "并回车" : ""))
            } else {
                dispatchStatus[paste.slot] = .rejected
                showActionFeedback(Self.mapReason(pkt.reason ?? "paste_failed"))
            }

        case "pointer_ack":
            markValidProtocolResponse(ws, gen: gen)
            if pkt.ok != true, let reason = pkt.reason {
                showActionFeedback(Self.mapReason(reason))
            }

        case "agent_idle_done":
            markValidProtocolResponse(ws, gen: gen)
            if let doneSlot = pkt.slot, RemoteAgentSlot.defaults.contains(where: { $0.slot == doneSlot }) {
                let doneName = slotDisplayName(doneSlot)
                guard dispatchStatus[doneSlot] != .done, dispatchStatus[doneSlot] != .review, dispatchStatus[doneSlot] != .uncertain,
                      dispatchStatus[doneSlot] != .rejected, pendingPaste?.slot != doneSlot else { return }
                dispatchStatus[doneSlot] = .review
                if isInBackground { SLNotifications.notifyReview(slot: doneSlot, name: doneName) }
                showIslandDroplet("\(doneName) 输出暂停，待查看")
                syncLiveActivity()
                requestWindowList()
            }

        case "stopped":
            guard let reason = pkt.reason, !reason.isEmpty else { return }
            if reason == "revoked" { needsRepair = true }
            markValidProtocolResponse(ws, gen: gen)
            sendStopAndClose(nextStage: .ended(reason: Self.mapReason(reason)), announce: "已断开连接")

        case "error":
            guard let code = pkt.reason, !code.isEmpty else { return }
            markValidProtocolResponse(ws, gen: gen)
            if ["revoked", "revoked_or_unknown", "auth_failed", "replay_rejected"].contains(code) {
                needsRepair = true
            }
            recordTerminalError(domain: "SLHost", code: code, reason: Self.mapReason(code))

        default:
            break
        }
    }

    private func finishSelection() {
        guard studioReady, selectingSlot == nil else { return }
        if !wantsVideo { windowWaitStartedAt = nil }
        pendingInitialSlot = nil
        if pendingPullClipboard {
            pendingPullClipboard = false
            pullClipboardFromComputer()
        }
    }

    private func rejectFingerprint(_ actual: String) {
        needsRepair = true
        recordTerminalError(domain: "SLAuth", code: "host_mismatch",
                            reason: "电脑指纹不匹配，预期 \(expectedFpHex.prefix(8))，实际 \(actual.prefix(8))。请核对电脑后重新配对。")
    }

    private func recordTerminalError(domain: String, code: String, reason: String) {
        let transportFailure = domain == NSURLErrorDomain || domain == NSPOSIXErrorDomain || domain == "SLHeartbeat"
        if resumePingAt != nil, !isInBackground, transportFailure, !needsRepair,
           pendingSaveRecord != nil || trustedHost != nil {
            pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot
            connectTrustedHost(silentResume: true)
            return
        }
        let retryable = transportFailure || domain == "SLTimeout"
        if retryable,
           !hasReceivedServerResponse, !isPairingFlow, !needsRepair, !pendingFallbackEndpoints.isEmpty, let fpBytes = activeFpBytes {
            if activeRouteLabel == "直连" { directProbeState = .failed }
            if activeRouteLabel == "ECS 中转" { relayProbeState = .failed }
            let next = pendingFallbackEndpoints.removeFirst()
            activeRouteLabel = next.label
            smoothVideo = Self.resolveSmoothVideo(
                storedMode: UserDefaults.standard.string(forKey: "sl.videoQuality") ?? "auto",
                isRelay: next.label == "ECS 中转"
            )
            startConnection(
                url: next.url,
                host: expectedHost,
                fpBytes: fpBytes,
                code: activeCode,
                pairToken: nil,
                preserveStudio: isSilentReconnecting
            )
            return
        }
        if isInBackground && transportFailure && (pendingSaveRecord != nil || trustedHost != nil) && !needsRepair {
            suspendSocketForBackground()
            return
        }
        if hasReceivedServerResponse || isSilentReconnecting, !isInBackground, retryable, !isPairingFlow, !needsRepair,
           (pendingSaveRecord != nil || trustedHost != nil), autoReconnectAttempts < 2 {
            autoReconnectAttempts += 1
            let attempt = autoReconnectAttempts
            rememberResumeWindow()
            isSilentReconnecting = true
            clearSession(endLiveActivity: false, preserveStudio: true)
            pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot
            showIslandDroplet("网络波动，自动重连中（\(attempt)/2）")
            autoReconnectTask?.cancel()
            autoReconnectTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600 * attempt))
                guard !Task.isCancelled else { return }
                guard let self, !self.isInBackground else { return }
                self.connectTrustedHost(silentResume: true)
            }
            return
        }
        if hasTerminalError { return }
        autoReconnectTask?.cancel()
        autoReconnectTask = nil
        endBackgroundKeepAliveTask()
        hasTerminalError = true
        pendingFallbackEndpoints.removeAll()
        isSilentReconnecting = false
        diagnostic.errorDomain = domain
        diagnostic.errorCode = code
        diagnostic.elapsedMs = Int(Date().timeIntervalSince(connectStartedAt) * 1000)
        let finalReason = (domain == NSURLErrorDomain && code == "-1005")
            ? "连接中途断开（-1005），自动重连未恢复，请点重试或确认电脑伴随服务在线。"
            : reason
        let canRetrySameHost = trustedHost != nil && !needsRepair
        if canRetrySameHost, studioReady { rememberResumeWindow() }
        if canRetrySameHost { pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot }
        captureSessionSummary()
        clearSession(endLiveActivity: !canRetrySameHost)
        if canRetrySameHost {
            let host = expectedHost.isEmpty ? (trustedHost?.host ?? "Windows 电脑") : expectedHost
            LiveActivityManager.shared.update(hostName: host, phase: .connecting, connectionState: "连接中断，可重试", taskProgress: 0.2, statusDetail: "点击重试连接", slotId: pendingInitialSlot ?? "full_screen", retry: true, isConnected: false, staleAfter: 300)
        }
        stage = .failed(reason: finalReason)
        UIAccessibility.post(notification: .announcement, argument: finalReason)
    }

    private func captureSessionSummary() {
        let hostName = expectedHost.isEmpty ? (trustedHost?.host ?? "") : expectedHost
        let elapsed = studioReady ? max(1, Int(Date().timeIntervalSince(connectStartedAt))) : 0
        let targetName = wantsVideo ? slotDisplayName(lockedSlot) : studioAgent.title
        lastSessionSummary = SLSessionSummary(
            host: hostName,
            modeLabel: wantsVideo ? "远程屏幕" : "SL 工作室",
            routeLabel: activeRouteLabel,
            durationSeconds: elapsed,
            lastRttMs: rttMs,
            lastTargetName: targetName,
            endedAt: Date()
        )
    }

    private func sendStopAndClose(nextStage: RemoteStage, announce: String?) {
        if case .ended = nextStage {
            captureSessionSummary()
        }
        autoReconnectTask?.cancel()
        autoReconnectTask = nil
        autoReconnectAttempts = 0
        endBackgroundKeepAliveTask()
        pendingFallbackEndpoints.removeAll()
        isInBackground = false
        suspendedInBackground = false
        isSilentReconnecting = false
        resumeTargetSlot = nil
        pendingInitialSlot = nil
        pendingPullClipboard = false
        if let ws = task {
            ws.send(.string("{\"type\":\"stop\"}")) { _ in }
        }
        clearSession()
        hasTerminalError = false
        if case .disconnected = nextStage {
            diagnostic = RemoteDiagnostic()
        }
        stage = nextStage
        if let announce {
            UIAccessibility.post(notification: .announcement, argument: announce)
        }
    }

    func slotDisplayName(_ slot: String) -> String {
        if slot == "full_screen" { return "全屏" }
        return slots.first(where: { $0.slot == slot })?.name ?? slot
    }

    func requestWindowList() {
        sendJSON(["type": "window_list_req", "text_slot": studioAgent.rawValue])
    }

    private func updateWindowStatus(_ packet: RemotePacket) {
        if let slot = packet.locked_slot, slot != lockedSlot {
            if selectingSlot == nil {
                recordTerminalError(domain: "SLProtocol", code: "window_changed", reason: "目标窗口已变化，请重新连接。")
            }
            return
        }
        updateWindow(slot: lockedSlot, manualOnly: packet.manual_only)
    }

    private func clearVideo() {
        videoDecoder = nil
        videoJPEG = nil
        videoSize = .zero
        lastVideoSequence = 0
        videoFrames = 0
        if telemetry.videoFPS != 0 { telemetry.videoFPS = 0 }
        sampleStart = Date()
    }

    private func updateWindow(slot: String, manualOnly: Bool?) {
        if slot != lockedSlot {
            clearVideo()
            lockedSlot = slot
            lockedManualOnly = false
        }
        let manual = slot == "gemini" || (manualOnly ?? slots.first { $0.slot == slot }?.manualOnly ?? lockedManualOnly)
        if manual != lockedManualOnly { lockedManualOnly = manual }
    }

    func toggleVideoQuality() {
        guard wantsVideo, isViewReady, let sid = expectedSid else { return }
        smoothVideo.toggle()
        UserDefaults.standard.set(smoothVideo ? "smooth" : "hd", forKey: "sl.videoQuality")
        sendJSON(["type": "request_idr", "sid": sid, "video_quality": videoQuality])
    }

    func syncVideoQualityFromDefaults() {
        let stored = UserDefaults.standard.string(forKey: "sl.videoQuality") ?? "auto"
        let next = Self.resolveSmoothVideo(storedMode: stored, isRelay: activeRouteLabel == "ECS 中转")
        guard next != smoothVideo else { return }
        smoothVideo = next
        if wantsVideo, isViewReady, let sid = expectedSid {
            sendJSON(["type": "request_idr", "sid": sid, "video_quality": videoQuality])
        }
    }

    func selectSlot(_ slot: String, openVideo: Bool = false) {
        if !(wantsVideo && slot == "full_screen") {
            guard let id = StudioAgentID(rawValue: slot), id != .muse else { return }
        }
        guard case .viewOnly = stage, openVideo || slot != lockedSlot || slots.contains(where: { $0.slot == slot && $0.inTray }),
              selectingSlot == nil,
              studioReady || slot == pendingInitialSlot, !isInBackground, resumePingAt == nil else { return }
        selectingSlot = slot
        windowWaitStartedAt = Date()
        sendJSON(["type": "select_window", "slot": slot, "narrow": false,
                  "video": openVideo, "video_quality": videoQuality,
                  "frame_ack": true, "max_fps": videoFrameLimit, "relay": activeRouteLabel == "ECS 中转"])
    }

    func applyDeepLink(slot: String?, pullClipboard: Bool) {
        let clean = slot?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let target = (clean?.isEmpty == false) ? clean : nil
        if let target, target != "full_screen" {
            guard let id = StudioAgentID(rawValue: target), id != .muse else { return }
            studioAgent = id
        }
        if case .viewOnly = stage {
            if let target, target != "full_screen", target != lockedSlot || selectingSlot != nil {
                pendingPullClipboard = pullClipboard
                pendingInitialSlot = target
                resumeTargetSlot = target == "full_screen" ? nil : target
                selectSlot(target)
            } else if pullClipboard {
                if selectingSlot == nil, studioReady, !isInBackground, resumePingAt == nil {
                    pullClipboardFromComputer()
                } else {
                    pendingPullClipboard = true
                }
            }
            return
        }
        pendingInitialSlot = target == "full_screen" ? nil : target
        if let target {
            resumeTargetSlot = target == "full_screen" ? nil : target
        }
        pendingPullClipboard = pullClipboard
        guard target != nil, pendingSaveRecord == nil, trustedHost != nil, !needsRepair else { return }
        switch stage {
        case .disconnected, .failed, .ended: connectTrustedHost()
        default: break
        }
    }

    func pullClipboardFromComputer() {
        guard case .viewOnly = stage, studioReady, selectingSlot == nil,
              !isInBackground, resumePingAt == nil else {
            showActionFeedback("请等待工作室连接就绪")
            return
        }
        sendJSON(["type": "clipboard_pull"])
    }

    func clearComputerClipboard() {
        clipboardPayload = nil
    }

    var isSelectingWindow: Bool { selectingSlot != nil }
    var isResumingProbe: Bool { resumePingAt != nil }
    var isViewReady: Bool {
        guard case .viewOnly = stage, !isInBackground, resumePingAt == nil, selectingSlot == nil, studioReady else {
            return false
        }
        return true
    }
    var isInputReady: Bool { isViewReady && controlEnabled && !inputPaused }

    var canPoint: Bool {
        isInputReady && windowWaitStartedAt == nil && !lockedManualOnly && lockedSlot != "full_screen" && videoSize != .zero
    }

    func sendPointer(_ action: String, at point: CGPoint, wheel: Int = 0, key: String = "") {
        if lockedManualOnly {
            showActionFeedback(Self.mapReason(action == "key" && key == "enter" ? "manual_only_no_enter" : "manual_only_blocked"))
            return
        }
        guard canPoint, let ver = inputVersion() else { return }
        var payload: [String: Any] = [
            "type": "pointer_event",
            "action": action,
            "slot": lockedSlot,
            "ver": ver,
            "nx": point.x,
            "ny": point.y,
            "delta_y": wheel
        ]
        if !key.isEmpty { payload["key"] = key }
        sendJSON(payload)
    }

    func resumeInput() {
        guard isViewReady, controlEnabled else { return }
        inputPaused = false
        syncLiveActivity()
    }

    private func inputVersion() -> Int? {
        guard isViewReady else {
            showActionFeedback("请等待工作室连接就绪")
            return nil
        }
        guard controlEnabled else {
            showActionFeedback("当前为只读模式，请在电脑端点击「开启操控」")
            return nil
        }
        guard !inputPaused else {
            showActionFeedback("当前仅观看，请先点「恢复操控」")
            return nil
        }
        return expectedVer
    }

    func pasteComputerClipboard(prefix: String = "", autoEnter: Bool = false) {
        guard let clip = clipboardPayload else {
            showActionFeedback("尚未取回电脑剪贴板")
            return
        }
        let clipDigest = SHA256.hash(data: Data(clip.text.utf8)).map { String(format: "%02x", $0) }.joined()
        guard clipDigest == clip.sha256.lowercased() else {
            showActionFeedback("电脑剪贴板校验失败，已中止粘贴")
            return
        }
        let finalText = prefix.isEmpty ? clip.text : (prefix + clip.text)
        sendInstruction(finalText, source: .computer, autoEnter: autoEnter, sourceText: clip.text)
    }

    func pastePhoneClipboard(autoEnter: Bool = false) {
        guard let localText = UIPasteboard.general.string, !localText.isEmpty else {
            showActionFeedback("手机剪贴板为空")
            return
        }
        sendInstruction(localText, source: .phone, autoEnter: autoEnter)
    }

    func resolveDispatch(as status: SLDispatch.Status?) {
        dispatchStatus[lockedSlot] = status
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["sl.review.\(lockedSlot)"])
        syncLiveActivity()
    }

    var canSendDraft: Bool {
        isInputReady && !lockedManualOnly && pendingPaste == nil && dispatchStatus[lockedSlot] != .uncertain
            && commandDraft.contains(where: { !$0.isWhitespace })
    }

    func sendDraft() {
        guard canSendDraft else { return }
        sendInstruction(commandDraft, source: .draft, autoEnter: true)
    }

    private func sendInstruction(_ text: String, source: PasteSource, autoEnter: Bool, sourceText: String? = nil) {
        guard !lockedManualOnly, !text.isEmpty, let ver = inputVersion() else { return }
        guard dispatchStatus[lockedSlot] != .uncertain else {
            showActionFeedback("请先核对电脑上的输入，再决定是否重发。")
            return
        }
        guard pendingPaste == nil else {
            showActionFeedback("请等待上一条粘贴回执")
            return
        }
        let utf8Bytes = text.utf8.count
        guard utf8Bytes <= 2 * 1024 * 1024 else {
            showActionFeedback(Self.mapReason("payload_too_large"))
            return
        }
        let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        let id = UUID().uuidString
        let enter = autoEnter && !lockedManualOnly
        if sendJSON([
            "type": "paste_text",
            "req_id": id,
            "slot": lockedSlot,
            "ver": ver,
            "text": text,
            "sha256": digest,
            "utf8_bytes": utf8Bytes,
            "auto_enter": enter,
        ]) {
            pendingPaste = (id, enter, lockedSlot, source, text, sourceText ?? text, digest, Date())
            if !dispatchStatus.isEmpty && dispatchStatus.values.allSatisfy({ $0 == .done }) {
                dispatchStatus.removeAll()
            }
            dispatchStatus[lockedSlot] = .sending
            syncLiveActivity()
        }
    }

    @discardableResult
    private func sendJSON(_ obj: [String: Any]) -> Bool {
        guard let ws = task,
              let d = try? JSONSerialization.data(withJSONObject: obj),
              let s = String(data: d, encoding: .utf8) else { return false }
        ws.send(.string(s)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in
                guard let self, self.task === ws else { return }
                let ns = error as NSError
                self.recordTerminalError(domain: ns.domain, code: "\(ns.code)", reason: "发送失败，连接已断开。")
            }
        }
        return true
    }

    private func showIslandDroplet(_ text: String) {
        bannerTask?.cancel()
        transitionBanner = text
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(850))
            guard !Task.isCancelled else { return }
            self?.transitionBanner = nil
        }
    }

    func notifyUser(_ text: String) {
        showActionFeedback(text)
    }

    private func showActionFeedback(_ text: String) {
        feedbackTask?.cancel()
        actionFeedback = text
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.actionFeedback = nil
        }
    }

    func probeHomeRouteLatencies() {
        cancelHomePreviewProbes()
        guard let rec = trustedHost else {
            directPreviewMs = nil
            relayPreviewMs = nil
            return
        }
        let routes: [(raw: String, isDirect: Bool)] = [
            (Self.directEndpoint(for: rec), true),
            (rec.wanEp ?? Self.defaultRelayEndpoint, false)
        ]
        directPreviewMs = nil
        relayPreviewMs = nil
        isProbingHomeRoutes = true
        homePreviewGeneration &+= 1
        let gen = homePreviewGeneration

        for route in routes {
            guard let url = URL(string: route.raw), let host = url.host, !host.isEmpty else {
                if route.isDirect { directPreviewMs = -1 } else { relayPreviewMs = -1 }
                continue
            }
            let port: NWEndpoint.Port = url.port
                .flatMap(UInt16.init(exactly:))
                .flatMap(NWEndpoint.Port.init(rawValue:)) ?? 47831
            let probe = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
            let started = Date()
            homePreviewProbes.append(probe)
            let isDirect = route.isDirect
            probe.stateUpdateHandler = { [weak self, weak probe] state in
                switch state {
                case .ready:
                    let ms = max(1, Int(Date().timeIntervalSince(started) * 1000))
                    probe?.cancel()
                    Task { @MainActor in
                        guard let self, self.homePreviewGeneration == gen else { return }
                        if isDirect { self.directPreviewMs = ms } else { self.relayPreviewMs = ms }
                        if self.directPreviewMs != nil && self.relayPreviewMs != nil {
                            self.isProbingHomeRoutes = false
                        }
                    }
                case .failed, .waiting:
                    probe?.cancel()
                    Task { @MainActor in
                        guard let self, self.homePreviewGeneration == gen else { return }
                        if isDirect, self.directPreviewMs == nil { self.directPreviewMs = -1 }
                        if !isDirect, self.relayPreviewMs == nil { self.relayPreviewMs = -1 }
                        if self.directPreviewMs != nil && self.relayPreviewMs != nil {
                            self.isProbingHomeRoutes = false
                        }
                    }
                default:
                    break
                }
            }
            probe.start(queue: .main)
        }

        homePreviewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(2200))
            guard !Task.isCancelled, let self, self.homePreviewGeneration == gen else { return }
            self.homePreviewProbes.forEach { $0.cancel() }
            self.homePreviewProbes.removeAll()
            if self.directPreviewMs == nil { self.directPreviewMs = -1 }
            if self.relayPreviewMs == nil { self.relayPreviewMs = -1 }
            self.isProbingHomeRoutes = false
        }
    }

    func cancelHomePreviewProbes() {
        homePreviewGeneration &+= 1
        homePreviewTask?.cancel()
        homePreviewTask = nil
        homePreviewProbes.forEach { $0.cancel() }
        homePreviewProbes.removeAll()
        isProbingHomeRoutes = false
    }

    private func clearSession(endLiveActivity: Bool = true, preserveStudio: Bool = false) {
        cancelHomePreviewProbes()
        if endLiveActivity {
            LiveActivityManager.shared.endAll()
        }
        connectionGeneration &+= 1
        routeProbes.forEach { $0.cancel() }
        routeProbes.removeAll()
        initialBudgetTask?.cancel()
        initialBudgetTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        bannerTask?.cancel()
        bannerTask = nil
        feedbackTask?.cancel()
        feedbackTask = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        studioReady = false
        if telemetry.rttMs != nil { telemetry.rttMs = nil }
        selectingSlot = nil
        if let paste = pendingPaste { dispatchStatus[paste.slot] = .uncertain }
        pendingPaste = nil
        resumePingAt = nil
        windowWaitStartedAt = nil
        if !preserveStudio {
            inputPaused = false
            slots = RemoteAgentSlot.defaults
            lockedSlot = "full_screen"
            lockedManualOnly = false
            if endLiveActivity { dispatchStatus.removeAll() }
            output.removeAll()
            conversations.removeAll()
            history.removeAll()
            slotStates.removeAll()
            studioStatus = nil
        }
        controlEnabled = false
        clipboardPayload = nil
        transitionBanner = nil
        actionFeedback = nil
        clearVideo()
        expectedSid = nil
        expectedVer = nil
    }

    private static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
    }

    private static func mapReason(_ code: String) -> String {
        switch code {
        case "expired": return "配对二维码已过期，请在电脑端重新开启配对。"
        case "reused": return "该一次性配对码已使用，请在电脑端重新生成。"
        case "busy": return "已有另一台设备正在查看，已拒绝连接。"
        case "rejected": return "电脑端未批准本次配对。"
        case "already_paired": return "电脑端已配对其他手机，请先在电脑端撤销。"
        case "revoked_or_unknown": return "本机授权已被电脑端撤销或未登记，请重新配对。"
        case "auth_failed", "replay_rejected": return "设备签名校验未通过，请重新配对。"
        case "upgrade_not_allowed": return "不支持旧版临时邀请，请使用新版配对二维码。"
        case "stopped_by_host": return "电脑端已结束本次查看。"
        case "paused_by_host": return "电脑端已暂停远程，需在电脑端恢复。"
        case "revoked": return "电脑端已撤销此手机的访问权限。"
        case "screen_locked": return "电脑当前已锁屏或未登录桌面，无法查看。"
        case "display_changed", "capture_lost": return "电脑授权屏幕已变化或不可捕获。"
        case "manual_only_blocked": return "Gemini 纯手动模式：已硬拦截点击、粘贴与回车。"
        case "manual_only_no_enter": return "Gemini 纯手动模式：仅允许粘贴与点击，已拦截自动回车。"
        case "disallowed_key": return "电脑伴随端尚未放行该按键，请更新电脑端伴随服务。"
        case "focus_failed", "focus_mismatch": return "目标窗口未处于前台，已安全拦截操作。"
        case "window_occluded": return "目标窗口被其他窗口遮挡，已取消点击。"
        case "window_offline": return "该 Agent 窗口当前未运行。"
        case "payload_too_large": return "剪贴板原文超过 2 MB 上限（已保护不截断）。"
        case "sha256_mismatch": return "原文 SHA-256 校验不一致，已中止粘贴。"
        case "no_locked_window": return "请先选择一个窗口再粘贴。"
        case "changed": return "电脑输入框已有内容，请核对后手动处理。"
        case "slot_mismatch", "ver_mismatch": return "窗口状态已切换，请重试操作。"
        case "read_only": return "电脑端当前处于只读模式。"
        default: return "连接未完成（\(code)）。"
        }
    }

    private static func isValidRemoteEndpoint(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "wss",
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path(percentEncoded: true) == "/ws",
              url.port == 47831,
              let host = url.host, !host.isEmpty else { return false }
        let segs = host.split(separator: ".", omittingEmptySubsequences: false)
        if segs.count == 4, segs.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && $0.isNumber }) }) {
            var octets: [Int] = []
            octets.reserveCapacity(4)
            for seg in segs {
                guard let val = Int(seg), String(val) == seg, (0...255).contains(val) else { return false }
                octets.append(val)
            }
            // Allow Tailscale 100.64/10, RFC1918 LAN, or public IPv4 (for FRP); reject 0.x, loopback 127.x, multicast >=224.
            if octets[0] == 0 || octets[0] == 127 || octets[0] >= 224 { return false }
            return true
        }
        // Allow valid ASCII DNS hostname for FRP / custom domain (must contain a dot, pinned by leaf SHA-256).
        let lower = host.lowercased()
        guard lower.contains("."), lower.count <= 253, !lower.hasPrefix("."), !lower.hasSuffix(".") else { return false }
        let labels = lower.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.last?.contains(where: { $0.isLetter }) == true else { return false }
        return labels.allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
            label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }
}

#if DEBUG && targetEnvironment(simulator)
extension RemoteClient {
    static func checkRemoteProtocol() {
        let chat = StudioBubble.chat("新对话\r\n账号：测试\n我：检查\n草稿\n豆包：好\n复制\n复制\n反馈 按钮\n设置\n继续",
                                     agent: "豆包", sent: ["检查\n草稿"])
        precondition(chat == [StudioBubble(text: "检查\n草稿", sent: true), StudioBubble(text: "好", sent: false),
                              StudioBubble(text: "继续", sent: false)])
        precondition(StudioBubble.chat("搜索\n关闭", agent: "Codex", sent: ["收到"]) == [StudioBubble(text: "收到", sent: true)])
        let conversation = Data(#"[{"role":"user","text":"检查"},{"role":"assistant","text":"已完成"}]"#.utf8)
        let messages = try? JSONDecoder().decode([StudioMessage].self, from: conversation)
        precondition(StudioBubble.chat("8d\n设置", agent: "Codex", sent: ["检查", "继续"], structured: messages) ==
                     [StudioBubble(text: "检查", sent: true), StudioBubble(text: "已完成", sent: false),
                      StudioBubble(text: "继续", sent: true)])
        let code = "```swift\nlet x = 1\n\n" + String(repeating: "print(x)\n", count: 60) + "```"
        let tools = StudioBubble.chat("", agent: "Codex", sent: [], structured: [
            StudioMessage(role: .assistant, text: code), StudioMessage(role: .tool, text: "exit 0")
        ])
        precondition(tools.count == 2 && tools[0].text == code && tools.allSatisfy(\.folds) && tools[1].isTool)
        precondition(!chat[0].folds)
        let slv1 = Data([0x53, 0x4C, 0x56, 0x31, 1, 2, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0x0F, 0x42, 0x40,
                         7, 0x80, 4, 0x38, 0, 2, 1, 0, 0x73, 0x31, 0, 0, 0, 1, 0x65])
        let idr = SLVideoPacket(slv1, sid: "s1")
        precondition(idr?.isIDR == true && idr?.isConfig == false && idr?.ptsUs == 1_000_000)
        precondition(idr?.sequence == 7 && idr?.size == CGSize(width: 1920, height: 1080))
        precondition(idr?.payload == Data([0, 0, 0, 1, 0x65]))
        var config = slv1
        config[5] = 1
        precondition(SLVideoPacket(config, sid: "s1")?.isConfig == true)
        precondition(SLVideoPacket(slv1, sid: "s2") == nil && SLVideoPacket(slv1.prefix(28), sid: "s1") == nil)
        let lan = "wss://192.0.2.10:47831/ws"
        let wan = "wss://edge.example.com:47831/ws"
        let primary = "wss://198.51.100.2:47831/ws"
        precondition(normalizeEndpointInput(" 192.0.2.10 ") == lan)
        precondition(normalizeEndpointInput("wss://edge.example.com/ws") == wan)
        for bad in ["127.0.0.1", "127.1", "0.0.0.0", "224.1.2.3", "bad..example", "user@edge.example.com",
                    "wss://edge.example.com:443/ws", wan + "?test=1", wan + "#fragment", wan + "/ws"] {
            precondition(normalizeEndpointInput(bad) == nil, bad)
        }
        var host = TrustedHostRecord(host: "test", ep: primary, lanEp: lan, wanEp: wan, fp: "", pairedAt: 1)
        precondition(orderedCandidates(for: host, preferDirect: true).map { $0.url.absoluteString } == [lan, wan, primary])
        precondition(orderedCandidates(for: host, preferDirect: false).map { $0.url.absoluteString } == [wan, lan, primary])
        let pin = String(repeating: "ab", count: 32)
        precondition(Data(hexString: " SHA256: " + String(repeating: "AB: ", count: 32))?.pinHex == pin)
        precondition(Data(hexString: "sha256:") == nil && Data(hexString: pin + "zz") == nil)
        let oldHost = TrustedHostRecord(host: "test", ep: defaultDirectEndpoint, fp: "", pairedAt: 1)
        precondition(orderedCandidates(for: oldHost, preferDirect: true).map { $0.url.absoluteString } == [defaultDirectEndpoint, defaultRelayEndpoint])
        precondition(pairingEndpoint(URL(string: defaultDirectEndpoint)!).absoluteString == defaultRelayEndpoint)
        precondition(pairingEndpoint(URL(string: wan)!).absoluteString == wan)
        precondition(shouldPromoteRelay(nil, connectedEndpoint: defaultRelayEndpoint))
        precondition(shouldPromoteRelay(oldHost, connectedEndpoint: defaultRelayEndpoint))
        precondition(!shouldPromoteRelay(oldHost, connectedEndpoint: defaultDirectEndpoint))
        var customHost = oldHost
        customHost.wanEp = wan
        precondition(!shouldPromoteRelay(customHost, connectedEndpoint: defaultRelayEndpoint))
        customHost.wanEp = nil
        customHost.lanEp = lan
        precondition(!shouldPromoteRelay(customHost, connectedEndpoint: defaultRelayEndpoint))
        precondition(orderedCandidates(for: customHost, preferDirect: true).first?.url.absoluteString == lan)
        let migratedHost = TrustedHostRecord(host: "test", ep: defaultRelayEndpoint, wanEp: defaultRelayEndpoint, fp: "", pairedAt: 1)
        precondition(orderedCandidates(for: migratedHost, preferDirect: false).first?.url.absoluteString == defaultRelayEndpoint)
        host.lanEp = primary
        precondition(orderedCandidates(for: host, preferDirect: true).map { $0.url.absoluteString } == [primary, wan])
        for skin in StudioCharacterSkin.defaultSkins.values {
            for pose in ["idle", "walk_l", "walk_r", skin.actionFrameSuffix, "messy"] {
                precondition(UIImage(named: "\(skin.skinID)_\(pose)") != nil)
            }
        }
        precondition(UIImage(named: "studio_bg") != nil)
        let client = RemoteClient()
        let ws = URLSession.shared.webSocketTask(with: URL(string: primary)!)
        let video = RemoteClient()
        video.pendingSaveRecord = oldHost
        video.wantsVideo = true
        video.stage = .viewOnly(host: "test", code: "")
        video.expectedSid = "s1"
        video.expectedVer = 7
        video.hasReceivedServerResponse = true
        video.windowWaitStartedAt = Date()
        video.handleMessage(.string(#"{"type":"window_list","slots":[{"slot":"antigravity","name":"反重力","online":true,"state":"background"}]}"#), ws: ws, gen: 0)
        precondition(video.slots.first?.onlineStatus == "后台运行")
        precondition(video.windowWaitStartedAt != nil && video.videoDecoder == nil)
        video.handleMessage(.data(config), ws: ws, gen: 0)
        precondition(video.windowWaitStartedAt != nil)
        video.handleMessage(.data(slv1), ws: ws, gen: 0)
        // A truncated parameter set and IDR cannot complete a window change.
        precondition(video.videoSize == .zero && video.lastVideoSequence == 0 && !video.canPoint)
        precondition(video.videoDecoder != nil && video.windowWaitStartedAt != nil)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 4, height: 4)
        var jpeg = Data([83, 76, 70, 50, 1, 0, 7, 0, 0, 0, 1, 0, 4, 0, 4, 0, 0, 0, 0, 0, 4, 0, 4, 2, 115, 49])
        jpeg.append(UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 1) { _ in })
        video.windowWaitStartedAt = Date()
        precondition(video.decodeSLF2(jpeg, sid: "s2") == nil)
        video.handleMessage(.data(jpeg), ws: ws, gen: 0)
        precondition(video.videoJPEG?.size == size && video.videoDecoder == nil && video.windowWaitStartedAt == nil)
        video.sampleVideoFPS(at: video.sampleStart.addingTimeInterval(1))
        precondition(video.videoFPS == 1)
        video.sampleVideoFPS(at: video.sampleStart.addingTimeInterval(1))
        precondition(video.videoFPS == 0)
        video.controlEnabled = true
        video.lockedSlot = "codex"
        video.resumePingAt = Date(timeIntervalSince1970: 2)
        video.handleMessage(.string(#"{"type":"pong","ts":2000}"#), ws: ws, gen: 0)
        video.resumeInput()
        precondition(video.windowWaitStartedAt != nil && !video.canPoint)
        video.handleMessage(.data(jpeg), ws: ws, gen: 0)
        precondition(video.windowWaitStartedAt == nil && video.canPoint)
        video.recordTerminalError(domain: "SLHeartbeat", code: "timeout_12s", reason: "lost")
        precondition(video.isSilentReconnecting && video.autoReconnectAttempts == 1 && video.wantsVideo)
        video.hasReceivedServerResponse = false
        video.recordTerminalError(domain: "SLTimeout", code: "initial_10s", reason: "lost")
        precondition(video.autoReconnectAttempts == 2 && video.wantsVideo)
        video.cancelToDisconnected()
        precondition(!video.isSilentReconnecting && video.autoReconnectTask == nil)
        client.stage = .connecting(host: "test")
        client.handleMessage(.string(#"{"type":"control_mode","control_enabled":true}"#), ws: ws, gen: 0)
        precondition(!client.controlEnabled && !client.hasReceivedServerResponse)
        client.handleMessage(.string(#"{"type":"welcome","trusted":true,"sid":"test","ver":1,"state":"view_only"}"#), ws: ws, gen: 0)
        precondition(client.diagnostic.errorCode == "invalid_welcome")
        client.hasTerminalError = false
        client.stage = .viewOnly(host: "test", code: "")
        client.expectedVer = 7
        client.controlEnabled = true
        client.studioReady = true
        precondition(client.inputVersion() == 7)
        client.hasReceivedServerResponse = true
        client.resumePingAt = Date(timeIntervalSince1970: 2)
        let beforeProbe = client.lastInboundAt
        client.handleMessage(.string(#"{"type":"pong","ts":1}"#), ws: ws, gen: 0)
        precondition(client.inputVersion() == nil && !client.isInputReady)
        client.handleMessage(.string(#"{"type":"pong"}"#), ws: ws, gen: 0)
        precondition(client.inputVersion() == nil && !client.isInputReady)
        client.handleMessage(.string(#"{"type":"pong","ts":2001}"#), ws: ws, gen: 0)
        precondition(client.inputVersion() == nil && !client.isInputReady && client.lastInboundAt == beforeProbe)
        client.handleMessage(.string(#"{"type":"pong","ts":2000}"#), ws: ws, gen: 0)
        precondition(client.inputVersion() == 7 && client.isInputReady)
        client.handleScenePhaseChange(.background)
        client.handleScenePhaseChange(.active)
        precondition(client.inputPaused && client.inputVersion() == nil && !client.isInputReady)
        client.resumeInput()
        precondition(client.isInputReady && client.inputVersion() == 7)
        client.suspendSocketForBackground()
        precondition(!client.suspendedInBackground)
        client.task = ws
        client.commandDraft = "   "
        precondition(!client.canSendDraft)
        client.commandDraft = "one"
        precondition(client.canSendDraft)
        client.sendDraft()
        precondition(client.pendingPaste != nil && client.commandDraft == "one")
        client.handleMessage(.string(#"{"type":"paste_ack","ok":true,"sha256":"wrong"}"#), ws: ws, gen: 0)
        precondition(client.pendingPaste != nil && client.commandDraft == "one")
        client.handleMessage(.string(#"{"type":"paste_ack","ok":false,"reason":"focus_mismatch"}"#), ws: ws, gen: 0)
        precondition(client.pendingPaste == nil && client.commandDraft == "one")
        precondition(client.dispatchStatus["full_screen"] == .rejected)
        client.identifiesPastes = true
        func receipt(_ id: String, _ digest: String, entered: Bool) -> URLSessionWebSocketTask.Message {
            .string(#"{"type":"paste_ack","ok":true,"req_id":"\#(id)","slot":"full_screen","pasted":true,"sha256":"\#(digest)","auto_enter_applied":\#(entered)}"#)
        }
        client.sendDraft()
        let first = client.pendingPaste!
        client.handleMessage(receipt(first.id, first.digest, entered: false), ws: ws, gen: 0)
        precondition(client.pendingPaste == nil && client.commandDraft == "one")
        precondition(client.dispatchStatus["full_screen"] == .uncertain)
        client.sendDraft()
        precondition(client.pendingPaste == nil && client.commandDraft == "one")
        client.resolveDispatch(as: nil)
        client.sendDraft()
        let retry = client.pendingPaste!
        precondition(client.dispatchStatus["full_screen"] == .sending)
        client.handleMessage(receipt(first.id, first.digest, entered: true), ws: ws, gen: 0)
        client.handleMessage(.string(#"{"type":"paste_ack","ok":true}"#), ws: ws, gen: 0)
        precondition(client.pendingPaste?.id == retry.id && client.commandDraft == "one")
        client.commandDraft = "two"
        client.sendDraft()
        client.handleMessage(receipt(retry.id, retry.digest, entered: true), ws: ws, gen: 0)
        precondition(client.pendingPaste == nil && client.commandDraft == "two")
        precondition(client.dispatchStatus["full_screen"] == .submitted)
        client.sendDraft()
        let last = client.pendingPaste!
        let pasted = receipt(last.id, last.digest, entered: true)
        client.selectSlot("gemini")
        precondition(client.selectingSlot == nil)
        client.selectSlot("codex")
        client.rememberResumeWindow()
        precondition(client.resumeTargetSlot == "codex")
        client.handleMessage(.string(#"{"type":"window_selected","slot":"dsh","ok":true,"ver":8}"#), ws: ws, gen: 0)
        precondition(client.selectingSlot == "codex" && client.inputVersion() == nil)
        client.handleMessage(.string(#"{"type":"window_selected","slot":"codex","ok":true,"ver":9}"#), ws: ws, gen: 0)
        precondition(client.inputVersion() == 9 && client.commandDraft.isEmpty)
        client.commandDraft = "codex draft"
        client.handleMessage(pasted, ws: ws, gen: 0)
        precondition(client.commandDraft == "codex draft" && client.drafts["full_screen"] == nil)
        precondition(!client.failIfWindowTimedOut(at: Date().addingTimeInterval(13)))
        client.pendingPullClipboard = true
        client.pendingInitialSlot = "gemini"
        client.cancelToDisconnected()
        precondition(client.pendingInitialSlot == nil && !client.pendingPullClipboard && !client.controlEnabled)
        // #07: Already-open remote deep link, separated pull vs paste, prefix SHA-256 recomputation
        client.stage = .viewOnly(host: "test", code: "")
        client.task = ws
        client.expectedVer = 11
        client.controlEnabled = true
        client.studioReady = true
        client.lockedSlot = "full_screen"
        client.pullClipboardFromComputer()
        precondition(client.pendingPaste == nil)
        client.identifiesPastes = false
        let rawClip = "标记A"
        let rawSha = SHA256.hash(data: Data(rawClip.utf8)).map { String(format: "%02x", $0) }.joined()
        client.handleMessage(.string(#"{"type":"clipboard_sync","ok":true,"text":"\#(rawClip)","sha256":"\#(rawSha)"}"#), ws: ws, gen: 0)
        precondition(client.clipboardPayload?.text == rawClip)
        let prefixed = "前置：" + rawClip
        let prefixedSha = SHA256.hash(data: Data(prefixed.utf8)).map { String(format: "%02x", $0) }.joined()
        client.pasteComputerClipboard(prefix: "前置：", autoEnter: false)
        precondition(client.pendingPaste?.digest == prefixedSha && client.pendingPaste?.text == prefixed)
        client.handleMessage(.string(#"{"type":"paste_ack","ok":true,"sha256":"\#(rawSha)"}"#), ws: ws, gen: 0)
        precondition(client.pendingPaste != nil && client.clipboardPayload != nil)
        client.handleMessage(.string(#"{"type":"paste_ack","ok":true,"slot":"full_screen","pasted":true,"sha256":"\#(prefixedSha)"}"#), ws: ws, gen: 0)
        precondition(client.pendingPaste == nil && client.clipboardPayload == nil)
        client.studioReady = false
        client.applyDeepLink(slot: "dsh", pullClipboard: true)
        precondition(client.selectingSlot == "dsh" && client.pendingPullClipboard)
        client.studioReady = true
        client.handleMessage(.string(#"{"type":"window_selected","slot":"dsh","ok":false,"reason":"window_not_found"}"#), ws: ws, gen: 0)
        precondition(client.selectingSlot == nil && !client.pendingPullClipboard && client.pendingPaste == nil)
        // #13: Separate current slot vs completed slot and widget snapshot freshness
        client.stage = .viewOnly(host: "test", code: "")
        client.expectedHost = "test"
        client.lockedSlot = "antigravity"
        client.studioReady = true
        client.handleMessage(.string(#"{"type":"agent_idle_done","slot":"dsh"}"#), ws: ws, gen: 0)
        precondition(client.lockedSlot == "antigravity" && client.dispatchStatus["dsh"] == .review)
        let now = Date()
        client.handleMessage(.string(#"{"type":"agent_idle_done","slot":"gemini"}"#), ws: ws, gen: 0)
        precondition(Set(client.dispatches.filter { $0.status == .review }.map(\.id)) == ["gemini", "dsh"])
        let activity = SLActivityAttributes.ContentState(
            phase: .viewing, connectionState: "test", agentName: "test", taskProgress: 1,
            statusDetail: "", slotId: client.lockedSlot, dispatches: client.dispatches)
        precondition(activity.attention.count == 2 && activity.destination != client.lockedSlot)
        precondition(SLRemoteDeepLink.parse(SLRemoteDeepLink.url(slot: activity.destination))?.slot == activity.destination)
        client.applyDeepLink(slot: client.lockedSlot, pullClipboard: false)
        precondition(client.dispatches.filter { $0.status == .review }.count == 2)
        client.lockedSlot = "dsh"
        client.applyDeepLink(slot: "dsh", pullClipboard: false)
        precondition(client.dispatchStatus["dsh"] == .review)
        client.resolveDispatch(as: .done)
        precondition(client.dispatches.contains { $0.id == "dsh" && $0.status == .done })
        precondition(client.dispatchStatus["gemini"] == .review)
        client.lockedSlot = "antigravity"
        let freshSnap = SLWidgetSnapshot(hostName: "test", activeAgent: "反重力", activeSlot: "antigravity", statusDetail: "12ms", onlineCount: 2, updatedAt: now.timeIntervalSince1970, phase: .controlling, isConnected: true, completedSlot: "dsh", completedAgent: "DSH", expiresAt: now.addingTimeInterval(120).timeIntervalSince1970)
        precondition(freshSnap.isLive(at: now))
        precondition(!freshSnap.isLive(at: now.addingTimeInterval(125)))
        let offlineSnap = SLWidgetSnapshot(hostName: "test", activeAgent: "反重力", activeSlot: "antigravity", statusDetail: "已挂起", onlineCount: 2, updatedAt: now.timeIntervalSince1970, phase: .suspended, isConnected: false, expiresAt: now.timeIntervalSince1970)
        precondition(!offlineSnap.isLive(at: now))
        let legacyJSON = #"{"hostName":"old","activeAgent":"反重力","activeSlot":"antigravity","statusDetail":"18ms","onlineCount":1,"updatedAt":1000}"#
        let decodedLegacy = try? JSONDecoder().decode(SLWidgetSnapshot.self, from: Data(legacyJSON.utf8))
        precondition(decodedLegacy?.hostName == "old" && decodedLegacy?.isLive(at: now) == false)
        client.autoReconnectAttempts = 2
        client.studioReady = false
        client.handleMessage(.string(#"{"type":"frame","seq":5}"#), ws: ws, gen: 0)
        precondition(!client.studioReady)
        let snapshot = #"{"type":"window_list","slots":[{"slot":"codex","name":"Codex","online":true,"text":"hello","active_output":true},{"slot":"dsh","name":"DSH","online":true,"state":"overworked"},{"slot":"antigravity","name":"A","online":true},{"slot":"doubao","name":"D","online":false},{"slot":"gemini","name":"Gemini","online":true,"text":"blocked"}]}"#
        client.handleMessage(.string(snapshot), ws: ws, gen: 0)
        precondition(client.studioReady && client.autoReconnectAttempts == 0)
        precondition(client.slots.count == 4 && client.output == [.codex: "hello"])
        precondition(client.agentStates[.codex] == .streaming())
        precondition(client.agentStates[.dsh] == .overworked())
        precondition(client.agentStates[.doubao] == .resting)
        precondition(client.agentStates[.antigravity] == .idle)
        client.dispatchStatus["antigravity"] = .submitted
        precondition(client.agentStates[.antigravity] == .thinking())
        precondition(client.agentStates[.muse]?.isWorking == true)
        // Studio 2.0: studio_status live/demo sync, 5 anchors, draft-only guard
        let contacts: [StudioAgentID: CGPoint] = [
            .muse: CGPoint(x: 285, y: 456), .antigravity: CGPoint(x: 440, y: 473),
            .codex: CGPoint(x: 721, y: 469), .dsh: CGPoint(x: 963, y: 472), .doubao: CGPoint(x: 1251, y: 491)
        ]
        for (id, point) in contacts {
            let anchor = StudioCharacterSkin.defaultSkins[id]!.workAnchor
            precondition(abs(anchor.x * 1344 - point.x) < 1 && abs((1-anchor.y) * 756 - point.y) < 1)
        }
        client.dispatchStatus.removeAll()
        client.handleMessage(.string(#"{"type":"studio_status","ticket":"SL-Studio-2.0","stage":"coding","agent":"antigravity","alive":true,"last_poll":"14:20:00","demo":false,"ts":1798266000}"#), ws: ws, gen: 0)
        precondition(client.studioStatus?.ticket == "SL-Studio-2.0" && client.studioStatus?.alive == true && !client.isStudioDemoMode)
        precondition(client.agentStates[.antigravity]?.isWorking == true && client.agentStates[.codex] == .resting)
        client.handleMessage(.string(#"{"type":"studio_status","ticket":"DEMO","stage":"demo","agent":"codex","alive":false,"last_poll":1798266005,"demo":true}"#), ws: ws, gen: 0)
        precondition(client.isStudioDemoMode && client.agentStates[.codex]?.isWorking == true && client.agentStates[.antigravity] == .resting)
        client.handleMessage(.string(#"{"type":"studio_status","agent":"codex","alive":true,"agents":{"codex":"exec","dsh":"review","muse":""}}"#), ws: ws, gen: 0)
        precondition(client.agentStates[.codex]?.isWorking == true && client.agentStates[.dsh]?.isWorking == true)
        precondition(client.agentStates[.muse] == .resting)
        client.dispatchStatus["antigravity"] = .review
        precondition(client.agentStates[.antigravity] == .waiting)
        client.dispatchStatus["antigravity"] = .done
        precondition(client.agentStates[.antigravity] == .completed)
        client.dispatchStatus.removeAll()
        client.writeDraftOnly("仅写草稿不回车", for: "dsh")
        precondition(client.commandDraft == "仅写草稿不回车" && client.pendingPaste == nil)
        // P2-01: deep-link slot survives background suspend resume and resume-probe reconnect
        client.cancelToDisconnected()
        client.pendingSaveRecord = TrustedHostRecord(host: "test", ep: primary, fp: "", pairedAt: 1)
        client.needsRepair = false
        client.hasTerminalError = false
        client.stage = .viewOnly(host: "test", code: "")
        client.lockedSlot = "gemini"
        client.isInBackground = true
        client.suspendedInBackground = true
        client.resumeTargetSlot = "gemini"
        client.applyDeepLink(slot: "dsh", pullClipboard: false)
        client.handleScenePhaseChange(.active)
        precondition(client.pendingInitialSlot == "dsh")
        client.cancelToDisconnected()
        client.needsRepair = false
        client.hasTerminalError = false
        client.stage = .viewOnly(host: "test", code: "")
        client.lockedSlot = "gemini"
        client.resumeTargetSlot = "gemini"
        client.resumePingAt = Date()
        client.applyDeepLink(slot: "dsh", pullClipboard: false)
        client.recordTerminalError(domain: NSURLErrorDomain, code: "-1005", reason: "lost")
        precondition(client.pendingInitialSlot == "dsh")
        client.pendingSaveRecord = nil
        client.cancelToDisconnected()

        client.stage = .viewOnly(host: "test", code: "")
        client.task = ws
        client.expectedVer = 12
        client.controlEnabled = true
        client.updateWindow(slot: "gemini", manualOnly: false)
        client.studioReady = true
        client.commandDraft = "听写草稿"
        client.sendDraft()
        precondition(client.pendingPaste == nil)
        client.updateWindow(slot: "codex", manualOnly: false)
        client.commandDraft = "听写草稿"
        client.sendDraft()
        precondition(client.pendingPaste?.enter == true && !client.canSendDraft)
        client.clearSession(endLiveActivity: false, preserveStudio: true)
        precondition(client.dispatchStatus["codex"] == .uncertain && client.pendingPaste == nil)
        precondition(client.commandDraft == "听写草稿")
        client.cancelToDisconnected()

        // Verify telemetry isolation, videoQuality bidirectional sync, bgKeepAlive=false, and trackpad acceleration
        precondition(TrackpadAcceleration.gain(forSpeed: 20.0) < 1.0)
        precondition(abs(TrackpadAcceleration.gain(forSpeed: 140.0) - 1.0) < 0.001)
        precondition(TrackpadAcceleration.gain(forSpeed: 950.0) > 2.2)
        var clientFires = 0
        let sub = client.objectWillChange.sink { _ in clientFires += 1 }
        client.videoFrames = 60
        client.sampleVideoFPS(at: client.sampleStart.addingTimeInterval(1.0))
        precondition(client.videoFPS == 60 && clientFires == 0)
        _ = sub
        let prevQual = UserDefaults.standard.object(forKey: "sl.videoQuality")
        let prevKeep = UserDefaults.standard.object(forKey: "sl.bgKeepAlive")
        defer {
            if let prevQual { UserDefaults.standard.set(prevQual, forKey: "sl.videoQuality") }
            else { UserDefaults.standard.removeObject(forKey: "sl.videoQuality") }
            if let prevKeep { UserDefaults.standard.set(prevKeep, forKey: "sl.bgKeepAlive") }
            else { UserDefaults.standard.removeObject(forKey: "sl.bgKeepAlive") }
        }
        client.wantsVideo = true
        client.stage = .viewOnly(host: "test", code: "")
        client.studioReady = true
        client.expectedSid = "s1"
        client.smoothVideo = false
        client.toggleVideoQuality()
        precondition(client.smoothVideo && UserDefaults.standard.string(forKey: "sl.videoQuality") == "smooth")
        UserDefaults.standard.set("hd", forKey: "sl.videoQuality")
        client.syncVideoQualityFromDefaults()
        precondition(!client.smoothVideo)
        UserDefaults.standard.set(false, forKey: "sl.bgKeepAlive")
        client.task = ws
        client.handleScenePhaseChange(.background)
        precondition(client.suspendedInBackground && client.backgroundTaskID == .invalid)
        client.cancelToDisconnected()
        ws.cancel()
    }

    func loadDebugDemoWorkbench() {
        expectedHost = "Sim-PC"
        slots = RemoteAgentSlot.defaults.map {
            RemoteAgentSlot(slot: $0.slot, name: $0.name, online: true, manualOnly: $0.manualOnly, activeOutput: $0.slot == "antigravity", collapseWhenOffline: false)
        }
        if ["review", "receipts"].contains(ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] ?? "") {
            lockedSlot = "codex"
            if ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] == "receipts" {
                dispatchStatus[lockedSlot] = .uncertain
            }
        } else {
            lockedSlot = "antigravity"
        }
        controlEnabled = true
        studioReady = true
        studioAgent = StudioAgentID(rawValue: lockedSlot) ?? .muse
        output[studioAgent] = "模拟器演示 · 等待下一条指令"
        stage = .viewOnly(host: "Sim-PC", code: "")
    }
}
#endif

private final class PinningDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let expectedFingerprint: Data

    private let onMismatch: @MainActor @Sendable (String) -> Void

    init(expectedFingerprint: Data, onMismatch: @escaping @MainActor @Sendable (String) -> Void) {
        self.expectedFingerprint = expectedFingerprint
        self.onMismatch = onMismatch
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = SecTrustGetCertificateAtIndex(trust, 0) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let der = SecCertificateCopyData(leaf) as Data
        let digest = Data(SHA256.hash(data: der))
        guard constantTimeEqual(digest, expectedFingerprint) else {
            // Publish the pin error before cancellation can trigger a transport retry.
            Task { @MainActor [onMismatch] in
                onMismatch(digest.pinHex)
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    private func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count { diff |= a[i] ^ b[i] }
        return diff == 0
    }
}

private extension Data {
    var pinHex: String { map { String(format: "%02x", $0) }.joined() }

    init?(hexString: String) {
        var clean = hexString.lowercased().filter { !$0.isWhitespace }
        if clean.hasPrefix("sha256:") { clean.removeFirst(7) }
        clean.removeAll { $0 == ":" }
        guard clean.count == 64, clean.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        var out = Data(capacity: clean.count / 2)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let byte = UInt8(clean[idx..<next], radix: 16) else { return nil }
            out.append(byte)
            idx = next
        }
        self = out
    }
}

struct RemoteView: View {
    let initialSlot: String?
    let autoPullClipboard: Bool
    let deepLinkNonce: Int

    init(client: RemoteClient, initialSlot: String? = nil, autoPullClipboard: Bool = false, deepLinkNonce: Int = 0) {
        self.client = client
        self.initialSlot = initialSlot
        self.autoPullClipboard = autoPullClipboard
        self.deepLinkNonce = deepLinkNonce
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var client: RemoteClient
    @State private var confirmForget = false
    @State private var showBoard = false
    @State private var studioDemo: StudioDemoAction?
    @State private var showLog = false
    @State private var inspectedAgent: StudioAgentID?
    @State private var agentDraftInput = ""
    @AppStorage("slReviewAlerts") private var reviewAlerts = false
    @AppStorage("sl.preferDirect") private var preferDirect = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var alertPermissionDenied = false
    @State private var showVideoDraft = false
    @State private var trackpad = false
    @State private var videoCursor = CGPoint(x: 0.5, y: 0.5)
    @State private var padActive = false
    @State private var videoControlsVisible = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var keyboardVisible = false
    @FocusState private var inputFocused: Bool
    @State private var showDualAddressSheet = false
    @State private var lanAddressInput = ""
    @State private var wanAddressInput = ""
    @State private var dualAddressError: String?

    private let viewOnlyAccent = SLMistPalette.ink
    private let waitAccent = SLMistPalette.working
    private let dangerAccent = SLMistPalette.danger

    var body: some View {
        ZStack {
            switch client.stage {
            case .scanning:
                scannerView
            case .viewOnly(let host, _):
                connectedView(host: host)
            case .connecting(let host):
                if client.isSilentReconnecting {
                    connectedView(host: host)
                } else {
                    connectingView(host: host)
                }
            case .waiting(let host, let code):
                transientStateView(
                    navTitle: "等待批准",
                    icon: "lock.open.display",
                    accent: waitAccent,
                    badge: "配对确认中",
                    title: "请在电脑端批准连接",
                    subtitle: "请在「\(host)」核对上方配对短码并点击批准。",
                    highlightCode: code,
                    actionTitle: "取消配对",
                    isPrimaryAction: false
                ) { client.cancelToDisconnected() }
            case .hostStatus(let host, let desktopState):
                let statusTitle = desktopState == "awaiting_login" ? "等待 Windows 登录" : "电脑已锁定"
                transientStateView(
                    navTitle: host,
                    icon: "lock.desktopcomputer",
                    accent: waitAccent,
                    badge: "等待解锁",
                    title: statusTitle,
                    subtitle: client.wantsVideo ? "解锁后将自动恢复远程屏幕画面。" : "解锁后将自动进入 SL 工作室。",
                    actionTitle: "断开连接",
                    isPrimaryAction: false
                ) { client.disconnect(reason: "已主动断开连接") }
            case .ended(let reason):
                endedSessionView(reason: reason)
            case .failed(let reason):
                let canSaveRetry = client.pendingSaveRecord != nil
                let canReconnect = client.trustedHost != nil && !client.needsRepair
                transientStateView(
                    navTitle: "连接未完成",
                    icon: "exclamationmark.triangle",
                    accent: dangerAccent,
                    badge: "连接中断",
                    title: "未能建立连接",
                    subtitle: reason,
                    actionTitle: canSaveRetry ? "重试保存信任" : (canReconnect ? "重试连接" : "重新配对电脑"),
                    isPrimaryAction: true,
                    secondaryTitle: canReconnect && !canSaveRetry ? "返回主机主页" : nil,
                    secondaryAction: canReconnect && !canSaveRetry ? { client.cancelToDisconnected() } : nil
                ) {
                    if canSaveRetry { client.retrySaveTrustedHost() }
                    else if canReconnect { client.connectTrustedHost(video: client.wantsVideo) }
                    else { client.beginPairScan() }
                }
            default:
                homeEntryView
            }
        }
        .onChange(of: client.lockedSlot) { _, _ in
            trackpad = false
            padActive = false
            videoCursor = CGPoint(x: 0.5, y: 0.5)
            showVideoDraft = false
            inputFocused = false
        }
        .onChange(of: client.stage) { _, newStage in
            switch newStage {
            case .viewOnly: break
            default:
                showVideoDraft = false
                videoControlsVisible = true
            }
            if client.isSilentReconnecting { return }
            switch newStage {
            case .disconnected, .scanning, .ended, .failed:
                inputFocused = false
                if verticalSizeClass == .compact {
                    SLOrientationLocker.request(landscape: false) { _ in }
                }
            default:
                break
            }
        }
        .onChange(of: client.studioAgent) { _, _ in inputFocused = false }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onChange(of: scenePhase) { _, phase in
            client.handleScenePhaseChange(phase)
        }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            if let demo = ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] {
                client.loadDebugDemoWorkbench()
                if demo == "orb" { showBoard = true }
                if demo == "review" {
                    client.commandDraft = "请整理本轮测试结果，标出还需要我确认的项目。"
                }
                if demo == "receipts" { showLog = true }
                return
            }
            #endif
            client.applyDeepLink(slot: initialSlot, pullClipboard: autoPullClipboard)
        }
        .onChange(of: deepLinkNonce) { _, _ in
            client.applyDeepLink(slot: initialSlot, pullClipboard: autoPullClipboard)
        }
        .onDisappear {
            client.cancelHomePreviewProbes()
            client.cancelToDisconnected()
            SLOrientationLocker.setLandscapeAllowed(false)
        }
        .alert("通知未开启", isPresented: $alertPermissionDenied) {
            Button("知道了") {}
        } message: {
            Text("可在系统设置中允许 SL 发送通知。")
        }
        .alert("忘记这台电脑？", isPresented: $confirmForget) {
            Button("取消", role: .cancel) {}
            Button("仅移除本机记录", role: .destructive) { client.forgetTrustedHost() }
        } message: {
            Text("这只会清除本机保存的信任记录；若电脑端尚未撤销此手机，请在电脑端点击「撤销此手机」。")
        }
        .sheet(isPresented: $showDualAddressSheet) {
            NavigationStack {
                Form {
                    Section {
                        TextField("电脑的局域网 IP 或完整地址", text: $lanAddressInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("局域网地址（需电脑端已监听）")
                    }
                    Section {
                        TextField("例如 香港 ECS 公网 IP 或域名", text: $wanAddressInput)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("外网中转地址（可选）")
                    } footer: {
                        Text("均自动补全 wss://<地址>:47831/ws，并复用当前电脑固定指纹（fp）强校验。")
                    }
                    if let err = dualAddressError {
                        Section {
                            Text(err).foregroundStyle(.red).font(.footnote)
                        }
                    }
                }
                .navigationTitle("双地址直连设置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showDualAddressSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            if let err = client.updateDualEndpoints(lanRaw: lanAddressInput, wanRaw: wanAddressInput) {
                                dualAddressError = err
                            } else {
                                dualAddressError = nil
                                showDualAddressSheet = false
                            }
                        }
                    }
                }
            }
            .slSheetSurface()
            .presentationDetents([.fraction(0.92)])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var homeEntryView: some View {
        if client.pendingSaveRecord != nil {
            transientStateView(
                navTitle: "远程电脑",
                icon: "key.fill",
                accent: waitAccent,
                badge: "待写入钥匙串",
                title: "本机信任待保存",
                subtitle: client.keychainError ?? "已批准连接，写入钥匙串失败。点击重试即可，无需扫码。",
                actionTitle: "重试保存本机信任",
                isPrimaryAction: true
            ) { client.retrySaveTrustedHost() }
        } else if client.trustedHost == nil, let kcErr = client.keychainError {
            transientStateView(
                navTitle: "远程电脑",
                icon: "key.fill",
                accent: dangerAccent,
                badge: "钥匙串读取失败",
                title: "无法读取信任记录",
                subtitle: kcErr,
                actionTitle: "重试读取记录",
                isPrimaryAction: true
            ) { client.reloadTrustedHost() }
        } else {
            remoteHomeConsoleView(host: client.trustedHost)
                .onAppear {
                    if client.trustedHost != nil { client.probeHomeRouteLatencies() }
                }
                .onChange(of: client.trustedHost?.host) { _, newHost in
                    if newHost != nil { client.probeHomeRouteLatencies() }
                }
        }
    }

    private func remoteHomeConsoleView(host: TrustedHostRecord?) -> some View {
        let timeNote: String = {
            guard let host else {
                return "在电脑端开启配对并扫码批准一次，外出即可一键直连。"
            }
            guard let ts = host.lastConnected else { return "已配对 · 随时可连接" }
            let fmt = DateFormatter()
            fmt.dateFormat = "MM/dd HH:mm"
            return "上次连接 · \(fmt.string(from: Date(timeIntervalSince1970: ts)))"
        }()

        let dotTint: Color = {
            guard host != nil else { return SLMistPalette.tertiaryInk }
            if (client.directPreviewMs ?? -1) > 0 || (client.relayPreviewMs ?? -1) > 0 {
                return SLMistPalette.online
            }
            if client.isProbingHomeRoutes {
                return SLMistPalette.working
            }
            return SLMistPalette.tertiaryInk
        }()

        let editorialTag: String = {
            guard host != nil else { return "Pair Workstation" }
            if let direct = client.directPreviewMs, direct > 0 {
                return "Paired Workstation · Direct Ready"
            }
            if let relay = client.relayPreviewMs, relay > 0 {
                return "Paired Workstation · Relay Ready"
            }
            return "Paired Workstation"
        }()

        return VStack(spacing: 0) {
            connectionHeader("远程电脑", hostForNetworkButton: host)
            GeometryReader { room in
                ScrollView {
                    VStack(spacing: 18) {
                        Spacer(minLength: 12)

                        SLHostIdentityHeader(
                            paired: host != nil,
                            hostName: host?.host ?? "配对我的电脑",
                            editorialTag: editorialTag,
                            subtitle: timeNote,
                            statusDotTint: dotTint,
                            isProbing: client.isProbingHomeRoutes,
                            keyError: client.keychainError
                        )

                        if let host {
                            addressSettings(host)
                        } else {
                            SLUnpairedStepsCard()
                        }

                        Spacer(minLength: 20)

                        remoteHomeActions(host: host)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
                    .frame(maxWidth: 460, minHeight: room.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .slRemoteSky(.morningDiffuse)
    }

    private func remoteHomeActions(host: TrustedHostRecord?) -> some View {
        VStack(spacing: 10) {
            SLRemoteAction(
                title: host != nil ? "连接我的电脑" : "配对电脑",
                symbol: host != nil ? "arrow.right" : "qrcode.viewfinder",
                prominent: true
            ) {
                if host != nil { client.connectTrustedHost() } else { client.beginPairScan() }
            }

            if host != nil && client.pendingSaveRecord == nil {
                HStack(spacing: 10) {
                    SLSecondaryCapsuleButton(
                        title: "查看远程屏幕",
                        symbol: "macwindow",
                        variant: .ceramicGrey,
                        foreground: SLMistPalette.ink
                    ) {
                        client.connectTrustedHost(video: true)
                    }

                    SLSecondaryCapsuleButton(
                        title: "忘记电脑",
                        symbol: nil,
                        variant: .hairline,
                        foreground: SLMistPalette.secondaryInk,
                        fullWidth: false
                    ) {
                        confirmForget = true
                    }
                }
            }
        }
    }

    /// Subpage 2: Single centered `SLMercuryCard` focal point + bottom hairline `取消连接` capsule.
    private func connectingView(host: String) -> some View {
        let rows: [SLProbeRow] = [
            SLProbeRow(
                id: "direct",
                title: "Tailscale 直连",
                detail: client.directProbeHost.isEmpty ? "局域网 / Tailscale" : client.directProbeHost,
                state: client.directProbeState
            ),
            SLProbeRow(
                id: "relay",
                title: "香港 ECS 中转",
                detail: client.relayProbeHost.isEmpty ? "加密中继通道" : client.relayProbeHost,
                state: client.relayProbeState
            ),
            SLProbeRow(
                id: "auth",
                title: "身份签名校验",
                detail: "Ed25519 · 固定证书指纹",
                state: client.authProbeState
            )
        ]
        let cardTitle = client.wantsVideo ? "正在连接屏幕" : "正在连接电脑"
        let stageNote = client.diagnostic.stage == "—" ? client.activeRouteLabel : client.diagnostic.stage
        return VStack(spacing: 0) {
            connectionHeader("")
            GeometryReader { room in
                ScrollView {
                    VStack(spacing: 20) {
                        Spacer(minLength: 24)
                        SLOpticalConnectingDeck(title: cardTitle, host: host, rows: rows, footer: stageNote)
                        Spacer(minLength: 24)
                        SLSecondaryCapsuleButton(
                            title: "取消连接",
                            symbol: nil,
                            variant: .hairline,
                            foreground: SLMistPalette.ink,
                            fullWidth: false
                        ) {
                            client.cancelToDisconnected()
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 26)
                    .frame(maxWidth: 440, minHeight: room.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .slRemoteSky(.sundialGlow)
    }

    /// Subpage 3: Centered frosted `SLCeramicPanel` + `SLCeramicInsetGroup` core summary + obsidian `重新连接` & ceramic-grey dual actions.
    private func endedSessionView(reason: String) -> some View {
        let canSaveRetry = client.pendingSaveRecord != nil
        let canReconnect = client.trustedHost != nil && !client.needsRepair
        let displayReason = canSaveRetry
            ? "\(reason)\n本机信任待保存，点击下方按钮重试即可，无需重新扫码。"
            : reason

        return VStack(spacing: 0) {
            connectionHeader("会话已结束")
            GeometryReader { room in
                ScrollView {
                    VStack(spacing: 16) {
                        Spacer(minLength: 16)

                        SLSessionReceiptCard(
                            reason: displayReason,
                            summary: client.lastSessionSummary,
                            fallbackHost: client.trustedHost?.host
                        )

                        Spacer(minLength: 20)

                        VStack(spacing: 10) {
                            SLRemoteAction(
                                title: canSaveRetry ? "重试保存信任" : (canReconnect ? "重新连接" : "配对电脑"),
                                symbol: canSaveRetry ? "key.fill" : (canReconnect ? "arrow.clockwise" : "qrcode.viewfinder"),
                                prominent: true
                            ) {
                                if canSaveRetry { client.retrySaveTrustedHost() }
                                else if canReconnect { client.connectTrustedHost(video: client.wantsVideo) }
                                else { client.beginPairScan() }
                            }

                            if canReconnect && !canSaveRetry {
                                HStack(spacing: 10) {
                                    SLSecondaryCapsuleButton(
                                        title: "直接查看屏幕",
                                        symbol: "macwindow",
                                        variant: .ceramicGrey
                                    ) {
                                        client.connectTrustedHost(video: true)
                                    }

                                    SLSecondaryCapsuleButton(
                                        title: "SL 工作室",
                                        symbol: "sparkles",
                                        variant: .ceramicGrey
                                    ) {
                                        client.connectTrustedHost(video: false)
                                    }
                                }
                            } else {
                                SLSecondaryCapsuleButton(
                                    title: "返回主机主页",
                                    variant: .hairline,
                                    foreground: SLMistPalette.secondaryInk
                                ) {
                                    client.cancelToDisconnected()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
                    .frame(maxWidth: 460, minHeight: room.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .slRemoteSky(.sessionSummary)
    }

    private func transientStateView(
        navTitle: String,
        icon: String,
        accent: Color,
        badge: String,
        title: String,
        subtitle: String,
        highlightCode: String? = nil,
        actionTitle: String,
        isPrimaryAction: Bool,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            connectionHeader(navTitle)
            GeometryReader { room in
                ScrollView {
                    VStack(spacing: 16) {
                        Spacer(minLength: 16)
                        SLTransientHeroCard(
                            symbol: icon,
                            accent: accent,
                            badge: badge,
                            title: title,
                            subtitle: subtitle,
                            highlightCode: highlightCode
                        )
                        connectionDiagnostics
                        Spacer(minLength: 16)
                        VStack(spacing: 10) {
                            SLRemoteAction(
                                title: actionTitle,
                                symbol: isPrimaryAction ? "arrow.right" : nil,
                                prominent: isPrimaryAction,
                                action: action
                            )
                            if let secondaryTitle, let secondaryAction {
                                SLSecondaryCapsuleButton(
                                    title: secondaryTitle,
                                    variant: .hairline,
                                    foreground: SLMistPalette.secondaryInk,
                                    action: secondaryAction
                                )
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 22)
                    .frame(maxWidth: 460, minHeight: room.size.height)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .slRemoteSky(.morningDiffuse)
    }

    private var isConnecting: Bool {
        if case .connecting = client.stage { return true }
        return false
    }

    private func openDualAddressEditor(for host: TrustedHostRecord) {
        lanAddressInput = RemoteClient.directEndpoint(for: host)
        wanAddressInput = host.wanEp ?? RemoteClient.defaultRelayEndpoint
        dualAddressError = nil
        showDualAddressSheet = true
    }

    private func connectionHeader(_ title: String, hostForNetworkButton host: TrustedHostRecord? = nil) -> some View {
        HStack(spacing: 8) {
            SLChromeIconButton(symbol: "chevron.left", label: "返回") {
                client.cancelToDisconnected()
                SLOrientationLocker.setLandscapeAllowed(false)
                dismiss()
            }

            Spacer(minLength: 0)

            if !title.isEmpty {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
            }

            Spacer(minLength: 0)

            if let host {
                SLChromeIconButton(symbol: "slider.horizontal.3", label: "双地址直连设置") {
                    openDualAddressEditor(for: host)
                }
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    private func addressSettings(_ host: TrustedHostRecord) -> some View {
        let directHost = URL(string: RemoteClient.directEndpoint(for: host))?.host ?? "未配置"
        let relayHost = URL(string: host.wanEp ?? RemoteClient.defaultRelayEndpoint)?.host ?? "未配置"
        return SLRouteTelemetryDeck(
            directHost: directHost,
            relayHost: relayHost,
            directLatencyMs: client.directPreviewMs,
            relayLatencyMs: client.relayPreviewMs,
            isProbing: client.isProbingHomeRoutes,
            preferDirect: preferDirect,
            onSelectRoute: { useDirect in
                withAnimation(SLMistMotion.animation(reduceMotion: reduceMotion)) {
                    preferDirect = useDirect
                }
                client.probeHomeRouteLatencies()
            },
            onReprobe: {
                client.probeHomeRouteLatencies()
            }
        )
    }

    @ViewBuilder
    private var connectionDiagnostics: some View {
        if case .failed = client.stage, client.diagnostic.target != "—" {
            SLCeramicCard(cornerRadius: 18, padding: 14) {
                DisclosureGroup("连接诊断详情") {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("目标：\(client.diagnostic.target) · 阶段：\(client.diagnostic.stage)")
                        if client.diagnostic.errorDomain != "—" {
                            Text("错误：\(client.diagnostic.errorDomain) (\(client.diagnostic.errorCode)) · 耗时 \(client.diagnostic.elapsedMs) ms")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(SLMistPalette.ink)
            }
        }
    }

    private var scannerView: some View {
        ZStack(alignment: .top) {
            QRScannerView { code in
                client.handleScannedPayload(code)
            } onDenied: {
                client.reportFailure("未获得相机权限，请在「设置」中允许 SL 使用相机后再扫码。", domain: "AVCapture", code: "camera_denied")
            }
            .accessibilityLabel("二维码取景器")
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button { client.cancelToDisconnected() } label: {
                        Text("取消").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 16).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            .slGlass(in: Capsule(), style: .remote, interactive: true)
                    }.buttonStyle(SoftPress(fade: false))
                    Spacer()
                }.padding(.horizontal, 16).padding(.top, 12)
                Spacer()
                Text("对准电脑端配对二维码（仅首次配对需要）")
                    .font(.subheadline.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .slGlass(in: Capsule(), style: .remote).padding(.bottom, 32)
            }
        }.preferredColorScheme(.dark)
    }

    private func inputBar(darkSurface: Bool) -> some View {
        let fieldFill: Color = darkSurface ? Color.white.opacity(0.12) : SLMistPalette.hairlineCapsuleFill
        let fieldBorder: Color = darkSurface ? Color.white.opacity(0.12) : SLMistPalette.hairlineCapsuleStroke
        let iconTint: Color = darkSurface ? Color.white.opacity(0.9) : SLMistPalette.ink
        let promptTint: Color = darkSurface ? Color.white.opacity(0.48) : SLMistPalette.tertiaryInk
        let sendSymbolFG: Color = darkSurface ? Color.black : SLMistPalette.obsidianText
        let sendSymbolBG: Color = darkSurface ? Color.cyan : SLMistPalette.obsidian
        return HStack(alignment: .bottom, spacing: 8) {
            clipboardControl(darkSurface: darkSurface, iconTint: iconTint)

            HStack(alignment: .bottom, spacing: 0) {
                TextField("", text: $client.commandDraft,
                          prompt: Text("发给 \(client.slotDisplayName(client.lockedSlot))").foregroundStyle(promptTint),
                          axis: .vertical)
                    .accessibilityIdentifier("remote-draft")
                    .focused($inputFocused)
                    .lineLimit(1...3)
                    .font(.body)
                    .foregroundStyle(iconTint)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.leading, 14)
                    .padding(.vertical, 10)

                if client.commandDraft.isEmpty {
                    Button { inputFocused = true } label: {
                        Image(systemName: "mic")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(promptTint)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("使用键盘听写")
                } else {
                    Button {
                        client.sendDraft()
                        if client.wantsVideo, client.dispatchStatus[client.lockedSlot] == .sending {
                            dismissVideoDraft()
                        }
                    } label: {
                        if client.dispatchStatus[client.lockedSlot] == .sending {
                            ProgressView().tint(iconTint).frame(width: 44, height: 44)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 30, weight: .semibold))
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(sendSymbolFG, sendSymbolBG)
                                .frame(width: 44, height: 44)
                        }
                    }
                    .disabled(!client.canSendDraft)
                    .accessibilityLabel("发送并回车")
                    .accessibilityHint("发送到\(client.slotDisplayName(client.lockedSlot))")
                    .accessibilityIdentifier("remote-send")
                }
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(fieldFill)
                    .overlay {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(fieldBorder, lineWidth: 0.6)
                    }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.horizontal, darkSurface ? 4 : 0)
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private func clipboardControl(darkSurface: Bool, iconTint: Color) -> some View {
        if let clip = client.clipboardPayload {
            Button {
                client.pasteComputerClipboard(autoEnter: false)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard.fill").font(.caption.weight(.semibold))
                    Text("电脑 \(clip.charCount)字").font(.caption2.weight(.semibold)).lineLimit(1)
                }
                .foregroundStyle(iconTint)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(darkSurface ? Color.white.opacity(0.12) : SLMistPalette.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(darkSurface ? Color.white.opacity(0.14) : SLMistPalette.pillBorder, lineWidth: 0.6) }
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("粘贴电脑剪贴板", systemImage: "doc.on.clipboard.fill") {
                    client.pasteComputerClipboard(autoEnter: false)
                }
                Button("重新从电脑取回", systemImage: "arrow.down.doc") {
                    client.pullClipboardFromComputer()
                }
                Button("粘贴手机剪贴板", systemImage: "iphone.and.arrow.forward") {
                    client.pastePhoneClipboard(autoEnter: false)
                }
                Button("清除缓存", systemImage: "trash", role: .destructive) {
                    client.clearComputerClipboard()
                }
            }
            .accessibilityLabel("粘贴电脑剪贴板（\(clip.charCount)字）")
        } else {
            Menu {
                Button("从电脑取回剪贴板", systemImage: "arrow.down.doc") {
                    client.pullClipboardFromComputer()
                }
                Button("粘贴手机剪贴板", systemImage: "doc.on.clipboard") {
                    client.pastePhoneClipboard(autoEnter: false)
                }
            } label: {
                Image(systemName: "doc.on.clipboard")
                    .font(.subheadline.weight(.regular))
                    .foregroundStyle(iconTint)
                    .frame(width: 44, height: 44)
                    .background(darkSurface ? Color.white.opacity(0.10) : SLMistPalette.surface, in: Circle())
                    .overlay { Circle().strokeBorder(darkSurface ? Color.white.opacity(0.12) : SLMistPalette.pillBorder, lineWidth: 0.6) }
            }
            .accessibilityLabel("剪贴板取回与粘贴")
        }
    }

    private func receiptBar(_ status: SLDispatch.Status, darkSurface: Bool = false) -> some View {
        let fg: Color = darkSurface ? Color.white : SLMistPalette.ink
        let bg: Color = darkSurface ? Color.white.opacity(0.12) : SLMistPalette.ceramicGrey
        let border: Color = darkSurface ? Color.white.opacity(0.14) : Color.clear
        return HStack(spacing: 10) {
            Text(status == .uncertain ? "请核对电脑输入，避免重复发送" : "\(client.slotDisplayName(client.lockedSlot)) · \(status.rawValue)")
                .font(.caption)
                .foregroundStyle(fg)
            if status == .uncertain || status == .rejected {
                Button("已核对") { client.resolveDispatch(as: nil) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(darkSurface ? Color.cyan : SLMistPalette.ink)
                    .buttonStyle(.plain)
            } else if status != .sending && status != .done {
                Menu("更新状态") {
                    Button("标为进行中") { client.resolveDispatch(as: .running) }
                    Button("确认已完成") { client.resolveDispatch(as: .done) }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(darkSurface ? Color.cyan : SLMistPalette.ink)
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 32)
        .background(bg, in: Capsule())
        .overlay {
            if darkSurface {
                Capsule().strokeBorder(border, lineWidth: 0.6)
            }
        }
    }

    private func dismissVideoDraft() {
        inputFocused = false
        showVideoDraft = false
    }

    private var videoDraftBar: some View {
        VStack(spacing: 4) {
            if let status = client.dispatchStatus[client.lockedSlot], status.needsAttention {
                receiptBar(status, darkSurface: true)
            }
            HStack(spacing: 0) {
                if client.isInputReady && !client.lockedManualOnly {
                    inputBar(darkSurface: true).onAppear { inputFocused = true }
                } else {
                    Text("当前窗口只读").font(.footnote).foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                }
                Button(action: dismissVideoDraft) {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44)
                }
                .accessibilityLabel("收起输入，保留草稿")
            }
        }
        .foregroundStyle(.white).tint(.cyan)
        .padding(.vertical, 4)
        .background(Color(red: 0.06, green: 0.08, blue: 0.11).opacity(0.96))
    }

    @ViewBuilder
    private func connectedView(host: String) -> some View {
        if client.wantsVideo {
            if verticalSizeClass == .compact {
                landscapeVideoView
            } else {
                portraitVideoView(host: host)
            }
        } else {
            workbenchView(host: host)
        }
    }

    /// Full-bleed pure-black landscape immersion; exiting always restores portrait.
    private var landscapeVideoView: some View {
        VStack(spacing: 0) {
            RemoteVideoCanvas(client: client, trackpad: trackpad && client.canPoint,
                              cursor: $videoCursor, showCursor: false) {
                if showVideoDraft { dismissVideoDraft() }
                else { videoControlsVisible.toggle() }
            }
            .id(client.lockedSlot)
            .id(true)
            .ignoresSafeArea(.container, edges: !videoControlsVisible ? .all : [])
            .overlay(alignment: .bottomTrailing) {
                if !videoControlsVisible {
                    Button { videoControlsVisible = true } label: {
                        Image(systemName: "chevron.up")
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.72), in: Circle())
                    }
                    .buttonStyle(.plain).accessibilityLabel("展开控制条")
                }
            }
            .overlay(alignment: .top) {
                if let message = client.actionFeedback {
                    Text(message).font(.caption.weight(.medium)).lineLimit(2)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(.black.opacity(0.78), in: Capsule())
                        .padding(6).allowsHitTesting(false)
                }
            }
            if showVideoDraft {
                videoDraftBar
            } else if videoControlsVisible {
                RemoteVideoBar(client: client, trackpad: $trackpad, landscape: true,
                               onRotate: { requestOrientation(landscape: false) },
                               onDraft: { showVideoDraft = true },
                               onHide: { videoControlsVisible = false })
            }
        }
        .foregroundStyle(.white)
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
        .environment(\.colorScheme, .dark)
    }

    /// Subpage 4: Alabaster & Frosted Ceramic portrait remote workspace.
    /// Slim top bar with 38pt hairline back button + monospaced ceramic-grey `FPS · ms` capsule,
    /// floating rounded screen, frosted inset toolbar with obsidian active state, and recessed warm-paper trackpad + shortcut strip.
    private func portraitVideoView(host: String) -> some View {
        GeometryReader { geo in
            let maxVideoHeight: CGFloat = keyboardVisible
                ? min(geo.size.height * 0.42, 240.0)
                : min(geo.size.height * 0.40, 310.0)
            let ratio: CGFloat = client.videoSize.width > 0 && client.videoSize.height > 0
                ? client.videoSize.width / client.videoSize.height
                : 16.0 / 9.0
            let frameWidth: CGFloat = max(0.0, geo.size.width - 28.0)
            let videoHeight: CGFloat = min(maxVideoHeight, max(168.0, frameWidth / max(0.6, ratio)))

            VStack(spacing: 0) {
                portraitVideoTopBar
                    .padding(.bottom, 8)

                portraitScreenCard(height: videoHeight)
                    .padding(.horizontal, 14)

                RemotePortraitToolbar(
                    client: client,
                    trackpad: $trackpad,
                    onFocusInput: { inputFocused = true },
                    onLandscape: { requestOrientation(landscape: true) },
                    onEnd: {
                        requestOrientation(landscape: false)
                        client.disconnect()
                    }
                )
                .padding(.horizontal, 14)
                .padding(.top, 10)

                if !keyboardVisible {
                    RemoteTrackpadPad(client: client, cursor: $videoCursor, padActive: $padActive)
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 10)
                        .frame(maxHeight: .infinity)
                } else {
                    Spacer(minLength: 8)
                }

                portraitVideoInputSection
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .slRemoteSky(.viewportEdge)
    }

    private var portraitVideoTopBar: some View {
        HStack(spacing: 10) {
            SLChromeIconButton(symbol: "chevron.left", label: "返回") {
                requestOrientation(landscape: false)
                client.cancelToDisconnected()
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("远程屏幕")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.ink)
                    .accessibilityAddTraits(.isHeader)
                if client.lockedSlot != "full_screen" {
                    Text(client.slotDisplayName(client.lockedSlot))
                        .font(.caption2)
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            RemotePortraitTelemetryCapsule(
                telemetry: client.telemetry,
                isViewReady: client.isViewReady,
                isSelectingWindow: client.isSelectingWindow,
                fallbackLabel: client.isViewReady ? client.slotDisplayName(client.lockedSlot) : "同步中"
            )
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private func portraitScreenCard(height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return RemoteVideoCanvas(client: client,
                                 trackpad: trackpad && client.canPoint,
                                 cursor: $videoCursor,
                                 showCursor: (trackpad || padActive) && client.canPoint) {
            if inputFocused { inputFocused = false }
        }
        .id(client.lockedSlot)
        .id(false)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .foregroundStyle(.white)
        .tint(.white)
        .environment(\.colorScheme, .dark)
        .background(SLMistPalette.obsidian)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(SLMistPalette.panelOuterStroke, lineWidth: 1)
        }
        .shadow(color: SLMistPalette.panelAmbientShadow, radius: 18, x: 0, y: 12)
        .overlay(alignment: .top) {
            if let message = client.actionFeedback {
                Text(message)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(SLMistPalette.obsidianText)
                    .lineLimit(2)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(SLMistPalette.obsidian.opacity(0.90), in: Capsule())
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var portraitVideoInputSection: some View {
        VStack(spacing: 6) {
            if let status = client.dispatchStatus[client.lockedSlot], status.needsAttention {
                receiptBar(status, darkSurface: false)
            }
            if client.isInputReady && !client.lockedManualOnly {
                inputBar(darkSurface: false)
            } else {
                Text(client.lockedManualOnly ? "当前窗口仅支持手动确认" : "切窗选择可控窗口后可直接键入")
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.tertiaryInk)
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
        }
    }

    private func workbenchView(host: String) -> some View {
        GeometryReader { viewport in
            // 内层保留完整安全区，外层提供键盘上方可用的高度。
            GeometryReader { room in
                let size = room.size
                let landscape = size.width > size.height
                let hideStage = !landscape && keyboardVisible

                if landscape {
                    landscapeStudio(host: host)
                } else {
                    portraitStudio(host: host, width: size.width, hideStage: hideStage)
                        .frame(width: size.width, height: viewport.size.height, alignment: .top)
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .slRemoteSky(.studioPaper)
        .sheet(isPresented: $showBoard) {
            studioBoard.slSheetSurface().presentationDetents([.fraction(0.92)])
        }
        .sheet(item: $inspectedAgent) { agent in
            agentDetailSheet(for: agent)
                .slSheetSurface()
                .presentationDetents([.fraction(0.92)])
                .presentationDragIndicator(.visible)
        }
        .onChange(of: showBoard) { _, open in
            if open { inputFocused = false }
        }
    }

    private func landscapeStudio(host: String) -> some View {
        ZStack {
            studioScene(fillsContainer: true, allowsZoom: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                landscapeHeader(host: host)
                Spacer(minLength: 0)
                if let message = client.actionFeedback ?? client.transitionBanner {
                    Text(message)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .slGlass(in: Capsule(), style: .home)
                        .padding(.bottom, 6)
                }
                landscapeAgentDock
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .light)
        .tint(.black)
    }

    private func portraitStudio(host: String, width: CGFloat, hideStage: Bool) -> some View {
        let stageWidth: CGFloat = max(0, width - 20)
        return VStack(spacing: 8) {
            studioHeader(host: host)
            if !hideStage {
                studioScene(fillsContainer: false, allowsZoom: true)
                    .frame(width: stageWidth, height: stageWidth * 9 / 16)
            }
            studioPanel
        }
        .padding(.horizontal, 10)
    }

    private func requestOrientation(landscape: Bool) {
        SLOrientationLocker.request(landscape: landscape) { client.notifyUser($0) }
    }

    private func seatName(for agent: StudioAgentID) -> String {
        switch agent {
        case .muse: return "白板区"
        case .antigravity: return "前左桌"
        case .codex: return "主大屏"
        case .dsh: return "前右桌"
        case .doubao: return "咖啡吧"
        }
    }

    private func partnerDutyLabel(for agent: StudioAgentID) -> String {
        if client.slots.contains(where: { $0.slot == agent.rawValue && $0.inTray }) { return "后台运行" }
        let states = client.agentStates
        let state = states[agent] ?? .idle
        if client.isStudioDemoMode {
            return state.isWorking ? "演示在岗" : "演示休息"
        }
        switch state {
        case .thinking(let s), .streaming(let s):
            return s.map { "在岗 · \($0)" } ?? "在岗"
        case .overworked(let s):
            return s.map { "过劳 · \($0)" } ?? "过劳"
        case .waiting:
            return "等你回复"
        case .completed:
            return "已完成"
        case .resting:
            return "休息中"
        case .idle:
            return "待命"
        }
    }

    private func landscapeHeader(host: String) -> some View {
        let status = client.effectiveStudioStatus
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("SL 工作室")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.ink)
                Text(client.isStudioDemoMode ? "离线演示" : host)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .lineLimit(1)
                if !status.ticket.isEmpty {
                    Text("· \(status.ticket)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background {
                Capsule()
                    .fill(SLMistPalette.elevated)
                    .overlay { Capsule().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.5) }
                    .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
            }

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                Button {
                    requestOrientation(landscape: false)
                } label: {
                    Image(systemName: "rectangle.portrait.rotate")
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(SLMistPalette.ink)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换竖屏")
                .accessibilityIdentifier("studio-orientation-toggle")

                Button {
                    showBoard = true
                } label: {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.subheadline.weight(.regular))
                        .foregroundStyle(SLMistPalette.ink)
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看白板工单进度")

                studioOverflowMenu

                Button("结束") {
                    requestOrientation(landscape: false)
                    client.disconnect()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(SLMistPalette.danger)
                .padding(.horizontal, 10)
                .frame(minHeight: 40)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            .background {
                Capsule()
                    .fill(SLMistPalette.elevated)
                    .overlay { Capsule().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.5) }
                    .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
            }
        }
    }

    private var landscapeAgentDock: some View {
        let states = client.agentStates
        return HStack(spacing: 4) {
            ForEach(StudioAgentID.allCases) { id in
                let selected = client.studioAgent == id
                let onDuty = states[id]?.isWorking == true
                Button {
                    client.studioAgent = id
                    showLog = false
                    openAgentCard(id)
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(onDuty ? SLMistPalette.working : SLMistPalette.tertiaryInk.opacity(0.45))
                            .frame(width: 6, height: 6)
                        Text(id.title)
                            .font(.caption.weight(selected ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .foregroundStyle(selected ? SLMistPalette.ink : SLMistPalette.secondaryInk)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 38)
                    .background(Capsule().fill(selected ? SLMistPalette.ink.opacity(0.08) : Color.clear))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(id.title)，\(partnerDutyLabel(for: id))")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background {
            Capsule()
                .fill(SLMistPalette.elevated)
                .overlay { Capsule().strokeBorder(SLMistPalette.pillBorder, lineWidth: 0.5) }
                .shadow(color: Color.black.opacity(0.08), radius: 10, y: 4)
        }
        .accessibilityIdentifier("studio-agent-dock")
    }

    private func selectStudioAgent(_ id: StudioAgentID) {
        client.studioAgent = id
        if client.slots.contains(where: { $0.slot == id.rawValue && $0.inTray }) {
            client.selectSlot(id.rawValue)
        }
    }

    private func openAgentCard(_ id: StudioAgentID) {
        inputFocused = false
        showBoard = false
        selectStudioAgent(id)
        agentDraftInput = client.draftText(for: id.rawValue)
        inspectedAgent = id
    }

    private func windowVideoButton(_ agent: StudioAgentID) -> some View {
        Button {
            inputFocused = false
            inspectedAgent = nil
            client.selectSlot(agent.rawValue, openVideo: true)
        } label: {
            Label("查看该窗口画面", systemImage: "rectangle.on.rectangle")
                .font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(!client.isViewReady || !client.slots.contains { $0.slot == agent.rawValue && $0.online })
        .accessibilityIdentifier("studio-window-video")
    }

    private func agentDetailSheet(for agent: StudioAgentID) -> some View {
        let status = client.effectiveStudioStatus
        let slot = agent.rawValue
        let canSwitchSlot = client.controlEnabled && agent != .muse && client.lockedSlot != slot
        return NavigationStack {
            Form {
                Section("伙伴状态") {
                    LabeledContent("伙伴", value: agent.title)
                    LabeledContent("工位", value: seatName(for: agent))
                    LabeledContent("状态", value: partnerDutyLabel(for: agent))
                    LabeledContent("当前单号", value: "\(status.ticket) · \(status.stage)")
                }

                Section("窗口切换") {
                    if agent != .muse { windowVideoButton(agent) }
                    Button {
                        client.studioAgent = agent
                        showLog = false
                        if canSwitchSlot {
                            client.selectSlot(slot)
                        }
                        inspectedAgent = nil
                    } label: {
                        Label(
                            canSwitchSlot ? "切换到 \(agent.title) 输入窗口" : "聚焦 \(agent.title)（只读/查看）",
                            systemImage: "macwindow"
                        )
                    }
                    if !canSwitchSlot {
                        Text(agent == .muse
                             ? "Muse 为看板总控，不直接锁定终端窗口。"
                             : (client.lockedSlot == slot
                                ? "当前已锁定 \(agent.title) 窗口。"
                                : "当前为只读模式：开启电脑端操控后可切换输入窗口。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }

                Section {
                    TextField("输入给 \(agent.title) 的草稿…", text: $agentDraftInput, axis: .vertical)
                        .lineLimit(2...4)
                    Button {
                        client.writeDraftOnly(agentDraftInput, for: slot)
                        inspectedAgent = nil
                    } label: {
                        Label("写入草稿（永不自动回车）", systemImage: "square.and.pencil")
                    }
                    .disabled(agentDraftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("安全草稿")
                } footer: {
                    Text("仅写入本地草稿箱（commandDraft），遵守手动确认保护，永不自动发送或回车。")
                }
            }
            .navigationTitle(agent.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { inspectedAgent = nil }
                }
            }
        }
    }

    private var studioOverflowMenu: some View {
        Menu {
            if !keyboardVisible { StudioDemoMenu(action: $studioDemo) }
            Button("白板工单进度", systemImage: "list.bullet.rectangle") { showBoard = true }
            Button("刷新在线状态", systemImage: "arrow.clockwise") { client.requestWindowList() }
            Button(reviewAlerts ? "关闭待查看通知" : "开启待查看通知", systemImage: "bell") {
                if reviewAlerts {
                    reviewAlerts = false
                    SLNotifications.clearReviews()
                } else {
                    Task {
                        reviewAlerts = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true
                        alertPermissionDenied = !reviewAlerts
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
        }
        .accessibilityLabel("工作室菜单")
    }

    private func studioHeader(host: String) -> some View {
        let status = client.effectiveStudioStatus
        let onlineColor: Color = client.isStudioDemoMode
            ? SLMistPalette.working
            : (status.alive ? SLMistPalette.online : SLMistPalette.tertiaryInk)
        let metaText = client.isStudioDemoMode ? "离线演示 · \(status.ticket)" : "\(host) · \(status.ticket)"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("SL 工作室")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Circle().fill(onlineColor).frame(width: 6, height: 6)
                }
                Text(metaText)
                    .font(.caption2.weight(.medium).monospacedDigit())
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .truncationMode(.middle)
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.leading, 4)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                SLChromeIconButton(symbol: "rectangle.landscape.rotate", label: "切换横屏") {
                    requestOrientation(landscape: true)
                }
                .accessibilityIdentifier("studio-orientation-toggle")

                studioOverflowMenu
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(SLMistPalette.ink)
                    .frame(width: 38, height: 38)
                    .overlay { Circle().strokeBorder(SLMistPalette.iconRingStroke, lineWidth: 1) }

                Button {
                    client.disconnect()
                } label: {
                    Text("结束")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(SLMistPalette.danger)
                        .padding(.horizontal, 13)
                        .frame(minHeight: 38)
                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                }
                .buttonStyle(SLObsidianPressStyle())
            }
        }
        .padding(.top, 2)
    }

    private func studioScene(fillsContainer: Bool, allowsZoom: Bool) -> some View {
        SLStudioStageView(selectedAgent: $client.studioAgent,
                          agentStates: client.agentStates,
                          demo: $studioDemo,
                          fillsContainer: fillsContainer,
                          allowsZoom: allowsZoom) { target in
            switch target {
            case .whiteboard: showBoard = true
            case .computer(let id):
                inputFocused = false
                showBoard = false
                showLog = false
                client.studioAgent = id
                if client.isViewReady, client.slots.contains(where: { $0.slot == id.rawValue && $0.online }) {
                    client.selectSlot(id.rawValue, openVideo: true)
                }
            case .agent(let id):
                openAgentCard(id)
            case .coffeeMachine:
                client.requestWindowList()
            case .beanbag: break
            }
        }
    }

    private var studioPanel: some View {
        VStack(spacing: 8) {
            SLStudioAgentRosterBar(
                selected: client.studioAgent,
                states: client.agentStates,
                statusLabel: { partnerDutyLabel(for: $0) }
            ) { picked in
                selectStudioAgent(picked)
                showLog = false
            }

            SLCeramicPanel(cornerRadius: 28) {
                VStack(spacing: 0) {
                    studioToolbar(client.studioAgent)
                    SLCeramicInsetDivider(horizontalInset: 16)
                    studioFeed
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                }
            }
            .frame(maxHeight: .infinity)

            if let message = client.actionFeedback ?? client.transitionBanner {
                Text(message)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(SLMistPalette.secondaryInk)
            }
            studioControls.padding(.bottom, 4).layoutPriority(1)
        }
    }

    private func studioToolbar(_ agent: StudioAgentID) -> some View {
        let primarySegTitle = agent == .muse ? "团队" : "对话"
        let secondarySegTitle = agent == .muse ? "派单" : "日志"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(agent.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)
                    Text(seatName(for: agent))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                }
                Text(partnerDutyLabel(for: agent))
                    .font(.caption2)
                    .foregroundStyle(SLMistPalette.tertiaryInk)
            }
            .padding(.leading, 4)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                Button { openAgentCard(agent) } label: {
                    Image(systemName: "person.text.rectangle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLMistPalette.ink)
                        .frame(width: 32, height: 30)
                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("伙伴详情")
                .accessibilityIdentifier("studio-partner-card")

                if agent != .muse {
                    windowVideoButton(agent)
                        .labelStyle(.iconOnly)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLMistPalette.ink)
                        .frame(width: 32, height: 30)
                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                }

                SLCeramicSegmentedControl(
                    options: [(false, primarySegTitle), (true, secondarySegTitle)],
                    selection: $showLog
                )
                .accessibilityIdentifier("studio-toggle-log")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private var studioBoard: some View {
        let status = client.effectiveStudioStatus
        return NavigationStack {
            List {
                Section {
                    LabeledContent("单号", value: status.ticket)
                    LabeledContent("阶段", value: status.stage)
                    LabeledContent("在岗伙伴", value: status.activeAgentTitle)
                    LabeledContent("哨兵状态", value: client.isStudioDemoMode ? "离线演示" : (status.alive ? "运行中" : "未在线"))
                    LabeledContent("最近轮询", value: status.lastPollDisplay)
                } header: {
                    Text(client.isStudioDemoMode ? "白板工单进度（离线演示态）" : "白板工单进度")
                } footer: {
                    if client.isStudioDemoMode {
                        Text("当前处于离线演示态（未连接实时哨兵或伴随端返回 demo=true），展示占位进度，不代表实时任务状态。")
                    }
                }

                Section("成员在线状态") {
                    boardRows(inSheet: true)
                }
            }
            .navigationTitle("白板 · 工单进度")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showBoard = false }
                }
            }
        }
    }

    private func boardRows(inSheet: Bool) -> some View {
        let studioSlots = client.slots.filter { StudioAgentID(rawValue: $0.slot) != nil }
        return Group {
            if inSheet {
                ForEach(studioSlots) { slot in
                    Button {
                        selectStudioAgent(StudioAgentID(rawValue: slot.slot) ?? .muse)
                        showBoard = false
                        showLog = false
                    } label: {
                        memberLabel(slot)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                SLCeramicInsetGroup(cornerRadius: 20) {
                    VStack(spacing: 0) {
                        ForEach(Array(studioSlots.enumerated()), id: \.element.id) { idx, slot in
                            Button {
                                selectStudioAgent(StudioAgentID(rawValue: slot.slot) ?? .muse)
                                showBoard = false
                                showLog = false
                            } label: {
                                memberInsetRow(slot)
                            }
                            .buttonStyle(.plain)
                            if idx < studioSlots.count - 1 {
                                SLCeramicInsetDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    private func memberInsetRow(_ slot: RemoteAgentSlot) -> some View {
        let color: Color = slot.online
            ? (slot.activeOutput ? SLMistPalette.working : SLMistPalette.online)
            : SLMistPalette.tertiaryInk.opacity(0.45)
        let seat: String = StudioAgentID(rawValue: slot.slot).map { seatName(for: $0) } ?? ""
        let statusText: String = client.dispatchStatus[slot.slot]?.rawValue ?? slot.onlineStatus
        return HStack(spacing: 10) {
            Circle()
                .fill(color)
                .frame(width: 6.5, height: 6.5)
            Text(slot.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(SLMistPalette.ink)
                .lineLimit(1)
            if !seat.isEmpty {
                Text(seat)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(SLMistPalette.ceramicGrey, in: Capsule())
            }
            Spacer(minLength: 6)
            Text(statusText)
                .font(.caption.weight(.medium))
                .foregroundStyle(SLMistPalette.secondaryInk)
                .lineLimit(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(SLMistPalette.tertiaryInk)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func memberLabel(_ slot: RemoteAgentSlot) -> some View {
        let color: Color = slot.online ? (slot.activeOutput ? SLMistPalette.working : SLMistPalette.online) : SLMistPalette.tertiaryInk.opacity(0.45)
        let seat: String = StudioAgentID(rawValue: slot.slot).map { seatName(for: $0) } ?? ""
        return HStack(spacing: 11) {
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
            Text(slot.name)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(SLMistPalette.ink)
            if !seat.isEmpty {
                Text(seat)
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.tertiaryInk)
            }
            Spacer(minLength: 0)
            if let status = client.dispatchStatus[slot.slot] {
                Text(status.rawValue)
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.secondaryInk)
            } else {
                Text(slot.onlineStatus)
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.secondaryInk)
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.medium))
                .foregroundStyle(SLMistPalette.tertiaryInk)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var studioFeed: some View {
        let id = client.studioAgent
        let lines = client.history[id] ?? []
        let output = client.output[id] ?? ""
        let messages = client.conversations[id]
        let hasTranscript = !output.isEmpty || !lines.isEmpty || !(messages?.isEmpty ?? true)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    if id == .muse {
                        dispatchFeed
                    } else if showLog {
                        studioLog(id, output: output)
                    } else if !hasTranscript {
                        SLStudioEmptyState(
                            agentTitle: id.title,
                            seatLabel: seatName(for: id),
                            dutyLabel: partnerDutyLabel(for: id),
                            onInspect: { openAgentCard(id) },
                            onOpenBoard: { showBoard = true }
                        )
                    } else {
                        StudioTranscript(agent: id.title, output: messages == nil ? output : "",
                                         sent: lines.filter(\.sent).map(\.text), messages: messages)
                            .equatable()
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .font(showLog ? .callout.monospaced() : .body)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .slSoftScrollEdgeEffect()
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor((id == .muse || !hasTranscript) ? .top : .bottom)
            .onChange(of: output) { _, _ in
                if showLog || messages == nil { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: messages?.count) { _, _ in
                if !showLog { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: lines.last?.id) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
        .id(id)
    }

    @ViewBuilder
    private var dispatchFeed: some View {
        if showLog {
            let entries: [(String, StudioLine)] = StudioAgentID.allCases
                .filter { $0 != .muse }
                .flatMap { member in
                    (client.history[member] ?? []).filter { !$0.sent }.map { (member.title, $0) }
                }
            SLCeramicInsetGroup(cornerRadius: 20) {
                if entries.isEmpty {
                    Text("暂无派单记录")
                        .font(.footnote)
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                        .frame(maxWidth: .infinity, minHeight: 56)
                } else {
                    VStack(spacing: 0) {
                        ForEach(entries.indices, id: \.self) { idx in
                            let item = entries[idx]
                            HStack(spacing: 8) {
                                Text(item.0)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SLMistPalette.ink)
                                Text(verbatim: item.1.text)
                                    .font(.footnote)
                                    .foregroundStyle(SLMistPalette.secondaryInk)
                                    .lineLimit(2)
                                Spacer(minLength: 4)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                            if idx < entries.count - 1 {
                                SLCeramicInsetDivider()
                            }
                        }
                    }
                }
            }
        } else {
            boardRows(inSheet: false)
        }
    }

    @ViewBuilder
    private func studioLog(_ id: StudioAgentID, output: String) -> some View {
        ForEach(client.history[id] ?? []) { line in
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(line.sent ? "我" : id.title)
                    Text(line.time, style: .time)
                }.font(.caption).foregroundStyle(.secondary)
                Text(verbatim: line.text)
            }
        }
        Text("\(id.title) · 原始日志")
            .font(.caption).foregroundStyle(.secondary)
        if !output.isEmpty {
            Text(verbatim: output)
        } else {
            Text("暂无可读文字").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var studioControls: some View {
        let agent = client.studioAgent
        let slot = agent.rawValue
        VStack(spacing: 6) {
            if !client.isViewReady {
                studioStatusPill(client.isSelectingWindow ? "正在确认输入目标…" : "正在同步工作室…")
            } else if agent == .muse {
                SLRemoteAction(title: "查看派单状态", symbol: "list.bullet.rectangle") { showBoard = true }
            } else if client.slots.first(where: { $0.slot == slot })?.online != true {
                studioStatusPill("\(agent.title) 离线 · 可点击舞台互动或切换其他伙伴")
            } else if client.lockedSlot != slot {
                if client.controlEnabled {
                    SLRemoteAction(title: "连接 \(agent.title) 输入", symbol: "keyboard") { client.selectSlot(slot) }
                } else {
                    studioStatusPill("只读 · 在电脑端开启操控后可输入")
                }
            } else {
                if let status = client.dispatchStatus[slot] { receiptBar(status, darkSurface: false) }
                if client.inputPaused && client.controlEnabled {
                    SLRemoteAction(title: "恢复操控", symbol: "cursorarrow") { client.resumeInput() }
                } else if !client.controlEnabled || client.lockedManualOnly {
                    studioStatusPill("只读模式")
                } else {
                    inputBar(darkSurface: false)
                }
            }
        }.frame(maxWidth: .infinity, minHeight: 44)
    }

    private func studioStatusPill(_ text: String) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(SLMistPalette.tertiaryInk.opacity(0.6))
                .frame(width: 6, height: 6)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(SLMistPalette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(SLMistPalette.ceramicGrey, in: Capsule())
    }
}

private struct RemotePortraitTelemetryCapsule: View {
    @ObservedObject var telemetry: RemoteTelemetry
    let isViewReady: Bool
    let isSelectingWindow: Bool
    let fallbackLabel: String

    private var telemetryText: String {
        var parts: [String] = []
        if telemetry.videoFPS > 0 && !isSelectingWindow {
            parts.append("\(telemetry.videoFPS) FPS")
        }
        if let rtt = telemetry.rttMs {
            parts.append("\(rtt) ms")
        }
        return parts.isEmpty ? fallbackLabel : parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isViewReady ? SLMistPalette.online : SLMistPalette.working)
                .frame(width: 6, height: 6)
            Text(telemetryText)
                .font(.caption.weight(.medium).monospacedDigit())
                .foregroundStyle(SLMistPalette.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(SLMistPalette.ceramicGrey, in: Capsule())
        .accessibilityIdentifier("remote-video-status")
    }
}

private struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onDenied: () -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController(); vc.onCode = onCode; vc.onDenied = onDenied; return vc
    }

    func updateUIViewController(_ uiViewController: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        var onDenied: (() -> Void)?
        private let session = AVCaptureSession()
        private let captureQueue = DispatchQueue(label: "sl.remote.scanner")
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var fired = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, !self.fired else { return }
                    if granted { self.startCapture() } else { self.onDenied?() }
                }
            }
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer?.frame = view.bounds
        }

        private func startCapture() {
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { onDenied?(); return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { onDenied?(); return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            preview.frame = view.bounds
            view.layer.addSublayer(preview)
            self.previewLayer = preview
            captureQueue.async { [session] in session.startRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !fired,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue else { return }
            fired = true
            captureQueue.async { [session] in session.stopRunning() }
            onCode?(value)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            fired = true
            captureQueue.async { [session] in session.stopRunning() }
        }
    }
}
