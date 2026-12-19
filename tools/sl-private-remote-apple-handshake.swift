// Local Apple Network.framework exercise; no real certificate, keys, device or capture.
import Foundation
import Network

private final class Trial: @unchecked Sendable {
    private let queue = DispatchQueue(label: "SL.PrivateRemote.HandshakeCheck")
    private let completed = DispatchSemaphore(value: 0)
    private let selection: String?
    private let expectAccepted: Bool
    private var listener: NWListener?
    private var accepted: NWConnection?
    private var client: NWConnection?
    private var servedHandshake = false
    private var finished = false
    private var passed = false

    init(selection: String?, expectAccepted: Bool) {
        self.selection = selection
        self.expectAccepted = expectAccepted
    }

    func run() -> Bool {
        queue.async { self.begin() }
        guard completed.wait(timeout: .now() + 9) == .success else { return false }
        return passed
    }

    private func begin() {
        let options = NWProtocolWebSocket.Options()
        options.setClientRequestHandler(queue) { [weak self] offered, _ in
            guard let self, offered.contains(SLPrivateRemoteWire.protocolName) else {
                return NWProtocolWebSocket.Response(status: .reject, subprotocol: nil, additionalHeaders: nil)
            }
            self.servedHandshake = true
            return NWProtocolWebSocket.Response(status: .accept, subprotocol: self.selection, additionalHeaders: nil)
        }
        let settings = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        settings.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host("127.0.0.1"), port: .any)
        settings.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        do {
            let listener = try NWListener(using: settings, on: .any)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] incoming in
                guard let self, self.accepted == nil,
                      case let .hostPort(host, _) = incoming.endpoint, host == NWEndpoint.Host("127.0.0.1")
                else { incoming.cancel(); return }
                self.accepted = incoming
                incoming.start(queue: self.queue)
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, !self.finished else { return }
                switch state {
                case .ready:
                    guard self.client == nil, let port = self.listener?.port else { self.finish(false); return }
                    self.connect(port)
                case .failed, .cancelled: self.finish(false)
                default: break
                }
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 7) { [weak self] in self?.finish(false) }
        } catch { finish(false) }
    }

    private func connect(_ port: NWEndpoint.Port) {
        let options = NWProtocolWebSocket.Options()
        options.setSubprotocols([SLPrivateRemoteWire.protocolName])
        let settings = NWParameters(tls: nil, tcp: NWProtocolTCP.Options())
        settings.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        guard let url = URL(string: "ws://127.0.0.1:\(port.rawValue)/synthetic") else { finish(false); return }
        let connection = NWConnection(to: .url(url), using: settings)
        client = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, !self.finished else { return }
            switch state {
            case .ready:
                // No frame request or ACK is necessary to inspect this handshake.
                let accepted = SLPrivateRemoteWire.acceptsNegotiated(connection)
                self.finish(self.servedHandshake && accepted == self.expectAccepted)
            case .failed:
                // A server choice the WebSocket implementation itself refuses is also a safe refusal.
                self.finish(self.servedHandshake && !self.expectAccepted)
            default: break
            }
        }
        connection.start(queue: queue)
    }

    private func finish(_ passed: Bool) {
        guard !finished else { return }
        finished = true
        self.passed = passed
        client?.stateUpdateHandler = nil
        client?.cancel()
        accepted?.cancel()
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        completed.signal()
    }
}

@main enum SLPrivateRemoteAppleHandshake {
    static func main() {
        precondition(Trial(selection: SLPrivateRemoteWire.protocolName, expectAccepted: true).run(), "Exact protocol")
        precondition(Trial(selection: nil, expectAccepted: false).run(), "Missing protocol")
        precondition(Trial(selection: "sl.remote.view.v2", expectAccepted: false).run(), "Wrong protocol")
        print("SL_PRIVATE_VIEW_APPLE_HANDSHAKE_PASS 3/3")
    }
}
