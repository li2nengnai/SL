import SwiftUI
import Combine
import UserNotifications
import AVFoundation
import ImageIO
import CryptoKit
import QuartzCore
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

private struct RemoteSlotDTO: Decodable {
    let slot: String
    let name: String
    let online: Bool
    let manual_only: Bool?
    let active_output: Bool?
    let collapse_when_offline: Bool?
}

private struct RemotePacket: Decodable {
    let capabilities: [String]?
    let req_id: String?
    let pasted: Bool?
    let type: String
    let ok: Bool?
    let state: String?
    let desktop_state: String?
    let sid: String?
    let seq: Int?
    let w: Int?
    let h: Int?
    let ver: Int?
    let host: String?
    let code: String?
    let reason: String?
    let nonce: String?
    let host_fp: String?
    let trusted: Bool?
    let hq: Bool?
    let ts: Double?
    let data: String?
    let slot: String?
    let name: String?
    let locked_slot: String?
    let manual_only: Bool?
    let narrow_applied: Bool?
    let control_enabled: Bool?
    let slots: [RemoteSlotDTO]?
    let text: String?
    let sha256: String?
    let utf8_bytes: Int?
    let char_count: Int?
    let preview: String?
    let truncated: Bool?
    let auto_enter_applied: Bool?
}

/// Isolated telemetry observable so high-frequency FPS/RTT updates only redraw the tiny HUD label.
@MainActor
final class RemoteTelemetry: ObservableObject {
    @Published var rttMs: Int?
    @Published var currentFps: Double = 0
}

private enum QueuedRemoteFramePayload: Sendable {
    case binary(data: Data, payloadStart: Int, fullSize: CGSize, rect: CGRect?, hqStill: Bool)
    case legacyJSON(b64: String, hqStill: Bool)
}

private struct QueuedRemoteFrame: Sendable {
    let ver: Int
    let seq: Int
    let payload: QueuedRemoteFramePayload

    var isFullFrame: Bool {
        switch payload {
        case .binary(_, _, _, let rect, _): return rect == nil
        case .legacyJSON: return true
        }
    }
}

/// Bounded decode queue: full frames supersede stale queued frames while delta tiles stay strictly ordered.
private struct RemoteFrameDecodeQueue {
    private(set) var items: [QueuedRemoteFrame] = []
    private(set) var highestQueuedSeq: Int = 0
    private(set) var droppedCount: Int = 0

    var isEmpty: Bool { items.isEmpty }

    @discardableResult
    mutating func enqueue(_ item: QueuedRemoteFrame, minSeq: Int) -> Bool {
        let floorSeq = max(minSeq, highestQueuedSeq)
        guard item.seq > floorSeq else { return false }
        if item.isFullFrame, !items.isEmpty {
            droppedCount += items.count
            items.removeAll(keepingCapacity: true)
        }
        items.append(item)
        highestQueuedSeq = item.seq
        return true
    }

    mutating func popNext() -> QueuedRemoteFrame? {
        guard !items.isEmpty else { return nil }
        return items.removeFirst()
    }

    mutating func removeAll() {
        items.removeAll(keepingCapacity: false)
        highestQueuedSeq = 0
    }
}

/// Reusable offscreen CGContext for SLF2 tile compositing; avoids reallocating & redrawing the full canvas per tile.
private final class RemoteTileCompositor: @unchecked Sendable {
    private let lock = NSLock()
    private var context: CGContext?
    private var canvasWidth: Int = 0
    private var canvasHeight: Int = 0
    private var lastOutputToken: UInt64 = 0
    private var nextToken: UInt64 = 1

    func markFullFrame() {
        lock.lock()
        lastOutputToken = 0
        lock.unlock()
    }

    func reset() {
        lock.lock()
        context = nil
        canvasWidth = 0
        canvasHeight = 0
        lastOutputToken = 0
        lock.unlock()
    }

    func composite(
        tile: CGImage,
        rect: CGRect,
        fullSize: CGSize,
        base: UIImage,
        baseToken: UInt64
    ) -> (image: UIImage, token: UInt64, reusedCanvas: Bool)? {
        let width = Int(fullSize.width)
        let height = Int(fullSize.height)
        guard width > 0, height > 0, let baseCG = base.cgImage else { return nil }

        lock.lock()
        defer { lock.unlock() }

        let canReuseExistingPixels: Bool
        if context != nil, canvasWidth == width, canvasHeight == height {
            canReuseExistingPixels = (baseToken != 0 && baseToken == lastOutputToken)
        } else {
            let bitmapInfo = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            guard let created = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: bitmapInfo
            ) else { return nil }
            created.interpolationQuality = .high
            context = created
            canvasWidth = width
            canvasHeight = height
            canReuseExistingPixels = false
        }

        guard let ctx = context else { return nil }
        if !canReuseExistingPixels {
            ctx.draw(baseCG, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        // SLF2 rect uses top-left origin; CoreGraphics bitmap context uses bottom-left origin.
        let cgRect = CGRect(
            x: rect.origin.x,
            y: CGFloat(height) - rect.origin.y - rect.size.height,
            width: rect.size.width,
            height: rect.size.height
        )
        ctx.draw(tile, in: cgRect)
        guard let composed = ctx.makeImage() else { return nil }

        let token = nextToken
        nextToken &+= 1
        if nextToken == 0 { nextToken = 1 }
        lastOutputToken = token
        return (UIImage(cgImage: composed), token, canReuseExistingPixels)
    }
}

/// Zero-diff GPU-backed CALayer surface for 30-60fps remote frames (avoids per-frame SwiftUI view-tree diff).
@MainActor
final class RemoteFrameSurface {
    private weak var layer: CALayer?
    private(set) var currentImage: UIImage?

    func attach(_ layer: CALayer) {
        self.layer = layer
        layer.contentsGravity = .resizeAspect
        layer.magnificationFilter = .linear
        layer.minificationFilter = .trilinear
        layer.drawsAsynchronously = true
        apply(currentImage, to: layer)
    }

    func setImage(_ image: UIImage?) {
        currentImage = image
        if let layer {
            apply(image, to: layer)
        }
    }

    private func apply(_ image: UIImage?, to layer: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image?.cgImage
        CATransaction.commit()
    }
}

private struct RemoteTelemetryLabel: View {
    @ObservedObject var telemetry: RemoteTelemetry
    let isHighQualityStill: Bool

    var body: some View {
        let rttTxt = telemetry.rttMs.map { "\($0)ms" } ?? "—"
        let fpsTxt = String(format: "%.0ffps", max(0, telemetry.currentFps))
        let hqTxt = isHighQualityStill ? "·高清" : ""
        Text("\(rttTxt)·\(fpsTxt)\(hqTxt)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Color(red: 0.576, green: 0.639, blue: 0.706))
            .fixedSize(horizontal: true, vertical: false)
    }
}

private struct RemoteFrameCanvasView: UIViewRepresentable {
    let surface: RemoteFrameSurface
    let fallbackImage: UIImage?

    func makeUIView(context: Context) -> CanvasHostView {
        let v = CanvasHostView()
        v.backgroundColor = .clear
        v.isOpaque = false
        v.contentMode = .scaleAspectFit
        surface.attach(v.layer)
        if surface.currentImage == nil, let fallbackImage {
            surface.setImage(fallbackImage)
        }
        return v
    }

    func updateUIView(_ uiView: CanvasHostView, context: Context) {
        if surface.currentImage == nil, let fallbackImage {
            surface.setImage(fallbackImage)
        }
    }

    final class CanvasHostView: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            layer.contentsGravity = .resizeAspect
        }
    }
}

@MainActor
final class RemoteClient: NSObject, ObservableObject {
    private static var cachedPendingSaveRecord: TrustedHostRecord?

    let frameSurface = RemoteFrameSurface()
    let telemetry = RemoteTelemetry()
    @Published private(set) var stage: RemoteStage = .disconnected
    @Published private(set) var trustedHost: TrustedHostRecord?
    @Published private(set) var keychainError: String?
    @Published private(set) var pendingSaveRecord: TrustedHostRecord?
    @Published private(set) var diagnostic = RemoteDiagnostic()
    private(set) var frameImage: UIImage?
    private var frameCompositorToken: UInt64 = 0
    @Published private(set) var frameSize: CGSize = .zero
    private(set) var frameSeq: Int = 0
    @Published private(set) var hasDecodedFirstFrame = false
    @Published private(set) var needsRepair = false
    private(set) var rttMs: Int? {
        get { telemetry.rttMs }
        set {
            if telemetry.rttMs != newValue {
                telemetry.rttMs = newValue
            }
        }
    }
    private(set) var currentFps: Double {
        get { telemetry.currentFps }
        set {
            if telemetry.currentFps != newValue {
                telemetry.currentFps = newValue
            }
        }
    }
    @Published private(set) var isHighQualityStill = false
    private var lastFpsPublishAt: Date = .distantPast
    private var lastDecodeMs: Double = 0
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

    private enum PasteSource { case draft, phone, computer }
    private var identifiesPastes = false
    private var pendingPaste: (id: String, enter: Bool, slot: String, source: PasteSource, text: String, sourceText: String, digest: String, started: Date)?
    @Published private(set) var transitionBanner: String?
    @Published private(set) var actionFeedback: String?
    @Published private(set) var slotSnapshots: [String: UIImage] = [:]
    @Published private(set) var cachedBackgroundFrame: UIImage?
    @Published private(set) var isSilentReconnecting: Bool = false
    @Published private(set) var activeRouteLabel: String = ""

    var pendingInitialSlot: String?
    var pendingPullClipboard: Bool = false

    private var frameTimestamps: [Date] = []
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
    private var selectingSlot: String?
    @Published private(set) var dispatchStatus: [String: SLDispatch.Status] = [:]

    private var dispatches: [SLDispatch] {
        slots.compactMap { slot -> SLDispatch? in
            guard slot.slot != "full_screen", slot.activeOutput || dispatchStatus[slot.slot] != nil else { return nil }
            let status = dispatchStatus[slot.slot] ?? (slot.activeOutput ? .running : .ready)
            return SLDispatch(id: slot.slot, name: String(slot.name.prefix(12)), status: status)
        }.prefix(5).sorted { $0.status.needsAttention && !$1.status.needsAttention }
    }
    private var pendingFallbackEndpoints: [(url: URL, label: String)] = []
    private var activeFpBytes: Data?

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
    private var frameDecodeTask: Task<Void, Never>?
    private var frameDecodeGeneration: UInt64 = 0
    private var pendingFrames = RemoteFrameDecodeQueue()
    private let tileCompositor = RemoteTileCompositor()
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
        autoReconnectTask?.cancel()
        autoReconnectTask = nil
        autoReconnectAttempts = 0
        clearFrameAndSocket()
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

    func connectTrustedHost(silentResume: Bool = false) {
        guard let rec = pendingSaveRecord ?? trustedHost,
              let fpBytes = Data(hexString: rec.fp), fpBytes.count == 32 else {
            isSilentReconnecting = false
            cachedBackgroundFrame = nil
            needsRepair = true
            recordTerminalError(domain: "SLRemote", code: "invalid_saved_host", reason: "已保存的电脑记录无效，请重新配对。")
            return
        }
        let candidates = Self.orderedCandidates(for: rec)
        guard let first = candidates.first else {
            isSilentReconnecting = false
            cachedBackgroundFrame = nil
            needsRepair = true
            recordTerminalError(domain: "SLRemote", code: "invalid_saved_host", reason: "已保存的电脑地址无效，请检查双地址设置或重新配对。")
            return
        }
        if !silentResume {
            autoReconnectTask?.cancel()
            autoReconnectTask = nil
            autoReconnectAttempts = 0
        }
        isPairingFlow = false
        needsRepair = false
        isSilentReconnecting = silentResume
        activeFpBytes = fpBytes
        pendingFallbackEndpoints = Array(candidates.dropFirst())
        activeRouteLabel = first.label
        startConnection(
            url: first.url,
            host: rec.host,
            fpHex: rec.fp,
            fpBytes: fpBytes,
            code: "已配对",
            pairToken: nil,
            preserveCachedFrame: silentResume
        )
    }

    func updateDualEndpoints(lanRaw: String, wanRaw: String) -> String? {
        guard var rec = trustedHost else { return "尚未配对电脑。" }
        let lanClean = lanRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let wanClean = wanRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        var newLan: String? = nil
        var newWan: String? = nil
        if !lanClean.isEmpty {
            guard let ep = Self.normalizeEndpointInput(lanClean) else {
                return "局域网地址无效（可填 IP 如 192.168.1.10 或完整 wss://…:47831/ws）。"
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
        let direct = preferDirect ?? (UserDefaults.standard.object(forKey: "sl.preferDirect") as? Bool ?? false)
        let routes = [(directEndpoint(for: rec), "直连"), (rec.wanEp ?? defaultRelayEndpoint, "ECS 中转")]
        var seen = Set<String>()
        let ordered = (direct ? routes : Array(routes.reversed())) + [(rec.ep, "备用地址")]
        return ordered.compactMap { raw, label in
            guard let url = URL(string: raw), isValidRemoteEndpoint(url),
                  seen.insert(url.absoluteString.lowercased()).inserted else { return nil }
            return (url, label)
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        switch phase {
        case .inactive:
            if case .viewOnly = stage, let img = frameImage {
                cachedBackgroundFrame = img
                slotSnapshots[lockedSlot] = img
            }
        case .background:
            isInBackground = true
            switch stage {
            case .scanning, .connecting, .waiting:
                cancelToDisconnected()
            case .viewOnly, .hostStatus, .requestingControl, .controllable:
                inputPaused = true
                rememberResumeWindow()
                syncLiveActivity()
                beginBackgroundKeepAliveTask()
            default:
                break
            }
        case .active:
            let wasBackground = isInBackground
            isInBackground = false
            endBackgroundKeepAliveTask()
            guard wasBackground || suspendedInBackground else {
                cachedBackgroundFrame = nil
                return
            }
            if suspendedInBackground {
                suspendedInBackground = false
                guard pendingSaveRecord != nil || trustedHost != nil, !needsRepair else { return }
                pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot
                connectTrustedHost(silentResume: true)
            } else if let ws = task, ws.state == .running {
                lastInboundAt = Date()
                resumePingAt = lastInboundAt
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
        cachedBackgroundFrame = target == lockedSlot ? frameImage : nil
        if let frameImage { slotSnapshots[lockedSlot] = frameImage }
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
        clearFrameAndSocket(endLiveActivity: false, preserveCachedFrame: true)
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
        let phase: SLRemoteActivityPhase = isInputReady ? .controlling : .viewing
        let state = isInputReady ? "可控操作" : "只读查看中"
        LiveActivityManager.shared.update(
            hostName: host,
            phase: phase,
            connectionState: state,
            agentName: activeName,
            taskProgress: 1.0,
            statusDetail: rttMs.map { "\($0)ms" } ?? "已连接",
            slotId: lockedSlot,
            onlineCount: online,
            completedSlotId: completed?.id,
            completedAgentName: completed?.name,
            dispatches: rows,
            isConnected: true,
            staleAfter: 180
        )
    }

    func releaseCachedFrames() {
        slotSnapshots.removeAll()
        cachedBackgroundFrame = nil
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
              let fpBytes = Data(hexString: invite.fp), fpBytes.count == 32,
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
        activeRouteLabel = endpoint.absoluteString == Self.defaultRelayEndpoint ? "ECS 中转" : "直连"
        startConnection(url: endpoint, host: hostName, fpHex: invite.fp, fpBytes: fpBytes, code: invite.code, pairToken: invite.tok)
    }

    private func startConnection(url: URL, host: String, fpHex: String, fpBytes: Data, code: String, pairToken: String?, preserveCachedFrame: Bool = false) {
        clearFrameAndSocket(endLiveActivity: false, preserveCachedFrame: preserveCachedFrame)
        connectionGeneration &+= 1
        let gen = connectionGeneration
        expectedHost = host
        expectedFpHex = fpHex
        pendingRecordEndpoint = url.absoluteString
        activeCode = code
        connectStartedAt = Date()
        lastInboundAt = connectStartedAt
        hasReceivedServerResponse = false
        sentProof = false
        hasTerminalError = false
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
        let delegate = PinningDelegate(expectedFingerprint: fpBytes)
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
                "bin_frames": true,
                "frame_ack": true,
            ]
        } else {
            clientNonce = Self.randomNonce()
            helloObj = [
                "type": "auth_hello",
                "v": 2,
                "device_id": devId,
                "client_nonce": clientNonce,
                "bin_frames": true,
                "frame_ack": true,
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

        // Probe direct routes briefly, including Tailscale when the phone has no VPN.
        let hasFallback = activeRouteLabel == "直连" && !pendingFallbackEndpoints.isEmpty
        initialBudgetTask = Task { [weak self] in
            if hasFallback {
                try? await Task.sleep(for: .milliseconds(1200))
                guard !Task.isCancelled else { return }
                guard let self, self.connectionGeneration == gen, self.task === ws, !self.hasReceivedServerResponse else { return }
                self.recordTerminalError(domain: "SLTimeout", code: "lan_probe_timeout", reason: "直连超时，正在自动切换 ECS 中转。")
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
                guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                if case .data(let data) = message, data.starts(with: "SLF2".utf8) {
                    self.enqueueBinaryFrame(data, ws: ws, gen: gen)
                } else {
                    self.handleTextOrFrameMessage(message, ws: ws, gen: gen)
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
                    self.refreshFps(at: now)
                    if let paste = self.pendingPaste, now.timeIntervalSince(paste.started) > 12 {
                        self.recordTerminalError(domain: "SLProtocol", code: "paste_timeout", reason: "未收到粘贴回执，请先核对电脑上的内容再重试。")
                        return
                    }
                    if self.failIfWindowTimedOut(at: now) { return }
                    if now.timeIntervalSince(self.resumePingAt ?? self.lastInboundAt) > 12.0 {
                        self.recordTerminalError(domain: "SLHeartbeat", code: "timeout_12s", reason: "与电脑端失去心跳，已安全断开。")
                        return
                    }
                default:
                    break
                }
                if ticks > 0, ticks % 24 == 0, case .viewOnly = self.stage, self.selectingSlot == nil {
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

    private func failIfWindowTimedOut(at now: Date) -> Bool {
        guard let start = windowWaitStartedAt, now.timeIntervalSince(start) > 12 else { return false }
        if selectingSlot != nil {
            recordTerminalError(domain: "SLProtocol", code: "selection_timeout", reason: "电脑未确认目标窗口，请重新连接。")
        } else {
            recordTerminalError(domain: "SLDisplay", code: "first_frame_timeout", reason: "未收到目标窗口首帧，请重新连接。")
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

    private func handleTextOrFrameMessage(_ message: URLSessionWebSocketTask.Message, ws: URLSessionWebSocketTask, gen: UInt64) {
        let rawData: Data?
        switch message {
        case .string(let s): rawData = s.data(using: .utf8)
        case .data(let d): rawData = d
        @unknown default: rawData = nil
        }
        guard let rawData, let pkt = try? JSONDecoder().decode(RemotePacket.self, from: rawData) else { return }
        if pkt.type == "frame" {
            guard case .viewOnly = stage,
                  let sid = pkt.sid, sid == expectedSid,
                  let expVer = expectedVer, let ver = pkt.ver else { return }
            if ver != expVer {
                recordTerminalError(domain: "SLDisplay", code: "ver_changed", reason: "电脑显示区域已变化，请重连。")
                return
            }
            guard let seq = pkt.seq, let b64 = pkt.data else { return }
            let item = QueuedRemoteFrame(ver: ver, seq: seq, payload: .legacyJSON(b64: b64, hqStill: pkt.hq ?? false))
            if pendingFrames.enqueue(item, minSeq: frameSeq) {
                startFrameDecodeLoopIfNeeded(ws: ws, gen: gen)
            }
            return
        }
        handleDecodedPacket(pkt, ws: ws, gen: gen)
    }

    private func handleMessage(_ message: URLSessionWebSocketTask.Message, ws: URLSessionWebSocketTask, gen: UInt64) {
        let rawData: Data?
        switch message {
        case .string(let s): rawData = s.data(using: .utf8)
        case .data(let d): rawData = d
        @unknown default: rawData = nil
        }
        guard let rawData, let pkt = try? JSONDecoder().decode(RemotePacket.self, from: rawData) else { return }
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
                    showIslandDroplet("连接已恢复")
                    syncLiveActivity()
                }
                if resuming, let target = pendingInitialSlot, target != lockedSlot {
                    selectSlot(target)
                }
                if resuming || cachedBackgroundFrame != nil {
                    cachedBackgroundFrame = nil
                }
                if let sentTs = pkt.ts, sentTs > 0, sentTs <= Date().timeIntervalSince1970 * 1000 {
                    let nowMs = Date().timeIntervalSince1970 * 1000
                    rttMs = max(1, Int(nowMs - sentTs))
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
            guard pkt.host_fp == expectedFpHex else {
                needsRepair = true
                recordTerminalError(domain: "SLAuth", code: "host_mismatch", reason: "电脑身份指纹不匹配，需重新配对。")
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
            identifiesPastes = pkt.capabilities?.contains("paste_req_id") == true
            expectedSid = sid
            expectedVer = ver
            let host = pkt.host ?? expectedHost
            let code = pkt.code ?? activeCode
            hasDecodedFirstFrame = false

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
                cachedBackgroundFrame = nil
                resetFrame()
                slotSnapshots.removeAll()
                controlEnabled = false
                clipboardPayload = nil
                diagnostic.stage = label
                diagnostic.elapsedMs = Int(Date().timeIntervalSince(connectStartedAt) * 1000)
                stage = .hostStatus(host: host, desktopState: dstate)
                let phase: SLRemoteActivityPhase = dstate == "awaiting_login" ? .awaitingLogin : .locked
                LiveActivityManager.shared.update(hostName: host, phase: phase, connectionState: label, taskProgress: 1.0, statusDetail: "零抓帧", isConnected: true, staleAfter: 300)
                UIAccessibility.post(notification: .announcement, argument: label)
            } else {
                diagnostic.stage = "等待首帧"
                windowWaitStartedAt = Date()
                controlEnabled = pkt.control_enabled ?? false
                updateWindow(slot: pkt.locked_slot ?? "full_screen", manualOnly: pkt.manual_only)
                stage = .viewOnly(host: host, code: code)
                requestWindowList()
                if let targetSlot = pendingInitialSlot, targetSlot != lockedSlot {
                    resumeTargetSlot = targetSlot
                    selectSlot(targetSlot, narrow: true)
                }
            }

        case "window_list":
            markValidProtocolResponse(ws, gen: gen)
            let previousRows = dispatches
            let previousControl = controlEnabled
            if let list = pkt.slots {
                let updated = list.map {
                    RemoteAgentSlot(
                        slot: $0.slot,
                        name: $0.name,
                        online: $0.online,
                        manualOnly: $0.slot == "gemini" || $0.manual_only == true,
                        activeOutput: $0.active_output ?? false,
                        collapseWhenOffline: $0.collapse_when_offline ?? false
                    )
                }
                if slots != updated { slots = updated }
                for slot in slots where slot.activeOutput && slot.online {
                    switch dispatchStatus[slot.slot] {
                    case .review, .submitted, .pasted: dispatchStatus[slot.slot] = .running
                    default: break
                    }
                }
                let validKeys = Set(switchableSlotSequence() + [lockedSlot, "full_screen"])
                if !slotSnapshots.keys.allSatisfy(validKeys.contains) {
                    slotSnapshots = slotSnapshots.filter { validKeys.contains($0.key) }
                }
            }
            if let ce = pkt.control_enabled, ce != controlEnabled { controlEnabled = ce }
            updateWindowStatus(pkt)
            if hasDecodedFirstFrame, previousRows != dispatches || previousControl != controlEnabled || Date().timeIntervalSince(lastActivityUpdate) > 90 {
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
                windowWaitStartedAt = Date()
                expectedVer = ver
                // The companion keeps its ACK window across display versions.
                if let discardedSeq = invalidatePendingFrames() {
                    sendFrameAck(seq: discardedSeq)
                }
                let prevName = slotDisplayName(lockedSlot)
                let newName = pkt.name ?? slotDisplayName(newSlot)
                updateWindow(slot: newSlot, manualOnly: pkt.manual_only)
                showIslandDroplet("\(prevName) → \(newName)")
                if let queued = pendingInitialSlot, queued != lockedSlot {
                    selectSlot(queued, narrow: true)
                }
            } else if !hasDecodedFirstFrame || pkt.slot == nil {
                recordTerminalError(domain: "SLProtocol", code: "select_failed", reason: Self.mapReason(pkt.reason ?? "select_failed"))
            } else {
                windowWaitStartedAt = nil
                pendingPullClipboard = false
                if pendingInitialSlot == newSlot { pendingInitialSlot = nil }
                showActionFeedback(Self.mapReason(pkt.reason ?? "select_failed"))
            }

        case "control_mode":
            markValidProtocolResponse(ws, gen: gen)
            if let ce = pkt.control_enabled { controlEnabled = ce }
            showActionFeedback(controlEnabled ? "电脑端已开启受控模式" : "电脑端已切回只读模式")
            updateWindowStatus(pkt)
            if hasDecodedFirstFrame { syncLiveActivity() }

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

        case "frame":
            guard case .viewOnly = stage,
                  let sid = pkt.sid, sid == expectedSid,
                  let expVer = expectedVer, let ver = pkt.ver else { return }
            if ver != expVer {
                recordTerminalError(domain: "SLDisplay", code: "ver_changed", reason: "电脑显示区域已变化，请重连。")
                return
            }
            guard let seq = pkt.seq, seq > frameSeq else { return }
            guard let b64 = pkt.data, let imgData = Data(base64Encoded: b64),
                  let image = UIImage(data: imgData),
                  let decoded = Self.renderFrame(imgData, size: image.size, rect: nil, base: nil) else { return }
            applyDecodedFrame(image: decoded, fullSize: image.size, hqStill: pkt.hq ?? false, seq: seq, ws: ws, gen: gen)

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

    @discardableResult
    private func invalidatePendingFrames() -> Int? {
        let receivedSeq = pendingFrames.highestQueuedSeq
        frameDecodeGeneration &+= 1
        frameDecodeTask?.cancel()
        frameDecodeTask = nil
        pendingFrames.removeAll()
        return receivedSeq > frameSeq ? receivedSeq : nil
    }

    private func enqueueBinaryFrame(_ data: Data, ws: URLSessionWebSocketTask, gen: UInt64) {
        guard case .viewOnly = stage, data.count >= 28 else { return }
        func u16(_ off: Int) -> Int { (Int(data[off]) << 8) | Int(data[off + 1]) }
        func u32(_ off: Int) -> Int { (Int(data[off]) << 24) | (Int(data[off + 1]) << 16) | (Int(data[off + 2]) << 8) | Int(data[off + 3]) }

        let flags = data[4]
        let ver = u16(5)
        let seq = u32(7)
        let fullW = u16(11)
        let fullH = u16(13)
        let x = u16(15)
        let y = u16(17)
        let tw = u16(19)
        let th = u16(21)
        let sidLen = Int(data[23])
        guard data.count > 24 + sidLen else { return }
        let sidData = data.subdata(in: 24..<(24 + sidLen))
        guard let sid = String(data: sidData, encoding: .utf8), sid == expectedSid else { return }
        guard let expVer = expectedVer else { return }
        if ver != expVer {
            recordTerminalError(domain: "SLDisplay", code: "ver_changed", reason: "电脑显示区域已变化，请重连。")
            return
        }
        let fullSize = CGSize(width: fullW, height: fullH)
        let rect = flags & 1 == 0 ? CGRect(x: x, y: y, width: tw, height: th) : nil
        let payloadStart = 24 + sidLen
        let item = QueuedRemoteFrame(
            ver: ver,
            seq: seq,
            payload: .binary(data: data, payloadStart: payloadStart, fullSize: fullSize, rect: rect, hqStill: flags & 2 != 0)
        )
        if pendingFrames.enqueue(item, minSeq: frameSeq) {
            startFrameDecodeLoopIfNeeded(ws: ws, gen: gen)
        }
    }

    private func startFrameDecodeLoopIfNeeded(ws: URLSessionWebSocketTask, gen: UInt64) {
        guard frameDecodeTask == nil, !pendingFrames.isEmpty else { return }
        let decodeGen = frameDecodeGeneration
        let compositor = tileCompositor
        frameDecodeTask = Task { [weak self] in
            defer {
                if let self, self.frameDecodeGeneration == decodeGen {
                    self.frameDecodeTask = nil
                    if self.connectionGeneration == gen, self.task === ws, !self.pendingFrames.isEmpty {
                        self.startFrameDecodeLoopIfNeeded(ws: ws, gen: gen)
                    }
                }
            }
            while !Task.isCancelled {
                guard let self,
                      self.connectionGeneration == gen,
                      self.task === ws,
                      self.frameDecodeGeneration == decodeGen else { return }
                guard let item = self.pendingFrames.popNext() else { return }
                guard self.expectedVer == item.ver, item.seq > self.frameSeq else { continue }
                let base = self.frameImage
                let baseToken = self.frameCompositorToken
                let lockedSlot = self.lockedSlot
                let currentHQStill = self.isHighQualityStill

                let decoded: (image: UIImage, fullSize: CGSize, hqStill: Bool, token: UInt64, decodeMs: Double)? = await Task.detached(priority: .userInitiated) {
                    let t0 = CFAbsoluteTimeGetCurrent()
                    switch item.payload {
                    case .binary(let data, let payloadStart, let fullSize, let rect, let hqStill):
                        let upgradeStill = lockedSlot == "full_screen" && currentHQStill && hqStill
                        let slice = data[payloadStart..<data.count]
                        guard let result = Self.renderFrameWithCompositor(
                            slice,
                            size: fullSize,
                            rect: rect,
                            base: base,
                            upgradeStill: upgradeStill,
                            compositor: compositor,
                            baseToken: baseToken
                        ) else { return nil }
                        let dtMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                        return (result.image, fullSize, hqStill, result.token, dtMs)
                    case .legacyJSON(let b64, let hqStill):
                        guard let imgData = Data(base64Encoded: b64),
                              let image = UIImage(data: imgData),
                              let rendered = Self.renderFrame(imgData, size: image.size, rect: nil, base: nil) else { return nil }
                        compositor.markFullFrame()
                        let dtMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                        return (rendered, image.size, hqStill, 0, dtMs)
                    }
                }.value

                guard self.connectionGeneration == gen,
                      self.task === ws,
                      self.frameDecodeGeneration == decodeGen,
                      self.expectedVer == item.ver else { return }
                guard let decoded else {
                    if case .binary = item.payload {
                        self.recordTerminalError(domain: "SLDisplay", code: "invalid_frame", reason: "画面尺寸或增量帧无效，请重连。")
                        return
                    }
                    continue
                }
                self.lastDecodeMs = decoded.decodeMs
                self.applyDecodedFrame(
                    image: decoded.image,
                    fullSize: decoded.fullSize,
                    hqStill: decoded.hqStill,
                    seq: item.seq,
                    ws: ws,
                    gen: gen,
                    compositorToken: decoded.token
                )
            }
        }
    }

    nonisolated private static func renderFrame(_ bytes: Data, size: CGSize, rect: CGRect?, base: UIImage?, upgradeStill: Bool = false) -> UIImage? {
        renderFrameWithCompositor(bytes, size: size, rect: rect, base: base, upgradeStill: upgradeStill, compositor: nil, baseToken: 0)?.image
    }

    nonisolated private static func renderFrameWithCompositor(
        _ bytes: Data,
        size: CGSize,
        rect: CGRect?,
        base: UIImage?,
        upgradeStill: Bool = false,
        compositor: RemoteTileCompositor?,
        baseToken: UInt64
    ) -> (image: UIImage, token: UInt64, reusedCanvas: Bool)? {
        guard size.width > 0, size.height > 0, size.width <= 8192, size.height <= 8192,
              size.width * size.height <= 16_777_216 else { return nil }
        let bounds = CGRect(origin: .zero, size: size)
        if let rect {
            guard let base, !rect.isEmpty, bounds.contains(rect) else { return nil }
            if base.size != size {
                // SLF2 follows a downscaled still with native tiles. The shorter edge rounds to a whole pixel.
                let scale = max(base.size.width, base.size.height) / max(size.width, size.height)
                guard upgradeStill, scale < 1,
                      abs(size.width * scale - base.size.width) <= 0.5,
                      abs(size.height * scale - base.size.height) <= 0.5 else { return nil }
            }
        }
        let expected = rect?.size ?? size
        let srcOpts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(bytes as CFData, srcOpts),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width == Int(expected.width),
              let height = info[kCGImagePropertyPixelHeight] as? Int, height == Int(expected.height),
              let decoded = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        guard let rect, let base else {
            compositor?.markFullFrame()
            return (UIImage(cgImage: decoded), 0, false)
        }
        let activeCompositor = compositor ?? RemoteTileCompositor()
        return activeCompositor.composite(tile: decoded, rect: rect, fullSize: size, base: base, baseToken: baseToken)
    }

    private func applyDecodedFrame(
        image: UIImage,
        fullSize: CGSize,
        hqStill: Bool,
        seq: Int,
        ws: URLSessionWebSocketTask,
        gen: UInt64,
        compositorToken: UInt64 = 0
    ) {
        markValidProtocolResponse(ws, gen: gen)
        // A new socket can stream the desktop before acknowledging the requested window.
        if let target = pendingInitialSlot, target != lockedSlot || selectingSlot != nil {
            sendFrameAck(seq: seq)
            return
        }
        frameImage = image
        frameCompositorToken = compositorToken
        frameSurface.setImage(image)
        frameSeq = seq
        sendFrameAck(seq: seq)
        if frameSize != fullSize { frameSize = fullSize }
        if isHighQualityStill != hqStill { isHighQualityStill = hqStill }

        let now = Date()
        frameTimestamps.append(now)
        refreshFps(at: now)

        if !hasDecodedFirstFrame {
            hasDecodedFirstFrame = true
            autoReconnectAttempts = 0
            if selectingSlot == nil { windowWaitStartedAt = nil }
            pendingInitialSlot = nil
            if pendingPullClipboard {
                pendingPullClipboard = false
                pullClipboardFromComputer()
            }
            if isSilentReconnecting { showIslandDroplet("已恢复 · \(slotDisplayName(lockedSlot))") }
            isSilentReconnecting = false
            cachedBackgroundFrame = nil
            let state = isInputReady ? "可控操作" : "只读查看中"
            diagnostic.stage = "已连接（\(state)）"
            diagnostic.elapsedMs = Int(now.timeIntervalSince(connectStartedAt) * 1000)
            UIAccessibility.post(notification: .announcement, argument: diagnostic.stage)
            syncLiveActivity()
        }
    }

    private func refreshFps(at now: Date) {
        frameTimestamps.removeAll { now.timeIntervalSince($0) > 2.0 }
        guard let latest = frameTimestamps.last else {
            if currentFps != 0 { currentFps = 0 }
            lastFpsPublishAt = now
            return
        }
        if now.timeIntervalSince(latest) > 1.5 {
            if currentFps != 0 { currentFps = 0 }
            lastFpsPublishAt = now
            return
        }
        if frameTimestamps.count >= 2, let first = frameTimestamps.first {
            let span = max(0.25, now.timeIntervalSince(first))
            let fps = Double(frameTimestamps.count - 1) / span
            if currentFps == 0 || now.timeIntervalSince(lastFpsPublishAt) >= 0.25 {
                if abs(fps - currentFps) >= 0.4 || currentFps == 0 {
                    currentFps = fps
                }
                lastFpsPublishAt = now
            }
        }
    }

    private func sendFrameAck(seq: Int) {
        var ack: [String: Any] = ["type": "frame_ack", "seq": seq]
        if let rttMs { ack["rtt_ms"] = rttMs }
        if lastDecodeMs > 0 { ack["decode_ms"] = round(lastDecodeMs * 10) / 10 }
        sendJSON(ack)
    }

    private func recordTerminalError(domain: String, code: String, reason: String) {
        let transportFailure = domain == NSURLErrorDomain || domain == NSPOSIXErrorDomain || domain == "SLHeartbeat"
        if resumePingAt != nil, !isInBackground, transportFailure, !needsRepair,
           pendingSaveRecord != nil || trustedHost != nil {
            pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot
            connectTrustedHost(silentResume: true)
            return
        }
        if (transportFailure || domain == "SLTimeout"),
           !hasReceivedServerResponse, !isPairingFlow, !needsRepair, !pendingFallbackEndpoints.isEmpty, let fpBytes = activeFpBytes {
            let next = pendingFallbackEndpoints.removeFirst()
            activeRouteLabel = next.label
            startConnection(
                url: next.url,
                host: expectedHost,
                fpHex: expectedFpHex,
                fpBytes: fpBytes,
                code: activeCode,
                pairToken: nil,
                preserveCachedFrame: isSilentReconnecting
            )
            return
        }
        if isInBackground && transportFailure && (pendingSaveRecord != nil || trustedHost != nil) && !needsRepair {
            suspendSocketForBackground()
            return
        }
        if hasReceivedServerResponse, !isInBackground, transportFailure, !isPairingFlow, !needsRepair,
           (pendingSaveRecord != nil || trustedHost != nil), autoReconnectAttempts < 2 {
            autoReconnectAttempts += 1
            let attempt = autoReconnectAttempts
            rememberResumeWindow()
            isSilentReconnecting = true
            clearFrameAndSocket(endLiveActivity: false, preserveCachedFrame: true)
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
        cachedBackgroundFrame = nil
        diagnostic.errorDomain = domain
        diagnostic.errorCode = code
        diagnostic.elapsedMs = Int(Date().timeIntervalSince(connectStartedAt) * 1000)
        let finalReason = (domain == NSURLErrorDomain && code == "-1005")
            ? "连接中途断开（-1005），自动重连未恢复，请点重试或确认电脑伴随服务在线。"
            : reason
        let canRetrySameHost = trustedHost != nil && !needsRepair
        if canRetrySameHost, hasDecodedFirstFrame { rememberResumeWindow() }
        if canRetrySameHost { pendingInitialSlot = pendingInitialSlot ?? resumeTargetSlot }
        clearFrameAndSocket(endLiveActivity: !canRetrySameHost)
        if canRetrySameHost {
            let host = expectedHost.isEmpty ? (trustedHost?.host ?? "Windows 电脑") : expectedHost
            LiveActivityManager.shared.update(hostName: host, phase: .connecting, connectionState: "连接中断，可重试", taskProgress: 0.2, statusDetail: "点击重试连接", slotId: pendingInitialSlot ?? "full_screen", retry: true, isConnected: false, staleAfter: 300)
        }
        stage = .failed(reason: finalReason)
        UIAccessibility.post(notification: .announcement, argument: finalReason)
    }

    private func sendStopAndClose(nextStage: RemoteStage, announce: String?) {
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
        clearFrameAndSocket()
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

    func switchableSlotSequence() -> [String] {
        let online = slots.filter { $0.online }.map(\.slot)
        return (online.isEmpty ? slots.filter { !$0.collapseWhenOffline }.map(\.slot) : online) + ["full_screen"]
    }

    func adjacentSlot(direction: Int) -> String? {
        let seq = switchableSlotSequence()
        guard seq.count > 1 else { return nil }
        guard let idx = seq.firstIndex(of: lockedSlot) else { return seq.first }
        let next = (idx + direction + seq.count) % seq.count
        return seq[next]
    }

    func requestWindowList() {
        sendJSON(["type": "window_list_req"])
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

    private func updateWindow(slot: String, manualOnly: Bool?) {
        if slot != lockedSlot {
            resetFrame()
            lockedSlot = slot
            lockedManualOnly = false
        }
        let manual = slot == "gemini" || (manualOnly ?? slots.first { $0.slot == slot }?.manualOnly ?? lockedManualOnly)
        if manual != lockedManualOnly { lockedManualOnly = manual }
    }

    func selectSlot(_ slot: String, narrow: Bool = true) {
        guard case .viewOnly = stage, slot != lockedSlot, selectingSlot == nil,
              hasDecodedFirstFrame || slot == pendingInitialSlot, !isInBackground, resumePingAt == nil else { return }
        selectingSlot = slot
        windowWaitStartedAt = Date()
        if let img = frameImage {
            slotSnapshots[lockedSlot] = img
        }
        sendJSON([
            "type": "select_window",
            "slot": slot,
            "narrow": narrow,
        ])
    }

    func sendPointer(action: String, nx: CGFloat = 0.5, ny: CGFloat = 0.5, deltaY: Int = 0, key: String = "") {
        guard let ver = inputVersion() else { return }
        if lockedManualOnly && action == "key" && key == "enter" {
            showActionFeedback(Self.mapReason("manual_only_no_enter"))
            return
        }
        var body: [String: Any] = [
            "type": "pointer_event",
            "ver": ver,
            "action": action,
            "nx": Double(max(0, min(1, nx))),
            "ny": Double(max(0, min(1, ny))),
        ]
        if deltaY != 0 { body["delta_y"] = deltaY }
        if !key.isEmpty { body["key"] = key }
        sendJSON(body)
    }

    func applyDeepLink(slot: String?, pullClipboard: Bool) {
        let clean = slot?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let target = (clean?.isEmpty == false) ? clean : nil
        if case .viewOnly = stage {
            if let target, target != lockedSlot || selectingSlot != nil {
                pendingPullClipboard = pullClipboard
                pendingInitialSlot = target
                resumeTargetSlot = target == "full_screen" ? nil : target
                selectSlot(target)
            } else if pullClipboard {
                if selectingSlot == nil, hasDecodedFirstFrame, !isInBackground, resumePingAt == nil {
                    pullClipboardFromComputer()
                } else {
                    pendingPullClipboard = true
                }
            }
            return
        }
        pendingInitialSlot = target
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
        guard case .viewOnly = stage, hasDecodedFirstFrame, selectingSlot == nil,
              !isInBackground, resumePingAt == nil else {
            showActionFeedback("请等待目标窗口画面就绪")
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
        guard case .viewOnly = stage, !isInBackground, resumePingAt == nil, selectingSlot == nil, hasDecodedFirstFrame else {
            return false
        }
        return true
    }
    var isInputReady: Bool { isViewReady && controlEnabled && !inputPaused }

    func resumeInput() {
        guard isViewReady, controlEnabled else { return }
        inputPaused = false
        syncLiveActivity()
    }

    private func inputVersion() -> Int? {
        guard isViewReady else {
            showActionFeedback("请等待目标窗口画面就绪")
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

    func sendDraft(autoEnter: Bool = true) {
        sendInstruction(commandDraft, source: .draft, autoEnter: autoEnter)
    }

    private func sendInstruction(_ text: String, source: PasteSource, autoEnter: Bool, sourceText: String? = nil) {
        guard !text.isEmpty, let ver = inputVersion() else { return }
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

    private func showActionFeedback(_ text: String) {
        feedbackTask?.cancel()
        actionFeedback = text
        feedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.actionFeedback = nil
        }
    }

    private func clearFrameAndSocket(endLiveActivity: Bool = true, preserveCachedFrame: Bool = false) {
        if endLiveActivity {
            LiveActivityManager.shared.endAll()
        }
        connectionGeneration &+= 1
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
        resetFrame()
        rttMs = nil
        selectingSlot = nil
        if let paste = pendingPaste { dispatchStatus[paste.slot] = .uncertain }
        pendingPaste = nil
        resumePingAt = nil
        windowWaitStartedAt = nil
        if !preserveCachedFrame {
            inputPaused = false
            slots = RemoteAgentSlot.defaults
            cachedBackgroundFrame = nil
            lockedSlot = "full_screen"
            lockedManualOnly = false
            if endLiveActivity { dispatchStatus.removeAll() }
            slotSnapshots.removeAll()
        }
        controlEnabled = false
        clipboardPayload = nil
        transitionBanner = nil
        actionFeedback = nil
        expectedSid = nil
        expectedVer = nil
    }

    private func resetFrame() {
        invalidatePendingFrames()
        tileCompositor.reset()
        frameImage = nil
        frameCompositorToken = 0
        frameSurface.setImage(nil)
        frameSize = .zero
        frameSeq = 0
        currentFps = 0
        lastFpsPublishAt = .distantPast
        lastDecodeMs = 0
        isHighQualityStill = false
        frameTimestamps.removeAll()
        hasDecodedFirstFrame = false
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
        let lan = "wss://192.168.1.10:47831/ws"
        let wan = "wss://edge.example.com:47831/ws"
        let primary = "wss://100.64.1.2:47831/ws"
        precondition(normalizeEndpointInput(" 192.168.1.10 ") == lan)
        precondition(normalizeEndpointInput("wss://edge.example.com/ws") == wan)
        for bad in ["127.0.0.1", "127.1", "0.0.0.0", "224.1.2.3", "bad..example", "user@edge.example.com",
                    "wss://edge.example.com:443/ws", wan + "?token=x", wan + "#fragment", wan + "/ws"] {
            precondition(normalizeEndpointInput(bad) == nil, bad)
        }
        var host = TrustedHostRecord(host: "test", ep: primary, lanEp: lan, wanEp: wan, fp: "", pairedAt: 1)
        precondition(orderedCandidates(for: host, preferDirect: true).map { $0.url.absoluteString } == [lan, wan, primary])
        precondition(orderedCandidates(for: host, preferDirect: false).map { $0.url.absoluteString } == [wan, lan, primary])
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
        let migratedHost = TrustedHostRecord(host: "test", ep: defaultRelayEndpoint, wanEp: defaultRelayEndpoint, fp: "", pairedAt: 1)
        precondition(orderedCandidates(for: migratedHost, preferDirect: false).first?.url.absoluteString == defaultRelayEndpoint)
        host.lanEp = primary
        precondition(orderedCandidates(for: host, preferDirect: true).map { $0.url.absoluteString } == [primary, wan])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 8, height: 8)
        let base = UIGraphicsImageRenderer(size: size, format: format).image { _ in }
        let tile = CGRect(x: 4, y: 4, width: 4, height: 4)
        let bytes = UIGraphicsImageRenderer(size: tile.size, format: format).jpegData(withCompressionQuality: 1) { _ in }
        precondition(renderFrame(bytes, size: tile.size, rect: nil, base: nil)?.size == tile.size)
        precondition(renderFrame(bytes, size: size, rect: tile, base: base)?.size == size)
        let preview = UIGraphicsImageRenderer(size: tile.size, format: format).image { _ in }
        precondition(renderFrame(bytes, size: size, rect: tile, base: preview, upgradeStill: true)?.size == size)
        precondition(renderFrame(bytes, size: size, rect: tile, base: preview) == nil)
        precondition(renderFrame(bytes, size: CGSize(width: 12, height: 8), rect: tile, base: preview, upgradeStill: true) == nil)
        precondition(renderFrame(bytes, size: size, rect: tile, base: nil) == nil)
        precondition(renderFrame(bytes, size: size, rect: tile.offsetBy(dx: 1, dy: 0), base: base) == nil)
        precondition(renderFrame(bytes, size: size, rect: nil, base: nil) == nil)
        precondition(renderFrame(bytes, size: CGSize(width: 65535, height: 65535), rect: nil, base: nil) == nil)
        let client = RemoteClient()
        let ws = URLSession.shared.webSocketTask(with: URL(string: primary)!)
        client.stage = .connecting(host: "test")
        client.handleMessage(.string(#"{"type":"control_mode","control_enabled":true}"#), ws: ws, gen: 0)
        precondition(!client.controlEnabled && !client.hasReceivedServerResponse)
        client.handleMessage(.string(#"{"type":"welcome","trusted":true,"sid":"test","ver":1,"state":"view_only"}"#), ws: ws, gen: 0)
        precondition(client.diagnostic.errorCode == "invalid_welcome")
        client.hasTerminalError = false
        client.stage = .viewOnly(host: "test", code: "")
        client.expectedVer = 7
        client.controlEnabled = true
        client.hasDecodedFirstFrame = true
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
        client.commandDraft = "one"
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
        client.frameImage = base
        client.selectSlot("gemini")
        client.rememberResumeWindow()
        precondition(client.resumeTargetSlot == "gemini" && client.cachedBackgroundFrame == nil)
        client.selectingSlot = nil
        client.resetFrame()
        client.pendingInitialSlot = "gemini"
        client.selectSlot("gemini")
        client.applyDecodedFrame(image: base, fullSize: size, hqStill: false, seq: 1, ws: ws, gen: 0)
        precondition(client.frameImage == nil && !client.hasDecodedFirstFrame)
        client.handleMessage(.string(#"{"type":"window_selected","slot":"codex","ok":true,"ver":8}"#), ws: ws, gen: 0)
        precondition(client.selectingSlot == "gemini" && client.inputVersion() == nil)
        client.handleMessage(.string(#"{"type":"window_selected","slot":"gemini","ok":true,"ver":9,"manual_only":false}"#), ws: ws, gen: 0)
        precondition(client.lockedManualOnly && !client.hasDecodedFirstFrame && client.inputVersion() == nil)
        precondition(client.commandDraft.isEmpty)
        client.commandDraft = "gemini draft"
        client.handleMessage(pasted, ws: ws, gen: 0)
        precondition(client.commandDraft == "gemini draft" && client.drafts["full_screen"] == nil)
        client.handleMessage(.string(#"{"type":"pong"}"#), ws: ws, gen: 0)
        precondition(client.failIfWindowTimedOut(at: Date().addingTimeInterval(13)))
        precondition(client.diagnostic.errorCode == "first_frame_timeout" && client.task == nil)
        client.updateWindow(slot: "codex", manualOnly: false)
        precondition(!client.lockedManualOnly)
        client.slotSnapshots["codex"] = base
        client.cachedBackgroundFrame = base
        client.releaseCachedFrames()
        precondition(client.slotSnapshots.isEmpty && client.cachedBackgroundFrame == nil)
        client.pendingPullClipboard = true
        client.pendingInitialSlot = "gemini"
        client.cancelToDisconnected()
        precondition(client.pendingInitialSlot == nil && !client.pendingPullClipboard && !client.controlEnabled)
        // #07: Already-open remote deep link, separated pull vs paste, prefix SHA-256 recomputation
        client.stage = .viewOnly(host: "test", code: "")
        client.task = ws
        client.expectedVer = 11
        client.controlEnabled = true
        client.hasDecodedFirstFrame = true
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
        client.hasDecodedFirstFrame = false
        client.applyDeepLink(slot: "dsh", pullClipboard: true)
        precondition(client.selectingSlot == "dsh" && client.pendingPullClipboard)
        client.hasDecodedFirstFrame = true
        client.handleMessage(.string(#"{"type":"window_selected","slot":"dsh","ok":false,"reason":"window_not_found"}"#), ws: ws, gen: 0)
        precondition(client.selectingSlot == nil && !client.pendingPullClipboard && client.pendingPaste == nil)
        // #10: 5-orb and 6-orb >= 16pt net clearance, screen bounds, deadzone cancel, mirrored endpoints
        let allSix = RemoteAgentSlot.defaults.map {
            RemoteAgentSlot(slot: $0.slot, name: $0.name, online: true, manualOnly: $0.manualOnly, activeOutput: false, collapseWhenOffline: false)
        } + [RemoteAgentSlot(slot: "full_screen", name: "全屏", online: true, manualOnly: false, activeOutput: false, collapseWhenOffline: false)]
        for entries in [Array(allSix.prefix(5)), allSix] {
            for mirrored in [false, true] {
                let anchorX: CGFloat = mirrored ? 45 : (393 - 45)
                let offs = entries.indices.map {
                    RemoteArcOrbSwitcher.satelliteOffset(index: $0, total: entries.count, containerWidth: 393, mirrored: mirrored)
                }
                for i in 0..<(offs.count - 1) {
                    let chord = hypot(offs[i + 1].width - offs[i].width, offs[i + 1].height - offs[i].height)
                    precondition(chord - RemoteArcOrbSwitcher.orbDiameter - 1 >= 16.0)
                }
                for off in offs {
                    let cx = anchorX + off.width
                    precondition(cx - RemoteArcOrbSwitcher.orbDiameter / 2 >= 14 && cx + RemoteArcOrbSwitcher.orbDiameter / 2 <= 393 - 14)
                    precondition(off.height <= 1.0)
                }
                precondition(RemoteArcOrbSwitcher.hitTestSlot(translation: CGSize(width: 10, height: -10), entries: entries, containerWidth: 393, mirrored: mirrored) == nil)
                precondition(RemoteArcOrbSwitcher.hitTestSlot(translation: offs.first!, entries: entries, containerWidth: 393, mirrored: mirrored) == entries.first?.slot)
                precondition(RemoteArcOrbSwitcher.hitTestSlot(translation: offs.last!, entries: entries, containerWidth: 393, mirrored: mirrored) == entries.last?.slot)
            }
        }
        // #13: Separate current slot vs completed slot and widget snapshot freshness
        client.stage = .viewOnly(host: "test", code: "")
        client.expectedHost = "test"
        client.lockedSlot = "antigravity"
        client.hasDecodedFirstFrame = true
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
        // #15: Stale FPS decays to 0 when static
        client.frameTimestamps = [now.addingTimeInterval(-0.4), now.addingTimeInterval(-0.2), now]
        client.refreshFps(at: now)
        precondition(client.currentFps > 0)
        client.refreshFps(at: now.addingTimeInterval(2.1))
        precondition(client.currentFps == 0)
        client.hasReceivedServerResponse = false
        client.autoReconnectAttempts = 2
        client.markValidProtocolResponse(ws, gen: 0)
        precondition(client.autoReconnectAttempts == 2)
        client.hasDecodedFirstFrame = false
        client.applyDecodedFrame(image: base, fullSize: size, hqStill: false, seq: 10, ws: ws, gen: 0)
        precondition(client.autoReconnectAttempts == 0)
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
        client.hasDecodedFirstFrame = true
        client.commandDraft = "听写草稿"
        client.sendDraft()
        precondition(client.pendingPaste?.enter == false)
        client.clearFrameAndSocket(endLiveActivity: false, preserveCachedFrame: true)
        precondition(client.dispatchStatus["gemini"] == .uncertain && client.pendingPaste == nil)
        precondition(client.commandDraft == "听写草稿")
        client.cancelToDisconnected()
        // P1-2: decode queue drops superseded full frames, preserves ordered tiles, and rejects stale seqs
        var decodeQueue = RemoteFrameDecodeQueue()
        let fullPayload = QueuedRemoteFramePayload.binary(data: Data(), payloadStart: 0, fullSize: size, rect: nil, hqStill: false)
        let tilePayload = QueuedRemoteFramePayload.binary(data: Data(), payloadStart: 0, fullSize: size, rect: tile, hqStill: true)
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 1, payload: fullPayload), minSeq: 0))
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 2, payload: fullPayload), minSeq: 0))
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 3, payload: fullPayload), minSeq: 0))
        precondition(decodeQueue.items.map(\.seq) == [3] && decodeQueue.droppedCount == 2)
        precondition(!decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 2, payload: fullPayload), minSeq: 0))
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 4, payload: tilePayload), minSeq: 0))
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 5, payload: tilePayload), minSeq: 0))
        precondition(decodeQueue.items.map(\.seq) == [3, 4, 5])
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 1, seq: 6, payload: fullPayload), minSeq: 0))
        precondition(decodeQueue.items.map(\.seq) == [6] && decodeQueue.droppedCount == 5)
        precondition(decodeQueue.popNext()?.seq == 6 && decodeQueue.items.isEmpty)
        // A popped frame may still be decoding when window_selected arrives.
        client.pendingFrames = decodeQueue
        precondition(client.invalidatePendingFrames() == 6)
        precondition(client.invalidatePendingFrames() == nil)
        decodeQueue.removeAll()
        precondition(decodeQueue.enqueue(QueuedRemoteFrame(ver: 2, seq: 1, payload: fullPayload), minSeq: 0))

        // P1-2: RemoteTelemetry isolates FPS/RTT publications from RemoteClient.objectWillChange
        client.stage = .viewOnly(host: "test", code: "")
        client.hasReceivedServerResponse = true
        var clientPubCount = 0
        var telemetryPubCount = 0
        let c1 = client.objectWillChange.sink { _ in clientPubCount += 1 }
        let c2 = client.telemetry.objectWillChange.sink { _ in telemetryPubCount += 1 }
        client.handleTextOrFrameMessage(.string(#"{"type":"pong","ts":1}"#), ws: ws, gen: 0)
        precondition(client.rttMs != nil && telemetryPubCount == 1 && clientPubCount == 0)
        client.currentFps = 30
        client.frameTimestamps = [now.addingTimeInterval(-0.2), now]
        client.refreshFps(at: now.addingTimeInterval(0.3))
        precondition(clientPubCount == 0 && telemetryPubCount >= 2)
        c1.cancel()
        c2.cancel()

        // P1-2: RemoteTileCompositor reuses CGContext across sequential tiles and maps top-left SLF2 rects accurately
        func solidJPEG(_ color: UIColor, size s: CGSize) -> Data {
            UIGraphicsImageRenderer(size: s, format: format).jpegData(withCompressionQuality: 1) { ctx in
                color.setFill()
                ctx.fill(CGRect(origin: .zero, size: s))
            }
        }
        func sampleRGB(_ img: UIImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
            guard let cg = img.cgImage else { return (0, 0, 0) }
            var px: [UInt8] = [0, 0, 0, 0]
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: -x, y: -(cg.height - 1 - y), width: cg.width, height: cg.height))
            return (px[0], px[1], px[2])
        }
        let redBase = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }
        let blueTileBytes = solidJPEG(.blue, size: tile.size)
        let greenTileBytes = solidJPEG(.green, size: tile.size)
        let compositor = RemoteTileCompositor()
        let firstComp = renderFrameWithCompositor(blueTileBytes, size: size, rect: CGRect(x: 4, y: 4, width: 4, height: 4), base: redBase, compositor: compositor, baseToken: 0)!
        precondition(!firstComp.reusedCanvas && firstComp.token != 0)
        let pTL1 = sampleRGB(firstComp.image, x: 1, y: 1)
        let pBR1 = sampleRGB(firstComp.image, x: 6, y: 6)
        precondition(pTL1.r > 200 && pTL1.b < 40 && pBR1.b > 200 && pBR1.r < 40)
        let secondComp = renderFrameWithCompositor(greenTileBytes, size: size, rect: CGRect(x: 0, y: 0, width: 4, height: 4), base: firstComp.image, compositor: compositor, baseToken: firstComp.token)!
        precondition(secondComp.reusedCanvas && secondComp.token != firstComp.token)
        let pTL2 = sampleRGB(secondComp.image, x: 1, y: 1)
        let pBL2 = sampleRGB(secondComp.image, x: 1, y: 6)
        let pBR2 = sampleRGB(secondComp.image, x: 6, y: 6)
        precondition(pTL2.g > 200 && pTL2.r < 40 && pBL2.r > 200 && pBR2.b > 200)
        let afterFull = renderFrameWithCompositor(blueTileBytes, size: size, rect: CGRect(x: 4, y: 4, width: 4, height: 4), base: redBase, compositor: compositor, baseToken: 0)!
        precondition(!afterFull.reusedCanvas)

        ws.cancel()
    }

    func loadDebugDemoWorkbench() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 720, height: 1280)
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors = [UIColor(red: 0.11, green: 0.15, blue: 0.21, alpha: 1).cgColor,
                          UIColor(red: 0.06, green: 0.09, blue: 0.13, alpha: 1).cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor(white: 1, alpha: 0.12).setFill()
            UIBezierPath(roundedRect: CGRect(x: 40, y: 120, width: 640, height: 960), cornerRadius: 24).fill()
        }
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
        hasDecodedFirstFrame = true
        frameImage = img
        frameSurface.setImage(img)
        frameSize = size
        rttMs = 14
        currentFps = 24
        stage = .viewOnly(host: "Sim-PC", code: "")
    }
}
#endif

private final class PinningDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let expectedFingerprint: Data

    init(expectedFingerprint: Data) { self.expectedFingerprint = expectedFingerprint }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let der = SecCertificateCopyData(leaf) as Data
        let digest = Data(SHA256.hash(data: der))
        guard expectedFingerprint.count == 32, constantTimeEqual(digest, expectedFingerprint) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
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
    init?(hexString: String) {
        let clean = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count % 2 == 0 else { return nil }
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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var client: RemoteClient
    @State private var zoom: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var dragStartPan: CGSize = .zero
    @State private var pinchStartZoom: CGFloat = 1.0
    @State private var pinchStartPan: CGSize = .zero
    @State private var confirmForget = false
    @State private var orbExpanded = false
    @State private var ghostSnapshot: UIImage?
    @State private var ghostSplit: CGFloat = 0.5
    @State private var swipeDragX: CGFloat = 0
    @State private var swipeNeighborSlot: String?
    @State private var showComposer = false
    @AppStorage("slReviewAlerts") private var reviewAlerts = false
    @State private var alertPermissionDenied = false
    @State private var reviewSlot: String?
    private var reviewingDraft: Bool { reviewSlot == client.lockedSlot }
    @State private var pasteOnly = false
    @State private var keyboardVisible = false
    @FocusState private var inputFocused: Bool
    @State private var lastScrollDragY: CGFloat = 0
    @State private var showDualAddressSheet = false
    @State private var lanAddressInput = ""
    @State private var wanAddressInput = ""
    @State private var dualAddressError: String?

    private var pageBg: Color { scheme == .dark ? Color(red: 0.067, green: 0.090, blue: 0.125) : Color(red: 0.980, green: 0.976, blue: 0.965) }
    private var mainText: Color { scheme == .dark ? Color(red: 0.910, green: 0.933, blue: 0.957) : Color(red: 0.078, green: 0.094, blue: 0.122) }
    private var subText: Color { scheme == .dark ? Color(red: 0.576, green: 0.639, blue: 0.706) : Color(red: 0.310, green: 0.353, blue: 0.400) }
    private var primaryBtnBg: Color { scheme == .dark ? Color(red: 0.910, green: 0.933, blue: 0.957) : Color(red: 0.078, green: 0.094, blue: 0.122) }
    private var stageBg: Color { Color(red: 0.043, green: 0.063, blue: 0.086) }
    private var viewOnlyAccent: Color { scheme == .dark ? Color(red: 0.494, green: 0.608, blue: 0.710) : Color(red: 0.290, green: 0.396, blue: 0.486) }
    private var waitAccent: Color { scheme == .dark ? Color(red: 0.769, green: 0.643, blue: 0.424) : Color(red: 0.561, green: 0.435, blue: 0.212) }
    private var dangerAccent: Color { scheme == .dark ? Color(red: 0.886, green: 0.573, blue: 0.553) : Color(red: 0.659, green: 0.259, blue: 0.239) }

    var body: some View {
        ZStack {
            switch client.stage {
            case .scanning:
                scannerView
            case .viewOnly(let host, _):
                workbenchView(host: host)
            case .connecting(let host):
                if client.isSilentReconnecting, client.cachedBackgroundFrame != nil {
                    workbenchView(host: host)
                } else {
                    statusCardView(
                        navTitle: "连接我的电脑",
                        icon: "lock.shield",
                        accent: viewOnlyAccent,
                        title: "正在连接「\(host)」…",
                        subtitle: "正在验证电脑身份与设备签名。",
                        actionTitle: "取消连接",
                        isPrimaryAction: false
                    ) { client.cancelToDisconnected() }
                }
            case .waiting(let host, let code):
                statusCardView(
                    navTitle: "等待电脑批准",
                    icon: "clock",
                    accent: waitAccent,
                    title: "等待电脑批准配对 · \(code)",
                    subtitle: "请在「\(host)」核对短码并点击「批准并记住手机」，批准前不展示任何画面。",
                    actionTitle: "取消配对",
                    isPrimaryAction: false
                ) { client.cancelToDisconnected() }
            case .hostStatus(let host, let desktopState):
                let statusTitle = desktopState == "awaiting_login" ? "已连接 · 等待 Windows 登录" : "已连接 · 电脑已锁定"
                statusCardView(
                    navTitle: host,
                    icon: "lock.desktopcomputer",
                    accent: waitAccent,
                    title: statusTitle,
                    subtitle: "已完成设备身份认证，当前未传输任何桌面画面。R2 不支持远程解锁；电脑桌面解锁后将自动显示画面。",
                    actionTitle: "断开连接",
                    isPrimaryAction: false
                ) { client.disconnect(reason: "已主动断开连接") }
            case .ended(let reason):
                let canSaveRetry = client.pendingSaveRecord != nil
                statusCardView(
                    navTitle: "已结束",
                    icon: "wifi.slash",
                    accent: viewOnlyAccent,
                    title: "已结束本次查看",
                    subtitle: reason + " 已清除最后一帧。" + (canSaveRetry ? "\n本机信任待保存，点击下方重试保存，无需重新扫码。" : ""),
                    actionTitle: canSaveRetry ? "重试保存本机信任" : (client.trustedHost != nil && !client.needsRepair ? "连接我的电脑" : "配对电脑"),
                    isPrimaryAction: true
                ) {
                    if canSaveRetry { client.retrySaveTrustedHost() }
                    else if client.trustedHost != nil && !client.needsRepair { client.connectTrustedHost() }
                    else { client.beginPairScan() }
                }
            case .failed(let reason):
                let canSaveRetry = client.pendingSaveRecord != nil
                statusCardView(
                    navTitle: "连接未完成",
                    icon: "exclamationmark.triangle",
                    accent: dangerAccent,
                    title: "未能建立连接",
                    subtitle: reason,
                    actionTitle: canSaveRetry ? "重试保存本机信任" : ((client.trustedHost != nil && !client.needsRepair) ? "重试连接" : "重新配对电脑"),
                    isPrimaryAction: true
                ) {
                    if canSaveRetry { client.retrySaveTrustedHost() }
                    else if client.trustedHost != nil && !client.needsRepair { client.connectTrustedHost() }
                    else { client.beginPairScan() }
                }
            default:
                homeEntryView
            }
        }
        .onChange(of: client.lockedSlot) { _, slot in
            if reviewSlot != slot { reviewSlot = nil }
            inputFocused = false
        }
        .onChange(of: client.stage) { _, newStage in
            switch newStage {
            case .viewOnly: break
            default: reviewSlot = nil
            }
            if client.isSilentReconnecting { return }
            switch newStage {
            case .disconnected, .scanning, .ended, .failed:
                resetViewport()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            client.releaseCachedFrames()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardVisible = true
            orbExpanded = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardVisible = false
        }
        .onChange(of: orbExpanded) { _, expanded in
            if expanded {
                showComposer = false
                inputFocused = false
            }
        }
        .onChange(of: showComposer) { _, open in
            if open { orbExpanded = false }
        }
        .onChange(of: inputFocused) { _, focused in
            if focused { orbExpanded = false }
        }
        .onChange(of: scenePhase) { _, phase in
            client.handleScenePhaseChange(phase)
        }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            if let demo = ProcessInfo.processInfo.environment["SL_CHECK_REMOTE_DEMO"] {
                client.loadDebugDemoWorkbench()
                if demo == "orb" { orbExpanded = true }
                if demo == "review" {
                    client.commandDraft = "请整理本轮测试结果，标出还需要我确认的项目。"
                    reviewSlot = client.lockedSlot
                }
                if demo == "receipts" { showComposer = true }
                return
            }
            #endif
            client.applyDeepLink(slot: initialSlot, pullClipboard: autoPullClipboard)
        }
        .onChange(of: deepLinkNonce) { _, _ in
            client.applyDeepLink(slot: initialSlot, pullClipboard: autoPullClipboard)
        }
        .onDisappear { client.cancelToDisconnected() }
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
                        TextField("例如 192.168.1.10", text: $lanAddressInput)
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
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    private var homeEntryView: some View {
        if client.pendingSaveRecord != nil {
            return AnyView(statusCardView(
                navTitle: "远程电脑",
                icon: "key.fill",
                accent: waitAccent,
                title: "本机信任待保存",
                subtitle: client.keychainError ?? "已批准连接，但写入钥匙串失败。点击下方重试保存，无需重新扫码。",
                actionTitle: "重试保存本机信任",
                isPrimaryAction: true
            ) { client.retrySaveTrustedHost() })
        }
        if client.trustedHost == nil, let kcErr = client.keychainError {
            return AnyView(statusCardView(
                navTitle: "远程电脑",
                icon: "key.fill",
                accent: dangerAccent,
                title: "无法读取本机信任记录",
                subtitle: kcErr,
                actionTitle: "重试读取记录",
                isPrimaryAction: true
            ) { client.reloadTrustedHost() })
        }
        let host = client.trustedHost
        let lastStr: String = {
            guard let ts = host?.lastConnected else { return "已配对 · 尚未完成重连" }
            let fmt = DateFormatter()
            fmt.dateFormat = "MM/dd HH:mm"
            return "上次成功连接：\(fmt.string(from: Date(timeIntervalSince1970: ts)))"
        }()
        let errNote = client.keychainError.map { "\n注意：\($0)" } ?? ""
        let routeSummary: String = {
            guard let h = host else { return "" }
            var parts: [String] = []
            if let lan = h.lanEp, let u = URL(string: lan), let ip = u.host { parts.append("局域网 \(ip)") }
            if let wan = h.wanEp, let u = URL(string: wan), let ip = u.host { parts.append("外网 \(ip)") }
            return parts.isEmpty ? "" : "\n双地址：" + parts.joined(separator: " → ")
        }()
        return AnyView(statusCardView(
            navTitle: "远程电脑",
            icon: host != nil ? "desktopcomputer" : "qrcode.viewfinder",
            accent: viewOnlyAccent,
            title: host != nil ? host!.host : "配对我的电脑",
            subtitle: host != nil
                ? "\(lastStr)\(routeSummary)\n按配置依次尝试连接。局域网直连需要电脑端监听对应地址。\(errNote)"
                : "在家时在电脑端开启「配对这台手机」并扫码批准一次，外出即可一键连接。",
            actionTitle: host != nil ? "连接我的电脑" : "配对电脑",
            isPrimaryAction: true,
            secondaryTitle: host != nil ? "双地址设置（局域网 / 香港 ECS）" : nil,
            secondaryAction: host != nil ? {
                lanAddressInput = host.map { RemoteClient.directEndpoint(for: $0) } ?? RemoteClient.defaultDirectEndpoint
                wanAddressInput = host?.wanEp ?? RemoteClient.defaultRelayEndpoint
                dualAddressError = nil
                showDualAddressSheet = true
            } : nil,
            tertiaryTitle: host != nil ? "忘记这台电脑" : nil,
            tertiaryAction: host != nil ? { confirmForget = true } : nil
        ) {
            if host != nil { client.connectTrustedHost() } else { client.beginPairScan() }
        })
    }

    private func resetViewport() {
        zoom = 1.0; pan = .zero; dragStartPan = .zero
        pinchStartZoom = 1.0; pinchStartPan = .zero
        orbExpanded = false; ghostSnapshot = nil
        swipeDragX = 0; swipeNeighborSlot = nil
        showComposer = false; lastScrollDragY = 0
    }

    private func clampPan(_ proposed: CGSize, container: CGSize, imageSize: CGSize, zoom: CGFloat) -> CGSize {
        let iw = max(imageSize.width, 1), ih = max(imageSize.height, 1)
        let fit = min(container.width / iw, container.height / ih)
        let maxX = max(0, (iw * fit * zoom - container.width) / 2)
        let maxY = max(0, (ih * fit * zoom - container.height) / 2)
        return CGSize(width: min(maxX, max(-maxX, proposed.width)), height: min(maxY, max(-maxY, proposed.height)))
    }

    private func statusCardView(
        navTitle: String,
        icon: String,
        accent: Color,
        title: String,
        subtitle: String,
        actionTitle: String,
        isPrimaryAction: Bool,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        tertiaryTitle: String? = nil,
        tertiaryAction: (() -> Void)? = nil,
        action: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    client.cancelToDisconnected()
                    dismiss()
                } label: {
                    Label("返回", systemImage: "chevron.left")
                        .font(.body.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }.buttonStyle(SoftPress())
                Spacer()
                Text(navTitle).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }.padding(.horizontal, 16)

            ScrollView {
                VStack(spacing: 16) {
                    Spacer(minLength: 40)
                    Image(systemName: icon)
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 56, height: 56)
                        .slGlass(in: RoundedRectangle(cornerRadius: 16), tint: accent.opacity(0.14))
                        .accessibilityHidden(true)
                    Text(title).font(.title3.bold()).foregroundStyle(mainText).multilineTextAlignment(.center)
                    Text(subtitle).font(.subheadline).foregroundStyle(subText).multilineTextAlignment(.center).padding(.horizontal, 28)

                    if case .failed = client.stage, client.diagnostic.target != "—" {
                        DisclosureGroup("连接详情") {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("目标：\(client.diagnostic.target) · 阶段：\(client.diagnostic.stage)")
                                if client.diagnostic.errorDomain != "—" {
                                    Text("错误：\(client.diagnostic.errorDomain) (\(client.diagnostic.errorCode)) · 耗时 \(client.diagnostic.elapsedMs) ms")
                                }
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(subText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 6)
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(subText)
                        .padding(10)
                        .slGlass(in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 24)
                    }
                    Spacer(minLength: 20)
                }.frame(maxWidth: .infinity)
            }

            VStack(spacing: 10) {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.headline).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                        .padding(.horizontal, 16).padding(.vertical, 4).frame(maxWidth: .infinity, minHeight: 54)
                }
                .slGlassButton(prominent: isPrimaryAction)
                .tint(primaryBtnBg)

                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(tertiaryTitle != nil ? viewOnlyAccent : dangerAccent)
                        .frame(minHeight: 44)
                }

                if let tertiaryTitle, let tertiaryAction {
                    Button(tertiaryTitle, action: tertiaryAction)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(dangerAccent)
                        .frame(minHeight: 40)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }.background(pageBg.ignoresSafeArea())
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

    private var inputBar: some View {
        SLGlassGroup(spacing: 8) {
            HStack(alignment: .bottom, spacing: 8) {
                // Left control: explicit separated Pull (from PC) vs Paste (PC or Phone clipboard)
                if let clip = client.clipboardPayload {
                    Button {
                        client.pasteComputerClipboard(autoEnter: false)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.clipboard.fill").font(.caption.weight(.semibold))
                            Text("电脑 \(clip.charCount)字").font(.caption2.weight(.semibold)).lineLimit(1)
                        }
                    }
                    .slGlassButton()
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
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .slGlass(in: Circle(), style: .remote, interactive: true)
                    }
                    .accessibilityLabel("剪贴板取回与粘贴")
                }

                // Center native iOS local-rendered Liquid Glass input capsule (single edit focus)
                HStack(alignment: .bottom, spacing: 2) {
                    TextField(
                        "",
                        text: $client.commandDraft,
                        prompt: Text(
                            client.lockedManualOnly
                                ? "粘贴到 \(client.slotDisplayName(client.lockedSlot))（不回车）"
                                : "向 \(client.slotDisplayName(client.lockedSlot)) 输入…"
                        ).foregroundStyle(Color.white.opacity(0.68)),
                        axis: .vertical
                    )
                    .accessibilityIdentifier("remote-draft")
                    .focused($inputFocused)
                    .lineLimit(1...3)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .tint(.white)
                    .submitLabel(.done)
                    .onSubmit { inputFocused = false }
                    .padding(.leading, 12)
                    .padding(.vertical, 10)

                    Button {
                        reviewDraft(pasteOnly: client.lockedManualOnly)
                    } label: {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonBorderShape(.circle)
                    .slGlassButton(prominent: true)
                    .tint(viewOnlyAccent)
                    .disabled(client.commandDraft.isEmpty)
                    .accessibilityLabel("核对草稿和目标窗口")
                    .accessibilityIdentifier("review-draft")
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .slGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), style: .remote, interactive: true)

                Button {
                    inputFocused = true
                    showComposer = false
                } label: {
                    Image(systemName: "mic")
                        .frame(width: 24, height: 24)
                }
                .buttonBorderShape(.circle)
                .slGlassButton()
                .accessibilityLabel("语音草稿，使用键盘听写")

                // Right: Compact tools toggle (quick keys / scroll / compare)
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                        showComposer.toggle()
                    }
                } label: {
                    Image(systemName: showComposer ? "chevron.down" : "slider.horizontal.3")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                }
                .buttonBorderShape(.circle)
                .slGlassButton(prominent: showComposer)
                .tint(viewOnlyAccent)
                .accessibilityLabel("快捷按键与滚屏")
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .padding(.horizontal, 12).padding(.bottom, 2)
        }
    }

    private func receiptBar(_ status: SLDispatch.Status) -> some View {
        HStack {
            Text(status == .uncertain ? "请核对电脑输入，避免重复发送" : "\(client.slotDisplayName(client.lockedSlot)) · \(status.rawValue)")
                .font(.footnote)
            if status == .uncertain || status == .rejected {
                Button("已核对") { client.resolveDispatch(as: nil) }
                    .slGlassButton()
            } else if status != .sending && status != .done {
                Menu("更新状态") {
                    Button("标为进行中") { client.resolveDispatch(as: .running) }
                    Button("确认已完成") { client.resolveDispatch(as: .done) }
                }
                .slGlassButton()
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 32)
        .slGlass(in: Capsule(), style: .remote, interactive: status.needsAttention)
    }

    private func reviewDraft(pasteOnly: Bool) {
        self.pasteOnly = pasteOnly
        inputFocused = false
        showComposer = false
        reviewSlot = client.lockedSlot
    }

    private var draftReview: some View {
        let manual = pasteOnly || client.lockedManualOnly
        return VStack(alignment: .leading, spacing: 10) {
            Text("核对草稿 · \(client.slotDisplayName(client.lockedSlot))")
                .font(.headline)
            ScrollView {
                Text(verbatim: client.commandDraft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 128)
            SLGlassGroup {
                HStack {
                    Button("继续编辑") {
                        reviewSlot = nil
                        inputFocused = true
                    }.slGlassButton()
                    Spacer()
                    Button(manual ? "确认仅粘贴" : "确认发送并回车") {
                        client.sendDraft(autoEnter: !manual)
                        reviewSlot = nil
                    }
                    .slGlassButton(prominent: true)
                    .disabled(!client.isInputReady || client.commandDraft.isEmpty || client.dispatchStatus[client.lockedSlot] == .sending || client.dispatchStatus[client.lockedSlot] == .uncertain)
                }
            }
        }
        .padding(16)
        .slGlass(in: RoundedRectangle(cornerRadius: 26), style: .remote)
        .padding(.horizontal, 12)
    }

    private func workbenchView(host: String) -> some View {
        GeometryReader { proxy in
            let outerWidth = proxy.size.width
            let imgSize = client.frameSize == .zero ? ((client.frameImage ?? client.cachedBackgroundFrame)?.size ?? CGSize(width: 1280, height: 720)) : client.frameSize
            let swipeProgress = min(1.0, abs(swipeDragX) / max(120, outerWidth * 0.45))
            let canvasScale: CGFloat = reduceMotion ? 1.0 : (1.0 - 0.06 * swipeProgress)
            let canvasCorner: CGFloat = reduceMotion ? 0 : (36.0 * swipeProgress)

            GeometryReader { canvasProxy in
                let container = canvasProxy.size
                ZStack {
                    stageBg.ignoresSafeArea()

                // Adjacent Agent cached snapshot sliding in during horizontal bottom-bar swipe
                if let neighbor = swipeNeighborSlot, abs(swipeDragX) > 4 {
                    let dir: CGFloat = swipeDragX < 0 ? 1 : -1
                    Group {
                        if let snap = client.slotSnapshots[neighbor] {
                            Image(uiImage: snap).resizable().aspectRatio(contentMode: .fit)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "rectangle.stack").font(.title2).foregroundStyle(.white.opacity(0.6))
                                Text(client.slotDisplayName(neighbor)).font(.headline).foregroundStyle(.white)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .slGlass(in: RoundedRectangle(cornerRadius: 36), style: .remote)
                        }
                    }
                    .frame(width: container.width, height: container.height)
                    .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                    .scaleEffect(0.94)
                    .offset(x: dir * (container.width + 18) + swipeDragX)
                    .allowsHitTesting(false)
                }

                // Active workspace stream canvas (GPU-backed CALayer avoids 30-60Hz SwiftUI diff)
                ZStack {
                    if client.hasDecodedFirstFrame || client.cachedBackgroundFrame != nil {
                        RemoteFrameCanvasView(
                            surface: client.frameSurface,
                            fallbackImage: client.cachedBackgroundFrame
                        )
                        .frame(width: container.width, height: container.height)
                        .scaleEffect(zoom).offset(pan)
                        .contentShape(Rectangle())
                        .accessibilityLabel("电脑实时画面")
                        .accessibilityValue(String(format: "缩放 %.1f 倍", zoom))
                            .onTapGesture { loc in
                                guard client.isInputReady, ghostSnapshot == nil, !orbExpanded else { return }
                                let fit = min(container.width / max(imgSize.width, 1), container.height / max(imgSize.height, 1))
                                let dispW = imgSize.width * fit * zoom
                                let dispH = imgSize.height * fit * zoom
                                let left = (container.width - dispW) / 2 + pan.width
                                let top = (container.height - dispH) / 2 + pan.height
                                let nx = (loc.x - left) / max(1, dispW)
                                let ny = (loc.y - top) / max(1, dispH)
                                guard (0...1).contains(nx), (0...1).contains(ny) else { return }
                                client.sendPointer(action: "click", nx: nx, ny: ny)
                            }
                            .gesture(
                                DragGesture()
                                    .onChanged { value in
                                        if zoom <= 1.01, client.isInputReady, client.lockedSlot != "full_screen", ghostSnapshot == nil {
                                            let dy = value.translation.height - lastScrollDragY
                                            if abs(dy) >= 28 {
                                                let steps = Int(dy / 28)
                                                lastScrollDragY += CGFloat(steps) * 28
                                                client.sendPointer(action: "scroll", nx: 0.5, ny: 0.5, deltaY: steps * 120)
                                            }
                                        } else {
                                            pan = clampPan(CGSize(width: dragStartPan.width + value.translation.width, height: dragStartPan.height + value.translation.height), container: container, imageSize: imgSize, zoom: zoom)
                                        }
                                    }
                                    .onEnded { _ in
                                        lastScrollDragY = 0
                                        dragStartPan = pan
                                        pinchStartPan = pan
                                    }
                            )
                                .simultaneousGesture(
                                MagnifyGesture()
                                    .onChanged { value in
                                        guard ghostSnapshot == nil else { return }
                                        let newZoom = min(5.0, max(1.0, pinchStartZoom * value.magnification))
                                        let ratio = newZoom / max(pinchStartZoom, 0.01)
                                        let anchorOffset = CGSize(width: (value.startAnchor.x - 0.5) * container.width, height: (value.startAnchor.y - 0.5) * container.height)
                                        let anchoredPan = CGSize(width: pinchStartPan.width * ratio - anchorOffset.width * (ratio - 1), height: pinchStartPan.height * ratio - anchorOffset.height * (ratio - 1))
                                        zoom = newZoom
                                        pan = clampPan(anchoredPan, container: container, imageSize: imgSize, zoom: newZoom)
                                    }
                                    .onEnded { _ in pinchStartZoom = zoom; pinchStartPan = pan; dragStartPan = pan }
                            )
                    } else {
                        ProgressView("正在接收首帧…").tint(.white).foregroundStyle(Color(red: 0.910, green: 0.933, blue: 0.957))
                    }
                }
                .frame(width: container.width, height: container.height)
                .clipShape(RoundedRectangle(cornerRadius: canvasCorner, style: .continuous))
                .scaleEffect(canvasScale)
                .offset(x: swipeDragX)
                .blur(radius: orbExpanded && !reduceMotion ? 5 : 0)

                // Ghost Compare (Before / Live single-finger light curtain)
                if let snap = ghostSnapshot {
                    RemoteGhostCompareOverlay(snapshot: snap, splitRatio: $ghostSplit) {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            ghostSnapshot = nil
                        }
                    }
                }

                // Dim backdrop when orb satellites are expanded
                if orbExpanded {
                    Color.black.opacity(0.24)
                        .ignoresSafeArea()
                        .onTapGesture {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8)) {
                                orbExpanded = false
                            }
                        }
                }

                // Dynamic Island liquid droplet pull-out banner (0 elements when idle)
                VStack {
                    RemoteIslandDroplet(
                        text: client.transitionBanner,
                        reduceMotion: reduceMotion
                    )
                    .padding(.top, 2)
                    if let fb = client.actionFeedback {
                        Text(fb)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .slGlass(in: Capsule(), style: .clear)
                            .transition(.opacity)
                    }
                    Spacer()
                }
                .allowsHitTesting(false)

                // Primary switcher A: bottom-right liquid orb (hidden cleanly when keyboard/tool strip/compare active)
                let hideOrb = keyboardVisible || inputFocused || showComposer || ghostSnapshot != nil
                if !hideOrb {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            RemoteArcOrbSwitcher(
                                slots: client.slots,
                                currentSlot: client.lockedSlot,
                                isAnyOutputting: client.slots.contains(where: \.activeOutput),
                                reduceMotion: reduceMotion,
                                containerWidth: container.width,
                                isExpanded: $orbExpanded
                            ) { chosenSlot in
                                client.selectSlot(chosenSlot, narrow: true)
                            }
                        }
                        .padding(.trailing, 18)
                        .padding(.bottom, 16)
                    }
                }
                }
                .frame(width: container.width, height: container.height).clipped()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .safeAreaInset(edge: .top) {
                HStack(spacing: 8) {
                    let workbenchWaitAccent = Color(red: 0.769, green: 0.643, blue: 0.424)
                    let statusState: (icon: String, label: String, a11y: String, accent: Color) = {
                        if client.isSilentReconnecting || client.isResumingProbe {
                            return ("arrow.triangle.2.circlepath", "重连中", "当前状态：正在恢复连接", workbenchWaitAccent)
                        }
                        if client.isSelectingWindow {
                            return ("arrow.left.arrow.right", "切窗中", "当前状态：正在切换窗口", workbenchWaitAccent)
                        }
                        if !client.isViewReady {
                            return ("clock", "等待首帧", "当前状态：正在等待画面首帧", workbenchWaitAccent)
                        }
                        if client.isInputReady {
                            return ("cursorarrow.click", "可控", "当前状态：可控", Color(red: 0.494, green: 0.608, blue: 0.710))
                        }
                        return ("eye", "只看", "当前状态：仅可查看", Color(red: 0.494, green: 0.608, blue: 0.710))
                    }()
                    HStack(spacing: 5) {
                        Image(systemName: statusState.icon)
                            .font(.caption.weight(.semibold))
                        Text(statusState.label)
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(statusState.accent)
                    .padding(.horizontal, 10).frame(height: 28)
                    .fixedSize(horizontal: true, vertical: false).layoutPriority(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(statusState.a11y)

                    Text(client.slotDisplayName(client.lockedSlot))
                        .font(.caption.weight(.semibold)).foregroundStyle(.white)
                        .lineLimit(1).truncationMode(.tail).layoutPriority(0)
                    if client.hasDecodedFirstFrame {
                        RemoteTelemetryLabel(telemetry: client.telemetry, isHighQualityStill: client.isHighQualityStill)
                    }
                    Spacer(minLength: 4)
                    Button { client.disconnect() } label: {
                        Text("结束").font(.caption.weight(.semibold)).foregroundStyle(Color(red: 0.886, green: 0.573, blue: 0.553))
                    }.slGlassButton().fixedSize(horizontal: true, vertical: false).layoutPriority(1)
                }
                .padding(.horizontal, 10).frame(minHeight: 36)
                .slGlass(in: Capsule(), style: .clear)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 12).padding(.top, 4)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 6) {
                    if client.inputPaused && client.controlEnabled && client.isViewReady {
                        Button("恢复操控") { client.resumeInput() }
                            .frame(minHeight: 44)
                            .slGlassButton(prominent: true)
                    }
                    if let status = client.dispatchStatus[client.lockedSlot] {
                        receiptBar(status)
                    }
                    if inputFocused {
                        Text("轻点键盘麦克风听写 · 核对后再发送")
                            .font(.caption).padding(.horizontal, 12).padding(.vertical, 6)
                            .slGlass(in: Capsule(), style: .remote)
                    }
                    if reviewingDraft {
                        draftReview
                    } else if showComposer {
                        Button {
                            if reviewAlerts {
                                reviewAlerts = false
                                SLNotifications.clearReviews()
                            } else {
                                Task {
                                    reviewAlerts = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) == true
                                    alertPermissionDenied = !reviewAlerts
                                }
                            }
                        } label: {
                            Label(reviewAlerts ? "关闭待查看通知" : "开启待查看通知", systemImage: reviewAlerts ? "bell.fill" : "bell")
                                .font(.footnote)
                        }
                        .slGlassButton()
                        RemoteCommandComposerBar(
                            manualOnly: client.lockedManualOnly,
                            hasDraft: !client.commandDraft.isEmpty,
                            canGhostCompare: client.frameImage != nil,
                            onPasteOnly: {
                                reviewDraft(pasteOnly: true)
                            },
                            onSafeKey: { key in
                                client.sendPointer(action: "key", key: key)
                            },
                            onScroll: { dy in
                                client.sendPointer(action: "scroll", nx: 0.5, ny: 0.5, deltaY: dy)
                            },
                            onGhostCompare: {
                                if let img = client.frameImage {
                                    ghostSnapshot = img
                                    ghostSplit = 0.5
                                    showComposer = false
                                    orbExpanded = false
                                    inputFocused = false
                                }
                            },
                            onClose: {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                                    showComposer = false
                                }
                            }
                        )
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }

                    if !reviewingDraft { inputBar }

                    // Bottom horizontal swipe rail for one-hand adjacent slot switching
                    if ghostSnapshot == nil && !inputFocused && !keyboardVisible && !reviewingDraft {
                        Capsule()
                            .fill(Color.white.opacity(client.isViewReady && client.switchableSlotSequence().count > 1 ? 0.30 : 0.12))
                            .frame(width: 40, height: 4)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22)
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 12)
                                    .onChanged { val in
                                        guard !orbExpanded, zoom <= 1.01, client.isViewReady,
                                              client.switchableSlotSequence().count > 1 else { return }
                                        let dx = val.translation.width
                                        let dy = val.translation.height
                                        if swipeNeighborSlot == nil && abs(dx) <= abs(dy) * 1.4 { return }
                                        swipeNeighborSlot = client.adjacentSlot(direction: dx < 0 ? 1 : -1)
                                        swipeDragX = dx
                                    }
                                    .onEnded { val in
                                        let neighbor = swipeNeighborSlot
                                        let dx = val.translation.width
                                        let predX = val.predictedEndTranslation.width
                                        let commit = neighbor != nil && (abs(dx) >= outerWidth * 0.28 || abs(predX) >= outerWidth * 0.42)
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.9)) {
                                            swipeDragX = 0
                                            swipeNeighborSlot = nil
                                        }
                                        if commit, let neighbor {
                                            client.selectSlot(neighbor, narrow: true)
                                        }
                                    }
                            )
                            .accessibilityLabel("底部横滑切换窗口")
                            .accessibilityHint("左右滑动切换到相邻 Agent 窗口")
                    }
                }
            }
        }
        .background(stageBg.ignoresSafeArea())
        .preferredColorScheme(.dark)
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
