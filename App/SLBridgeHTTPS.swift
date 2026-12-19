import Foundation
import Network
import Security

enum SLBridgeHTTPS {
    private static let endpoint = "/v1/bridge/update"
    private static let maximumReply = SLBridgeContract.maxPacket + 2_048

    static func validAnchor(_ pair: SLBridgePair) -> Bool {
        guard let bytes = SLBridgeContract.decodeB64(pair.rootDER) else { return false }
        return SecCertificateCreateWithData(nil, bytes as CFData) != nil
    }

    static func trust(_ trust: SecTrust, pair: SLBridgePair) -> Bool {
        guard let caDER = SLBridgeContract.decodeB64(pair.rootDER),
            let ca = SecCertificateCreateWithData(nil, caDER as CFData),
            SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, pair.host as CFString)) == errSecSuccess,
            SecTrustSetAnchorCertificates(trust, [ca] as CFArray) == errSecSuccess,
            SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
            SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
            SecTrustEvaluateWithError(trust, nil),
            let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
            chain.count == 2, let leaf = chain.first, let root = chain.last,
            (SecCertificateCopyData(root) as Data) == caDER
        else { return false }
        return SLBridgeContract.sha(SecCertificateCopyData(leaf) as Data) == pair.leafSHA256
    }

    static func decodeResponse(_ data: Data) throws -> Data {
        if data.isEmpty { throw SLBridgeProblem.unavailable }
        guard data.count <= maximumReply, let end = data.range(of: Data("\r\n\r\n".utf8)),
              end.lowerBound <= 2_048,
              let front = String(data: data[..<end.lowerBound], encoding: .ascii)
        else { throw SLBridgeProblem.http }
        let lines = front.components(separatedBy: "\r\n")
        guard lines.first == "HTTP/1.1 200 OK" else { throw SLBridgeProblem.http }
        var values: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let idx = line.firstIndex(of: ":"), idx != line.startIndex else { throw SLBridgeProblem.http }
            let name = line[..<idx].lowercased()
            guard name.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }),
                values[name] == nil
            else { throw SLBridgeProblem.http }
            let value = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty, value.utf8.allSatisfy({ (32...126).contains($0) }) else { throw SLBridgeProblem.http }
            values[name] = value
        }
        let body = Data(data[end.upperBound...])
        guard values["transfer-encoding"] == nil, values["content-encoding"] == nil, values["location"] == nil,
            values["set-cookie"] == nil, values["connection"]?.lowercased() == "close",
            values["content-type"] == "application/json",
            let length = values["content-length"], length == String(body.count),
            !body.isEmpty, body.count <= SLBridgeContract.maxPacket
        else { throw SLBridgeProblem.http }
        return body
    }

    static func fetch(_ pair: SLBridgePair) async throws -> Data {
        _ = try pair.checked()
        return try await retryingConnection { try await fetchTLS(pair) }
    }

    // A new connection can use the route Tailscale established during the first GET.
    static func retryingConnection(_ request: () async throws -> Data) async throws -> Data {
        do {
            return try await request()
        } catch SLBridgeProblem.timeout, SLBridgeProblem.unavailable {
            try await Task.sleep(nanoseconds: 750_000_000)
            return try await request()
        }
    }

    #if DEBUG && os(macOS)
    static func fetchLocalAppleFixture(_ pair: SLBridgePair) async throws -> Data {
        guard pair.host == "127.0.0.1", pair.port >= 1024, validAnchor(pair) else { throw SLBridgeProblem.format }
        return try await fetchTLS(pair)
    }
    #endif

    private static func fetchTLS(_ pair: SLBridgePair) async throws -> Data {
        try Task.checkCancellation()
        let job = try Exchange(pair: pair)
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { job.run($0) }
        }, onCancel: { job.cancel() })
    }

    private final class Exchange: @unchecked Sendable {
        private let queue = DispatchQueue(label: "SLPrivateBridgeHTTPS")
        private let connection: NWConnection
        private let request: Data
        private var bytes = Data()
        private var continuation: CheckedContinuation<Data, Error>?
        private var resulting: Result<Data, Error>?
        private var startedRequest = false
        init(pair: SLBridgePair) throws {
            guard let port = NWEndpoint.Port(rawValue: pair.port) else { throw SLBridgeProblem.format }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
            sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, reference, complete in
                complete(SLBridgeHTTPS.trust(sec_trust_copy_ref(reference).takeRetainedValue(), pair: pair))
            }, queue)
            connection = NWConnection(host: NWEndpoint.Host(pair.host), port: port,
                                        using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()))
            request = Data("GET \(endpoint) HTTP/1.1\r\nHost: \(pair.host):\(pair.port)\r\nAccept: application/json\r\nConnection: close\r\n\r\n".utf8)
        }
        func run(_ next: CheckedContinuation<Data, Error>) {
            queue.async {
                if let prior = self.resulting { next.resume(with: prior); return }
                self.continuation = next
                self.connection.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        guard !self.startedRequest else { return }
                        self.startedRequest = true
                        self.connection.send(content: self.request, completion: .contentProcessed { err in
                            if err == nil { self.receive() } else { self.finish(.failure(SLBridgeProblem.unavailable)) }
                        })
                    case .failed(let error):
                        if case .tls = error { self.finish(.failure(SLBridgeProblem.invalidTLS)) }
                        else { self.finish(.failure(SLBridgeProblem.unavailable)) }
                    default: break
                    }
                }
                self.connection.start(queue: self.queue)
                self.queue.asyncAfter(deadline: .now() + 8) { [weak self] in
                    self?.finish(.failure(SLBridgeProblem.timeout))
                }
            }
        }
        func cancel() { queue.async { self.finish(.failure(CancellationError())) } }
        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 2_048) { [weak self] reply, _, finished, err in
                guard let self, self.resulting == nil else { return }
                if let reply { self.bytes.append(reply) }
                if self.bytes.count > maximumReply {
                    self.finish(.failure(SLBridgeProblem.http))
                } else if let err {
                    if case .tls = err { self.finish(.failure(SLBridgeProblem.invalidTLS)) }
                    else { self.finish(.failure(SLBridgeProblem.unavailable)) }
                } else if finished { self.finish(Result { try SLBridgeHTTPS.decodeResponse(self.bytes) }) }
                else { self.receive() }
            }
        }
        private func finish(_ result: Result<Data, Error>) {
            guard resulting == nil else { return }
            resulting = result
            connection.stateUpdateHandler = nil
            connection.cancel()
            let pending = continuation
            continuation = nil
            pending?.resume(with: result)
        }
    }
}
