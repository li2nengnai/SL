import Foundation
import ImageIO
import Network
import Security
import SwiftUI
import UniformTypeIdentifiers
#if DEBUG && targetEnvironment(simulator)
import UIKit
#endif

private struct EditorReply: Decodable, Sendable {
    let editor: String
    let receipt: String
    let result: String
}

private final class SLPrivateRemoteViewerSocket: @unchecked Sendable {
    enum Event: Sendable { case connected, catalog([SLWindowTarget]), frame(CGImage), editor(EditorReply), ended(String) }

    private static let maxBytes = 512 * 1024
    private static let ack = Data("[\"ack\"]".utf8)
    private let queue = DispatchQueue(label: "SL.PrivateRemoteViewer.WSS")
    private let connection: NWConnection
    private let callback: @Sendable (Event) -> Void
    // All mutable socket state is owned by queue.
    private var ended = false
    private var connected = false
    private var pendingFrame = false
    private let windows: Bool
    private var waitingForChoice = false
    private var requestingList = false
    private var started = DispatchTime.now()
    private var lastFrame = DispatchTime.now()

    init(_ pair: SLPrivateRemotePair, endpoint: URL, windows: Bool, callback: @escaping @Sendable (Event) -> Void) {
        self.callback = callback
        self.windows = windows
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            complete(pair.validates(sec_trust_copy_ref(trust).takeRetainedValue()))
        }, queue)
        let websocket = NWProtocolWebSocket.Options()
        websocket.autoReplyPing = true
        websocket.maximumMessageSize = Self.maxBytes
        websocket.setSubprotocols([windows ? SLPrivateRemoteWire.windowsProtocol : SLPrivateRemoteWire.protocolName])
        let settings = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        settings.defaultProtocolStack.applicationProtocols.insert(websocket, at: 0)
        connection = NWConnection(to: .url(endpoint), using: settings)
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.ended else { return }
            self.started = .now()
            self.lastFrame = self.started
            self.connection.stateUpdateHandler = { [weak self] state in
                guard let self, !self.ended else { return }
                switch state {
                case .ready:
                    guard !self.connected else { return }
                    guard SLPrivateRemoteWire.acceptsNegotiated(self.connection, windows: self.windows) else {
                        self.finish("电脑未协商 SL 远程查看协议，连接已关闭。")
                        return
                    }
                    self.connected = true
                    self.callback(.connected)
                    self.receive(catalog: self.windows)
                case .failed(let error):
                    if case .tls = error { self.finish("电脑证书不匹配或已失效，连接已关闭。") }
                    else { self.finish("未连上电脑。请检查 Tailscale 和电脑是否已开启查看。") }
                case .cancelled:
                    self.finish("连接已关闭。")
                default: break
                }
            }
            self.connection.start(queue: self.queue)
            self.checkTime()
        }
    }

    func stop() { queue.async { self.finish("已断开。") } }

    private func checkTime() {
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !self.ended else { return }
            let now = DispatchTime.now()
            if now >= self.started + 3_600 { self.finish("这次查看已到时限，可手动再连接。") }
            else if now >= self.lastFrame + (self.waitingForChoice ? 120 : 12) {
                self.finish(self.connected ? "电脑画面已停止，连接已关闭。" : "没有连接到电脑，请检查电脑端后重试。")
            } else { self.checkTime() }
        }
    }

    private func receive(catalog: Bool = false) {
        connection.receiveMessage { [weak self] data, context, complete, error in
            guard let self, self.connected, !self.ended else { return }
            guard error == nil, complete,
                  let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                    as? NWProtocolWebSocket.Metadata, let data
            else { self.finish("画面传输已结束。"); return }
            if self.windows, meta.opcode == .text, data.count <= 256,
               let reply = try? JSONDecoder().decode(EditorReply.self, from: data) {
                if !catalog && !self.requestingList { self.callback(.editor(reply)) }
                self.receive(catalog: catalog)
                return
            }
            self.lastFrame = .now()
            if self.requestingList && meta.opcode == .binary {
                // A last JPEG may already have been in transit when we requested the list.
                self.receive(catalog: true)
                return
            }
            if catalog || self.requestingList {
                guard meta.opcode == .text, let rows = SLWindowTarget.catalog(data) else {
                    self.finish("无法读取电脑窗口列表。"); return
                }
                self.waitingForChoice = true
                self.requestingList = false
                self.callback(.catalog(rows))
                return
            }
            guard meta.opcode == .binary, (4...Self.maxBytes).contains(data.count), let image = Self.decode(data)
            else { self.finish("窗口已关闭或无法显示，请重新选择。"); return }
            self.pendingFrame = true
            self.callback(.frame(image))
        }
    }

    func choose(_ target: SLWindowTarget?) {
        queue.async { [weak self] in
            guard let self, self.windows, self.connected, !self.ended else { return }
            if self.waitingForChoice {
                self.waitingForChoice = false
                self.lastFrame = .now()
                self.send(Data((target?.id ?? "windows").utf8), catalog: target == nil)
            } else if target == nil && !self.requestingList {
                self.requestingList = true
                self.writeControl(Data("windows".utf8))
            }
        }
    }

    func displayed() {
        queue.async { [weak self] in
            guard let self, self.connected, !self.ended, self.pendingFrame else { return }
            self.pendingFrame = false
            if self.requestingList { self.receive(catalog: true) }
            else { self.send(Self.ack, catalog: false) }
        }
    }

    func sendControl(_ payload: Data) {
        queue.async { [weak self] in
            guard let self, self.connected, !self.ended, !self.waitingForChoice, !self.requestingList else { return }
            self.writeControl(payload)
        }
    }

    private func writeControl(_ payload: Data) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "control-event", metadata: [meta])
        connection.send(content: payload, contentContext: context, isComplete: true,
                        completion: .contentProcessed { [weak self] error in
                            if error != nil { self?.finish("电脑连接中断。") }
                        })
    }

    private func send(_ data: Data, catalog: Bool) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "view-reply", metadata: [meta])
        connection.send(content: data, contentContext: context, isComplete: true,
                        completion: .contentProcessed { [weak self] error in
            guard let self, !self.ended else { return }
            if error == nil { self.receive(catalog: catalog) } else { self.finish("电脑连接中断。") }
        })
    }

    private func finish(_ text: String) {
        guard !ended else { return }
        ended = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        callback(.ended(text))
    }

    private static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = p[kCGImagePropertyPixelWidth] as? Int, let height = p[kCGImagePropertyPixelHeight] as? Int,
              (1...1_600).contains(width), (1...1_600).contains(height), width * height <= 1_440_000
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

@MainActor
final class SLPrivateRemoteFrames: ObservableObject {
    @Published fileprivate(set) var image: CGImage?
}

@MainActor
final class SLPrivateRemoteViewerModel: ObservableObject {
    enum SessionKind: Equatable { case none, mainDisplay, window }
    // Only the canvas subscribes to frames. The first and last frame also change connection status.
    let frames = SLPrivateRemoteFrames()
    var image: CGImage? { frames.image }
    @Published private(set) var running = false
    @Published private(set) var hasFrame = false
    @Published private(set) var status = ""
    @Published private(set) var choices: [SLWindowTarget]?
    @Published private(set) var target: SLWindowTarget?
    @Published private(set) var sessionKind: SessionKind = .none
    @Published private(set) var inlineError: String?
    @Published private(set) var inputHint = ""
    @Published private(set) var uncertainInput = false
    @Published private(set) var filledText: String?
    @Published private(set) var editor = ""
    private var pending: (ticket: String, text: String?)?
    private var lastImage = DispatchTime.now()
    private var generation: UUID?
    private var socket: SLPrivateRemoteViewerSocket?

    func connect(_ profile: SLPrivateRemotePair, windows: Bool = false, runOnConnect: Bool = false) {
        guard !running, let url = profile.endpoint else { return }
        let id = UUID()
        generation = id
        running = true
        hasFrame = false
        sessionKind = windows ? .window : .mainDisplay
        inlineError = nil
        status = "正在核对电脑"
        let next = SLPrivateRemoteViewerSocket(profile, endpoint: url, windows: windows) { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self, self.generation == id else { return }
                switch event {
                case .connected:
                    self.status = windows ? "正在读取电脑窗口" : "已核对，等待画面"
                case .catalog(let rows):
                    self.choices = rows
                    self.status = "选择窗口"
                case .editor(let reply):
                    if self.target != nil { self.received(reply) }
                case .frame(let frame):
                    defer { self.socket?.displayed() }
                    if windows && self.target == nil { return }
                    self.lastImage = .now()
                    self.frames.image = frame
                    if !self.hasFrame {
                        self.hasFrame = true
                        if runOnConnect && !windows { self.sendKey("Win+R") }
                    }
                    if self.status != "已连接" { self.status = "已连接" }
                case .ended(let reason):
                    self.fail(reason)
                }
            }
        }
        socket = next
        next.start()
    }

    func choose(_ item: SLWindowTarget?) {
        invalidateEditor()
        choices = nil
        frames.image = nil
        hasFrame = false
        target = item
        status = item == nil ? "正在读取电脑窗口" : "正在打开窗口"
        socket?.choose(item)
    }

    func sendTap(x: Double, y: Double) {
        sendControlPayload(["tap", clampedUnit(x), clampedUnit(y)])
    }

    func sendDoubleTap(x: Double, y: Double) {
        sendControlPayload(["double", clampedUnit(x), clampedUnit(y)])
    }

    func sendRightClick(x: Double, y: Double) {
        sendControlPayload(["context", clampedUnit(x), clampedUnit(y)])
    }

    func sendWheel(_ step: Int) {
        let clamped = max(-8, min(8, step))
        guard clamped != 0 else { return }
        sendControlPayload(["wheel", clamped])
    }

    func sendKey(_ name: String) {
        guard !name.isEmpty else { return }
        sendControlPayload(["key", name])
    }

    func checkEditor() {
        guard target != nil, pending == nil, editor.isEmpty else { return }
        if inputHint.isEmpty { inputHint = "等待电脑确认输入框，请使用支持填入的电脑端" }
        sendControlPayload(["editor"])
    }

    func invalidateEditor() {
        if pending != nil { uncertainInput = true }
        inputHint = ""
        pending = nil
        editor = ""
        filledText = nil
    }

    func editWindow(_ draft: String, submit: Bool) {
        guard running, hasFrame, target != nil, pending == nil, !editor.isEmpty,
              !draft.isEmpty, draft.unicodeScalars.count <= 512,
              submit == (filledText == draft) else { return }
        guard DispatchTime.now() < lastImage + 2 else {
            inputHint = "画面滞后，未操作。请核对电脑"
            return
        }
        let ticket = editor
        uncertainInput = false
        pending = (ticket, submit ? nil : draft)
        editor = ""
        inputHint = submit ? "等待电脑确认回车" : "正在核对填入内容"
        let text = draft.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        sendControlPayload(submit ? ["submit", ticket] : ["fill", ticket, text])
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            if self?.pending?.ticket == ticket { self?.invalidateEditor() }
        }
    }

    private func received(_ reply: EditorReply) {
        if reply.receipt.isEmpty {
            guard pending == nil else { return }
            filledText = nil
            editor = reply.editor
            inputHint = editor.isEmpty ? "请点选前台窗口的 Windows 原生文本框" : "填入只写文字，提交只按一次回车"
            return
        }
        guard let request = pending, request.ticket == reply.receipt else { return }
        pending = nil
        editor = reply.editor
        filledText = nil
        switch reply.result {
        case "filled" where !editor.isEmpty:
            filledText = request.text
            inputHint = "已读回核对。确认后点提交 ↵"
        case "enter":
            inputHint = "已投递一次回车，请查看应用是否提交"
        case "singleLine":
            inputHint = "单行框不支持换行，未填入"
        case "changed":
            inputHint = "焦点或内容已变，未执行。请核对电脑"
        default:
            uncertainInput = true
            inputHint = ""
        }
    }

    private func clampedUnit(_ value: Double) -> Double {
        max(0, min(1, value))
    }

    private func sendControlPayload(_ array: [Any]) {
        guard running, hasFrame,
              let data = try? JSONSerialization.data(withJSONObject: array)
        else { return }
        socket?.sendControl(data)
    }

    #if DEBUG && targetEnvironment(simulator)
    static var layoutFixtureAllowed: Bool {
        let environment = ProcessInfo.processInfo.environment
        guard let suite = environment["SL_EXPERIENCE_UI_FIXTURE"], UUID(uuidString: suite) != nil else { return false }
        return environment["SL_PRIVATE_REMOTE_CANVAS_FIXTURE"] == "1"
    }

    func showLayoutFixture() {
        guard Self.layoutFixtureAllowed, !running else { return }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 180))
        let art = renderer.image { draw in
            draw.cgContext.setFillColor(UIColor.systemBlue.cgColor)
            draw.cgContext.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
            draw.cgContext.setFillColor(UIColor.systemTeal.cgColor)
            draw.cgContext.fill(CGRect(x: 22, y: 22, width: 276, height: 136))
        }.cgImage
        guard let art else { return }
        frames.image = art
        hasFrame = true
        status = "合成测试画面"
        sessionKind = .mainDisplay
        inlineError = nil
        running = true
    }
    #endif

    func clearError() {
        inlineError = nil
        sessionKind = .none
        status = ""
    }

    private func fail(_ reason: String) {
        invalidateEditor()
        let kind = sessionKind
        generation = nil
        choices = nil
        target = nil
        frames.image = nil
        hasFrame = false
        socket?.stop()
        socket = nil
        running = false
        sessionKind = kind
        let text = reason.isEmpty ? "连接已关闭，请重试。" : reason
        status = text
        inlineError = text
    }

    func disconnect(_ reason: String = "") {
        invalidateEditor()
        generation = nil
        choices = nil
        target = nil
        frames.image = nil
        hasFrame = false
        socket?.stop()
        socket = nil
        running = false
        sessionKind = .none
        inlineError = nil
        status = reason
    }
}
