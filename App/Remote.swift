import SwiftUI
import AVFoundation
import CryptoKit
import Security

enum RemoteStage: Equatable {
    case disconnected
    case scanning
    case waiting(host: String, code: String)
    case viewOnly(host: String, code: String)
    case requestingControl(host: String, code: String)
    case controllable(host: String, code: String)
    case ended(reason: String)
    case failed(reason: String)
}

private struct RemoteInvite: Decodable {
    let v: Int
    let ep: String
    let fp: String
    let tok: String
    let code: String
    let exp: TimeInterval
    let host: String
}

private struct RemotePacket: Decodable {
    let type: String
    let sid: String?
    let seq: Int?
    let w: Int?
    let h: Int?
    let ver: Int?
    let host: String?
    let code: String?
    let reason: String?
    let data: String?
}

@MainActor
final class RemoteClient: NSObject, ObservableObject {
    @Published private(set) var stage: RemoteStage = .disconnected
    @Published private(set) var frameImage: UIImage?
    @Published private(set) var frameSize: CGSize = .zero
    @Published private(set) var frameSeq: Int = 0
    @Published private(set) var hasDecodedFirstFrame = false

    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var connectionGeneration: UInt64 = 0
    private var expectedSid: String?
    private var expectedVer: Int?
    private var expectedHost = ""
    private var activeCode = ""
    private var lastInboundAt = Date()
    private var heartbeatTask: Task<Void, Never>?

    func beginScan() {
        clearFrameAndSocket()
        stage = .scanning
    }

    func reportFailure(_ reason: String) {
        clearFrameAndSocket()
        stage = .failed(reason: reason)
        UIAccessibility.post(notification: .announcement, argument: reason)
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
              invite.v == 1,
              !invite.tok.isEmpty,
              let fpBytes = Data(hexString: invite.fp), fpBytes.count == 32,
              let url = URL(string: invite.ep),
              Self.isValidRemoteEndpoint(url) else {
            reportFailure("二维码格式无效或非局域网/Tailscale 地址。")
            return
        }
        if Date().timeIntervalSince1970 > invite.exp {
            reportFailure("二维码已过期，请在电脑端重新生成。")
            return
        }
        connect(invite: invite, url: url, fpBytes: fpBytes)
    }

    private func connect(invite: RemoteInvite, url: URL, fpBytes: Data) {
        clearFrameAndSocket()
        connectionGeneration &+= 1
        let gen = connectionGeneration
        expectedHost = invite.host.isEmpty ? (url.host ?? "Windows 电脑") : invite.host
        activeCode = invite.code
        lastInboundAt = Date()
        stage = .waiting(host: expectedHost, code: activeCode)

        let config = URLSessionConfiguration.ephemeral
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 6
        let delegate = PinningDelegate(expectedFingerprint: fpBytes)
        let urlSession = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        let ws = urlSession.webSocketTask(with: url)
        self.session = urlSession
        self.task = ws
        ws.resume()

        let hello = ["type": "hello", "v": 1, "token": invite.tok] as [String: Any]
        if let payload = try? JSONSerialization.data(withJSONObject: hello),
           let text = String(data: payload, encoding: .utf8) {
            ws.send(.string(text)) { [weak self] err in
                if let err {
                    Task { @MainActor in
                        guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                        let nsErr = err as NSError
                        let detail = nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorTimedOut
                            ? "连接电脑超时（\(url.host ?? ""):\(url.port ?? 0)），请检查电脑伴随程序是否正在共享且防火墙已放行。"
                            : "未能连接到电脑端（\(url.host ?? ""):\(url.port ?? 0)，错误码 \(nsErr.code)），或证书指纹不匹配。"
                        self.failConnection(detail)
                    }
                }
            }
        }
        startReceiveLoop(ws, gen: gen)
        startHeartbeat(ws, gen: gen)
    }

    private func startReceiveLoop(_ ws: URLSessionWebSocketTask, gen: UInt64) {
        ws.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure:
                Task { @MainActor in
                    guard self.connectionGeneration == gen, self.task === ws else { return }
                    if case .ended = self.stage { return }
                    if case .disconnected = self.stage { return }
                    self.failConnection("连接已中断，请重新扫码。")
                }
            case .success(let message):
                Task { @MainActor in
                    guard self.connectionGeneration == gen, self.task === ws else { return }
                    self.lastInboundAt = Date()
                    self.handleMessage(message)
                    if self.connectionGeneration == gen, self.task === ws {
                        self.startReceiveLoop(ws, gen: gen)
                    }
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
                guard let self, self.connectionGeneration == gen, self.task === ws else { break }
                switch self.stage {
                case .waiting, .viewOnly:
                    if Date().timeIntervalSince(self.lastInboundAt) > 2.4 {
                        self.failConnection("与电脑端失去连接，已安全断开。")
                        return
                    }
                default:
                    break
                }
                if ticks % 3 == 0 {
                    ws.send(.string("{\"type\":\"ping\"}")) { [weak self] err in
                        if err != nil {
                            Task { @MainActor in
                                guard let self, self.connectionGeneration == gen, self.task === ws else { return }
                                self.failConnection("与电脑端失去心跳，已安全断开。")
                            }
                        }
                    }
                }
                ticks += 1
            }
        }
    }

    private func handleMessage(_ message: URLSessionWebSocketTask.Message) {
        let rawData: Data?
        switch message {
        case .string(let s): rawData = s.data(using: .utf8)
        case .data(let d): rawData = d
        @unknown default: rawData = nil
        }
        guard let rawData, let pkt = try? JSONDecoder().decode(RemotePacket.self, from: rawData) else { return }

        switch pkt.type {
        case "welcome":
            guard let sid = pkt.sid, !sid.isEmpty,
                  let ver = pkt.ver, ver > 0 else {
                failConnection("电脑端会话或显示区域版本无效，请重新扫码。")
                return
            }
            expectedSid = sid
            expectedVer = ver
            let host = pkt.host ?? expectedHost
            let code = pkt.code ?? activeCode
            hasDecodedFirstFrame = false
            stage = .viewOnly(host: host, code: code)
        case "frame":
            guard case .viewOnly = stage else { return }
            guard let sid = pkt.sid, sid == expectedSid,
                  let expVer = expectedVer, let ver = pkt.ver else { return }
            if ver != expVer {
                failConnection("电脑端显示区域已变化，请重新扫码。")
                return
            }
            let seq = pkt.seq ?? (frameSeq + 1)
            guard seq > frameSeq else { return }
            guard let b64 = pkt.data, let imgData = Data(base64Encoded: b64),
                  let image = UIImage(data: imgData),
                  image.size.width > 0, image.size.height > 0 else { return }
            frameImage = image
            frameSize = CGSize(width: CGFloat(pkt.w ?? Int(image.size.width)),
                               height: CGFloat(pkt.h ?? Int(image.size.height)))
            frameSeq = seq
            if !hasDecodedFirstFrame {
                hasDecodedFirstFrame = true
                UIAccessibility.post(notification: .announcement, argument: "已连接，仅可查看")
            }
        case "stopped":
            sendStopAndClose(nextStage: .ended(reason: Self.mapReason(pkt.reason ?? "stopped_by_host")),
                             announce: "已断开连接")
        case "error":
            failConnection(Self.mapReason(pkt.reason ?? "rejected"))
        default:
            break
        }
    }

    private func failConnection(_ reason: String) {
        clearFrameAndSocket()
        stage = .failed(reason: reason)
        UIAccessibility.post(notification: .announcement, argument: reason)
    }

    private func sendStopAndClose(nextStage: RemoteStage, announce: String?) {
        if let ws = task {
            ws.send(.string("{\"type\":\"stop\"}")) { _ in }
        }
        clearFrameAndSocket()
        stage = nextStage
        if let announce {
            UIAccessibility.post(notification: .announcement, argument: announce)
        }
    }

    private func clearFrameAndSocket() {
        connectionGeneration &+= 1
        heartbeatTask?.cancel()
        heartbeatTask = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
        frameImage = nil
        frameSize = .zero
        frameSeq = 0
        expectedSid = nil
        expectedVer = nil
        hasDecodedFirstFrame = false
    }

    private static func mapReason(_ code: String) -> String {
        switch code {
        case "expired": return "二维码已过期，请重新扫码。"
        case "reused": return "该一次性二维码已使用，请重新生成。"
        case "busy": return "已有另一台设备正在会话，已拒绝连接。"
        case "rejected": return "电脑端未允许本次连接。"
        case "invalid_token": return "邀请校验失败，请重新扫码。"
        case "stopped_by_host": return "电脑端已停止共享。"
        case "screen_locked": return "电脑已锁屏或进入安全桌面，已停止共享。"
        case "display_changed", "capture_lost": return "电脑显示区域已变化或捕获失效，请重新扫码。"
        default: return "连接未完成（\(code)）。"
        }
    }

    private static func isValidRemoteEndpoint(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "wss",
              let host = url.host, !host.isEmpty else { return false }
        if let port = url.port, !(1...65535).contains(port) { return false }
        if host.hasSuffix(".local") { return true }

        let segs = host.split(separator: ".", omittingEmptySubsequences: false)
        guard segs.count == 4 else { return false }
        var octets: [Int] = []
        octets.reserveCapacity(4)
        for seg in segs {
            guard !seg.isEmpty, seg.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let val = Int(seg), (0...255).contains(val) else {
                return false
            }
            octets.append(val)
        }
        if octets[0] == 10 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        if octets[0] == 100 && (64...127).contains(octets[1]) { return true } // Tailscale CGNAT 100.64.0.0/10
        return false
    }
}

private final class PinningDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let expectedFingerprint: Data

    init(expectedFingerprint: Data) {
        self.expectedFingerprint = expectedFingerprint
    }

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var client = RemoteClient()
    @State private var zoom: CGFloat = 1.0
    @State private var pan: CGSize = .zero
    @State private var dragStartPan: CGSize = .zero
    @State private var pinchStartZoom: CGFloat = 1.0
    @State private var pinchStartPan: CGSize = .zero
    @State private var expanded = false
    @State private var preExpandZoom: CGFloat = 1.0
    @State private var preExpandPan: CGSize = .zero

    private var pageBg: Color { scheme == .dark ? Color(red: 0.067, green: 0.090, blue: 0.125) : Color(red: 0.980, green: 0.976, blue: 0.965) }
    private var mainText: Color { scheme == .dark ? Color(red: 0.910, green: 0.933, blue: 0.957) : Color(red: 0.078, green: 0.094, blue: 0.122) }
    private var subText: Color { scheme == .dark ? Color(red: 0.576, green: 0.639, blue: 0.706) : Color(red: 0.310, green: 0.353, blue: 0.400) }
    private var primaryBtnBg: Color { scheme == .dark ? Color(red: 0.910, green: 0.933, blue: 0.957) : Color(red: 0.078, green: 0.094, blue: 0.122) }
    private var primaryBtnFg: Color { scheme == .dark ? Color(red: 0.078, green: 0.094, blue: 0.122) : .white }
    private var stageBg: Color { Color(red: 0.043, green: 0.063, blue: 0.086) }
    private var glassStroke: Color { Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.14) }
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
            case .waiting(let host, let code):
                statusCardView(
                    navTitle: "等待电脑确认",
                    icon: "clock",
                    accent: waitAccent,
                    title: "等待电脑确认 · \(code)",
                    subtitle: "请在「\(host)」的确认窗口允许只看，确认前不展示任何桌面画面。",
                    actionTitle: "取消连接",
                    isPrimaryAction: false
                ) { client.cancelToDisconnected() }
            case .ended(let reason):
                statusCardView(
                    navTitle: "已断开",
                    icon: "wifi.slash",
                    accent: viewOnlyAccent,
                    title: "已断开远程连接",
                    subtitle: reason + " 已清除最后一帧，如需继续请重新扫码。",
                    actionTitle: "重新扫码连接",
                    isPrimaryAction: true
                ) { client.beginScan() }
            case .failed(let reason):
                statusCardView(
                    navTitle: "连接未完成",
                    icon: "exclamationmark.triangle",
                    accent: dangerAccent,
                    title: "未能建立只读连接",
                    subtitle: reason,
                    actionTitle: "重新扫码连接",
                    isPrimaryAction: true
                ) { client.beginScan() }
            default:
                statusCardView(
                    navTitle: "远程电脑",
                    icon: "display",
                    accent: viewOnlyAccent,
                    title: "只读查看 Windows 桌面",
                    subtitle: "扫描电脑端伴随程序的一次性二维码，经本机允许后实时查看画面（R2 只读阶段不启用输入）。",
                    actionTitle: "扫码连接电脑",
                    isPrimaryAction: true
                ) { client.beginScan() }
            }
        }
        .onChange(of: client.stage) { _, newStage in
            switch newStage {
            case .disconnected, .scanning, .ended, .failed:
                resetViewport()
            default:
                break
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                switch client.stage {
                case .scanning:
                    client.cancelToDisconnected()
                case .waiting, .viewOnly, .requestingControl, .controllable:
                    client.disconnect(reason: "应用切到后台，已自动停止查看。")
                default:
                    break
                }
            }
        }
        .onDisappear {
            client.cancelToDisconnected()
        }
    }

    private func resetViewport() {
        zoom = 1.0
        pan = .zero
        dragStartPan = .zero
        pinchStartZoom = 1.0
        pinchStartPan = .zero
        expanded = false
        preExpandZoom = 1.0
        preExpandPan = .zero
    }

    private func clampPan(_ proposed: CGSize, container: CGSize, imageSize: CGSize, zoom: CGFloat) -> CGSize {
        let iw = max(imageSize.width, 1)
        let ih = max(imageSize.height, 1)
        let fit = min(container.width / iw, container.height / ih)
        let maxX = max(0, (iw * fit * zoom - container.width) / 2)
        let maxY = max(0, (ih * fit * zoom - container.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, proposed.width)),
            height: min(maxY, max(-maxY, proposed.height))
        )
    }

    private func statusCardView(navTitle: String, icon: String, accent: Color, title: String, subtitle: String, actionTitle: String, isPrimaryAction: Bool, action: @escaping () -> Void) -> some View {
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
                }
                .buttonStyle(SoftPress())
                Spacer()
                Text(navTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16)

            ScrollView {
                VStack(spacing: 16) {
                    Spacer(minLength: 48)
                    Image(systemName: icon)
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(accent)
                        .frame(width: 56, height: 56)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title3.bold())
                        .foregroundStyle(mainText)
                        .multilineTextAlignment(.center)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(subText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Spacer(minLength: 24)
                }
                .frame(maxWidth: .infinity)
            }

            Button(action: action) {
                Text(actionTitle)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(isPrimaryAction ? primaryBtnFg : mainText)
                    .background(
                        isPrimaryAction
                            ? AnyShapeStyle(primaryBtnBg)
                            : AnyShapeStyle(scheme == .dark ? Color(red: 0.494, green: 0.608, blue: 0.710).opacity(0.16) : Color.primary.opacity(0.08)),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            isPrimaryAction ? Color.clear : (scheme == .dark ? glassStroke : Color(red: 0.059, green: 0.090, blue: 0.133).opacity(0.14)),
                            lineWidth: 1
                        )
                    )
            }
            .buttonStyle(SoftPress())
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .background(pageBg.ignoresSafeArea())
    }

    private var scannerView: some View {
        ZStack(alignment: .top) {
            QRScannerView { code in
                client.handleScannedPayload(code)
            } onDenied: {
                client.reportFailure("未获得相机权限，请在「设置」中允许 SL 使用相机后再扫码。")
            }
            .accessibilityLabel("二维码取景器")
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        client.cancelToDisconnected()
                    } label: {
                        Text("取消")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .slGlass(in: Capsule(), style: .remote, interactive: true)
                    }
                    .buttonStyle(SoftPress(fade: false))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                Spacer()
                Text("对准电脑端伴随程序的一次性二维码")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .slGlass(in: Capsule(), style: .remote)
                    .padding(.bottom, 32)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func workbenchView(host: String) -> some View {
        GeometryReader { proxy in
            let container = proxy.size
            let imgSize = client.frameSize == .zero ? (client.frameImage?.size ?? CGSize(width: 1280, height: 720)) : client.frameSize
            ZStack {
                stageBg.ignoresSafeArea()
                if client.hasDecodedFirstFrame, let img = client.frameImage {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .overlay(Rectangle().strokeBorder(glassStroke, lineWidth: 1))
                        .scaleEffect(zoom)
                        .offset(pan)
                        .accessibilityLabel("电脑实时画面，仅查看")
                        .accessibilityValue(String(format: "缩放 %.1f 倍", zoom))
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    let proposed = CGSize(
                                        width: dragStartPan.width + value.translation.width,
                                        height: dragStartPan.height + value.translation.height
                                    )
                                    pan = clampPan(proposed, container: container, imageSize: imgSize, zoom: zoom)
                                }
                                .onEnded { _ in
                                    dragStartPan = pan
                                    pinchStartPan = pan
                                }
                        )
                        .simultaneousGesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    let newZoom = min(5.0, max(1.0, pinchStartZoom * value.magnification))
                                    let ratio = newZoom / max(pinchStartZoom, 0.01)
                                    let anchorOffset = CGSize(
                                        width: (value.startAnchor.x - 0.5) * container.width,
                                        height: (value.startAnchor.y - 0.5) * container.height
                                    )
                                    let anchoredPan = CGSize(
                                        width: pinchStartPan.width * ratio - anchorOffset.width * (ratio - 1),
                                        height: pinchStartPan.height * ratio - anchorOffset.height * (ratio - 1)
                                    )
                                    zoom = newZoom
                                    pan = clampPan(anchoredPan, container: container, imageSize: imgSize, zoom: newZoom)
                                }
                                .onEnded { _ in
                                    pinchStartZoom = zoom
                                    pinchStartPan = pan
                                    dragStartPan = pan
                                }
                        )
                } else {
                    ProgressView("正在接收首帧…")
                        .tint(.white)
                        .foregroundStyle(Color(red: 0.910, green: 0.933, blue: 0.957))
                }
            }
            .frame(width: container.width, height: container.height)
            .clipped()
            .safeAreaInset(edge: .top) {
                HStack(spacing: 8) {
                    let ready = client.hasDecodedFirstFrame
                    HStack(spacing: 5) {
                        Image(systemName: ready ? "eye" : "clock").font(.caption.weight(.semibold))
                        Text(ready ? "只看" : "等待首帧").font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(ready ? Color(red: 0.494, green: 0.608, blue: 0.710) : Color(red: 0.769, green: 0.643, blue: 0.424))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background((ready ? Color(red: 0.494, green: 0.608, blue: 0.710) : Color(red: 0.769, green: 0.643, blue: 0.424)).opacity(0.14), in: Capsule())
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(ready ? "当前状态：仅可查看" : "当前状态：等待首帧")

                    Text(host)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(red: 0.910, green: 0.933, blue: 0.957))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutPriority(0)

                    Spacer(minLength: 4)

                    Button {
                        client.disconnect()
                    } label: {
                        Text("断开")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color(red: 0.886, green: 0.573, blue: 0.553))
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Color(red: 0.788, green: 0.447, blue: 0.427).opacity(0.16), in: Capsule())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress())
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 36)
                .slGlass(in: Capsule(), style: .remote)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 12)
                .padding(.top, 4)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            zoom = 1.0; pan = .zero; dragStartPan = .zero; pinchStartZoom = 1.0; pinchStartPan = .zero
                        }
                    } label: {
                        Text("适屏")
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 10)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress())
                    .disabled(zoom == 1.0 && pan == .zero)
                    .opacity(zoom == 1.0 && pan == .zero ? 0.4 : 1.0)

                    Button {
                        let next: CGFloat = zoom < 1.5 ? 2.0 : zoom < 4.0 ? 5.0 : 1.0
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            zoom = next; pinchStartZoom = next
                            pan = next == 1.0 ? .zero : clampPan(pan, container: container, imageSize: imgSize, zoom: next)
                            dragStartPan = pan; pinchStartPan = pan
                        }
                    } label: {
                        Text(String(format: "%.1f×", zoom).replacingOccurrences(of: ".0×", with: "×"))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .padding(.horizontal, 8)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress())
                    .accessibilityLabel("切换缩放倍率")

                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            if !expanded {
                                preExpandZoom = zoom; preExpandPan = pan
                                if zoom == 1.0 { zoom = 1.8; pinchStartZoom = 1.8 }
                                pan = clampPan(pan, container: container, imageSize: imgSize, zoom: zoom)
                                dragStartPan = pan; pinchStartPan = pan
                                expanded = true
                            } else {
                                zoom = preExpandZoom
                                pan = clampPan(preExpandPan, container: container, imageSize: imgSize, zoom: zoom)
                                pinchStartZoom = zoom; dragStartPan = pan; pinchStartPan = pan
                                expanded = false
                            }
                        }
                    } label: {
                        Text(expanded ? "退出大画面" : "大画面")
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress())
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 2)

                    Text("仅查看")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color(red: 0.576, green: 0.639, blue: 0.706))
                        .lineLimit(1)
                        .padding(.trailing, 8)
                }
                .foregroundStyle(Color(red: 0.910, green: 0.933, blue: 0.957))
                .padding(.horizontal, 10)
                .frame(minHeight: expanded ? 48 : 54)
                .slGlass(in: Capsule(), style: .remote, interactive: false)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct QRScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onDenied: () -> Void

    func makeUIViewController(context: Context) -> ScannerController {
        let vc = ScannerController()
        vc.onCode = onCode
        vc.onDenied = onDenied
        return vc
    }

    func updateUIViewController(_ uiViewController: ScannerController, context: Context) {}

    final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        var onCode: ((String) -> Void)?
        var onDenied: (() -> Void)?
        private let session = AVCaptureSession()
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var fired = false

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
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
            DispatchQueue.global(qos: .userInitiated).async { self.session.startRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !fired,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let value = obj.stringValue else { return }
            fired = true
            session.stopRunning()
            onCode?(value)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            if session.isRunning { session.stopRunning() }
        }
    }
}
