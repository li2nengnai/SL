#if DEBUG && targetEnvironment(simulator)
import CryptoKit
import Foundation
import ImageIO
import Network
import Security
import SwiftUI
import UniformTypeIdentifiers

/// Simulator-only proof: it cannot take a real saved pair or a Tailnet host.
struct SLPrivateRemoteFixtureProfile: Sendable {
    static let loopback = "127.0.0.1"
    let url: URL
    let caDER: Data
    let leafSHA256: String

    private init(url: URL, caDER: Data, leafSHA256: String) {
        self.url = url
        self.caDER = caDER
        self.leafSHA256 = leafSHA256
    }

    static func fromTestEnvironment() -> Self? {
        let env = ProcessInfo.processInfo.environment
        guard let run = env["SL_PRIVATE_REMOTE_FIXTURE_RUN"], UUID(uuidString: run) != nil,
              let portText = env["SL_PRIVATE_REMOTE_FIXTURE_PORT"], let port = UInt16(portText),
              port >= 30_000, String(port) == portText,
              let caText = env["SL_PRIVATE_REMOTE_FIXTURE_CA_DER"], let ca = Data(base64Encoded: caText),
              (128...2_500).contains(ca.count), ca.base64EncodedString() == caText,
              SecCertificateCreateWithData(nil, ca as CFData) != nil,
              let pin = env["SL_PRIVATE_REMOTE_FIXTURE_LEAF_SHA256"],
              pin.utf8.count == 64,
              pin.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              let url = URL(string: "wss://\(Self.loopback):\(port)/live")
        else { return nil }
        return Self(url: url, caDER: ca, leafSHA256: pin)
    }

    fileprivate func validate(_ trust: SecTrust) -> Bool {
        guard let ca = SecCertificateCreateWithData(nil, caDER as CFData),
              SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, Self.loopback as CFString)) == errSecSuccess,
              SecTrustSetAnchorCertificates(trust, [ca] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil),
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              chain.count == 2, let leaf = chain.first, let root = chain.last,
              SecCertificateCopyData(root) as Data == caDER
        else { return false }
        let actual = SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02x", Int($0)) }.joined()
        return actual == leafSHA256
    }
}

private final class SLPrivateRemoteSocketProof: @unchecked Sendable {
    enum Event: Sendable { case ready, frame(Data), ended }
    static let maxFrameBytes = 512 * 1024

    private let queue = DispatchQueue(label: "SL.RemoteFixture.WSS")
    private let connection: NWConnection
    private let event: @Sendable (Event) -> Void
    private var closed = false
    private var receivingStarted = false
    private var awaitingDisplay = false

    init(_ profile: SLPrivateRemoteFixtureProfile, event: @escaping @Sendable (Event) -> Void) {
        self.event = event
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            complete(profile.validate(sec_trust_copy_ref(trust).takeRetainedValue()))
        }, queue)
        let websocket = NWProtocolWebSocket.Options()
        websocket.autoReplyPing = true
        websocket.maximumMessageSize = Self.maxFrameBytes
        let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        params.defaultProtocolStack.applicationProtocols.insert(websocket, at: 0)
        connection = NWConnection(to: .url(profile.url), using: params)
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.closed else { return }
            self.connection.stateUpdateHandler = { [weak self] state in
                guard let self, !self.closed else { return }
                switch state {
                case .ready:
                    guard !self.receivingStarted else { return }
                    self.receivingStarted = true
                    self.event(.ready)
                    self.receive()
                case .failed, .cancelled:
                    self.finish()
                default: break
                }
            }
            self.connection.start(queue: self.queue)
            // No looping reconnect, indefinite connecting screen, or persistent trial.
            self.queue.asyncAfter(deadline: .now() + 20) { [weak self] in self?.finish() }
        }
    }

    func stop() {
        queue.async { self.finish() }
    }

    private func receive() {
        connection.receiveMessage { [weak self] bytes, context, isComplete, error in
            guard let self, !self.closed else { return }
            guard error == nil, isComplete,
                  let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata,
                  meta.opcode == .binary, let bytes, (4...Self.maxFrameBytes).contains(bytes.count)
            else { self.finish(); return }
            self.awaitingDisplay = true
            self.event(.frame(bytes))
        }
    }

    // This is the sole application message. The fixture has no control, text or input API.
    func decodedFrameReady() {
        queue.async { [weak self] in
            guard let self, !self.closed, self.awaitingDisplay else { return }
            self.awaitingDisplay = false
            let meta = NWProtocolWebSocket.Metadata(opcode: .text)
            let context = NWConnection.ContentContext(identifier: "ack", metadata: [meta])
            self.connection.send(content: Data("[\"ack\"]".utf8), contentContext: context, isComplete: true,
                                 completion: .contentProcessed { [weak self] error in
                guard let self, !self.closed else { return }
                if error == nil { self.receive() } else { self.finish() }
            })
        }
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        connection.stateUpdateHandler = nil
        connection.cancel()
        event(.ended)
    }
}

@MainActor
private final class SLPrivateRemoteFixtureModel: ObservableObject {
    @Published private(set) var image: CGImage?
    @Published private(set) var active = false
    @Published private(set) var status = "未连接"
    private var run: UUID?
    private var socket: SLPrivateRemoteSocketProof?

    func start(_ profile: SLPrivateRemoteFixtureProfile) {
        guard !active else { return }
        let nonce = UUID()
        run = nonce
        active = true
        status = "正在核对测试电脑"
        let connection = SLPrivateRemoteSocketProof(profile) { [weak self] event in
            Task { @MainActor [weak self] in
                guard let self, self.run == nonce else { return }
                switch event {
                case .ready:
                    self.status = "已核对，等待合成图"
                case .frame(let bytes):
                    guard let frame = Self.decode(bytes) else { self.end("样片无效，连接已关闭"); return }
                    self.image = frame
                    self.status = "已收到测试图 · 仅查看"
                    self.socket?.decodedFrameReady()
                case .ended:
                    self.end("测试连接已关闭")
                }
            }
        }
        socket = connection
        connection.start()
    }

    func end(_ text: String = "已断开") {
        run = nil
        // Enqueue cancellation with its own lifetime, then forget all pixels.
        socket?.stop()
        socket = nil
        image = nil
        active = false
        status = text
    }

    private static func decode(_ bytes: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              CGImageSourceGetCount(source) == 1,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...1_600).contains(width), (1...900).contains(height),
              width * height <= 1_440_000
        else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

struct SLPrivateRemoteFixturePane: View {
    let profile: SLPrivateRemoteFixtureProfile
    @Environment(\.scenePhase) private var scene
    @StateObject private var model = SLPrivateRemoteFixtureModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("仅模拟器 · 私有连接验证").font(.headline)
            Text(model.status).font(.footnote)
                .accessibilityIdentifier("sl-private-remote-fixture-status")
            if let image = model.image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .accessibilityLabel("收到的合成测试画面")
                    .accessibilityIdentifier("sl-private-remote-fixture-image")
            }
            Button(model.active ? "断开测试" : "连接测试电脑") {
                if model.active { model.end() } else { model.start(profile) }
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("sl-private-remote-fixture-toggle")
        }
        .onDisappear { model.end() }
        .onChange(of: scene) { _, now in if now != .active { model.end() } }
    }
}
#endif
