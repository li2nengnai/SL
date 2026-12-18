// macOS Apple SDK only. Tests synthetic files; does not access a device or network.
import Foundation

@main
struct SLBridgePairImportCheck {
    enum Check: Error { case expectation }

    static func requires(_ condition: @autoclosure () -> Bool) throws {
        if !condition() { throw Check.expectation }
    }

    static func rejects(_ error: SLBridgePairImportIssue, _ action: () throws -> Void) throws {
        do {
            try action()
            throw Check.expectation
        } catch let result as SLBridgePairImportIssue {
            try requires(result == error)
        }
    }

    @MainActor
    static func main() async throws {
        let mock = SLBridgePair(version: 1, host: "100.64.0.5", port: 18754,
            rootDER: "MIIBpDCCAUmgAwIBAgIUCQzqd81SWBzmvKuQ1ncsjp7GfS0wCgYIKoZIzj0EAwIwJjEkMCIGA1UEAwwbU0wgVUkgdGVzdCBjZXJ0aWZpY2F0ZSBvbmx5MCAXDTI2MTIxODEzNDIzOVoYDzIxMjYxMTI0MTM0MjM5WjAmMSQwIgYDVQQDDBtTTCBVSSB0ZXN0IGNlcnRpZmljYXRlIG9ubHkwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNCAATGxBwPxr1ZiAJxZOT5LT2TKLXVvltCUMVXWdGlaKOFuML+460bOvDqtBe3l0/mL+uH4A4ZYWn5Wstj6ZF7qs2Go1MwUTAdBgNVHQ4EFgQUZ8d6GfBD7lN89RYbmToXuSb8V50wHwYDVR0jBBgwFoAUZ8d6GfBD7lN89RYbmToXuSb8V50wDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjOPQQDAgNJADBGAiEA1n71IeHVDAmw+rpHJhE+bbkexk6c8dljIcz9ScCiaAQCIQCnmESH4dpNMEQDNlHfPcAxC7TSsD9IqImBV2sllfLLqQ==",
            leafSHA256: String(repeating: "a", count: 64),
            signingKey: Data(repeating: 1, count: 32).base64EncodedString())
        let canonical = try SLBridgeContract.canonical(mock)
        let text = String(decoding: canonical, as: UTF8.self)
        let pasted = try SLBridgePairImport.pasteBytes(text)
        let candidate = try SLBridgePairImport.parse(pasted)
        try requires(candidate == mock)
        try requires(pasted == canonical)
        try requires(candidate.fingerprint.prefix(12) == mock.fingerprint.prefix(12))
        try rejects(.invalidJSON) { _ = try SLBridgePairImport.parse(pasted + Data([10])) }
        try rejects(.invalidJSON) { _ = try SLBridgePairImport.parse(Data([0xef, 0xbb, 0xbf]) + pasted) }
        try rejects(.invalidJSON) { _ = try SLBridgePairImport.parse(Data((String(text.dropLast()) + ",\"extra\":1}").utf8)) }
        try rejects(.invalidJSON) {
            _ = try SLBridgePairImport.parse(Data((String(text.dropLast()) + ",\"version\":1}").utf8))
        }
        try rejects(.invalidJSON) {
            _ = try SLBridgePairImport.parse(Data(text.replacingOccurrences(of: "100.64.0.5", with: "127.0.0.1").utf8))
        }
        try rejects(.empty) { _ = try SLBridgePairImport.pasteBytes("") }
        try rejects(.tooLarge) {
            _ = try SLBridgePairImport.pasteBytes(String(repeating: "x", count: SLBridgeContract.maxConfig + 1))
        }
        try rejects(.archive) { _ = try SLBridgePairImport.parse(Data([0x50, 0x4b, 0x03, 0x04])) }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SLPairImportCheck-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let generic = dir.appendingPathComponent("pair.dat")
        try canonical.write(to: generic, options: .withoutOverwriting)
        let read = try SLBridgePairImport.readCoordinated(generic)
        try requires(read == canonical)
        let genericPair = try SLBridgePairImport.parse(read)
        try requires(genericPair == mock)
        let big = dir.appendingPathComponent("big.json")
        try Data(repeating: 1, count: SLBridgeContract.maxConfig + 1).write(to: big, options: .withoutOverwriting)
        try rejects(.tooLarge) { _ = try SLBridgePairImport.readCoordinated(big) }
        try rejects(.notFile) { _ = try SLBridgePairImport.readCoordinated(dir) }
        try rejects(.notFile) { _ = try SLBridgePairImport.readCoordinated(URL(string: "https://example.invalid/pair.json")!) }
        let symlink = dir.appendingPathComponent("linked.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: generic)
        try rejects(.notFile) { _ = try SLBridgePairImport.readCoordinated(symlink) }
        try verifyCodeAndPersistence(mock, in: dir)
        try await verifySingleFlight(generic, expected: canonical)
        print("SL_PAIR_IMPORT_APPLE_FIXTURES_PASS coordinated-bounded strict-json correct-code wrong-code test-ledger single-flight cancelled late timeout")
    }

    static func verifyCodeAndPersistence(_ mock: SLBridgePair, in dir: URL) throws {
        let disk = dir.appendingPathComponent("ledger").appendingPathComponent("sample.json")
        let store = SLBridgeLocalStore(file: disk)
        let code = String(mock.fingerprint.prefix(12))
        let wrongCode = code == "000000000000" ? "ffffffffffff" : "000000000000"
        try requires(SLBridgeHTTPS.validAnchor(mock))
        do {
            let bad = try SLBridgePairImport.confirmed(mock, code: wrongCode, current: nil, validAnchor: SLBridgeHTTPS.validAnchor)
            try store.save(.init(pair: bad, packet: nil))
            throw Check.expectation
        } catch SLBridgeProblem.trust {}
        try requires(!FileManager.default.fileExists(atPath: disk.path))

        let accepted = try SLBridgePairImport.confirmed(mock, code: code.uppercased(), current: nil, validAnchor: SLBridgeHTTPS.validAnchor)
        try store.save(.init(pair: accepted, packet: nil))
        let loaded = try SLBridgeLocalStore(file: disk).load()
        try requires(loaded.pair == mock && loaded.packet == nil)
        let original = try Data(contentsOf: disk)

        let changed = SLBridgePair(version: mock.version, host: mock.host, port: mock.port, rootDER: mock.rootDER,
            leafSHA256: mock.leafSHA256, signingKey: Data(repeating: 2, count: 32).base64EncodedString())
        do {
            let wrong = try SLBridgePairImport.confirmed(changed, code: String(changed.fingerprint.prefix(12)),
                                                          current: loaded.pair, validAnchor: SLBridgeHTTPS.validAnchor)
            try store.save(.init(pair: wrong, packet: nil))
            throw Check.expectation
        } catch SLBridgeProblem.trust {}
        let after = try Data(contentsOf: disk)
        try requires(after == original)
    }

    @MainActor
    static func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<180 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw Check.expectation
    }

    @MainActor
    static func verifySingleFlight(_ url: URL, expected: Data) async throws {
        let gate = SLBridgePairReadGate()
        let first = SLBridgePairReadSession(gate: gate)
        let second = SLBridgePairReadSession(gate: gate)
        let blocking = DispatchSemaphore(value: 0)
        var events = [String]()
        try requires(first.start(url, timeout: .seconds(3), read: { _ in
            guard blocking.wait(timeout: .now() + 2) == .success else { throw Check.expectation }
            return expected
        }, finish: { _ in events.append("late-cancel") }))
        first.cancel()
        try requires(!second.start(url, finish: { _ in events.append("forbidden-parallel") }))
        blocking.signal()
        var timedOut: Result<Data, SLBridgePairImportIssue>?
        let slow = DispatchSemaphore(value: 0)
        try await waitFor {
            second.start(url, timeout: .milliseconds(180), read: { _ in
                guard slow.wait(timeout: .now() + 2) == .success else { throw Check.expectation }
                return expected
            }, finish: {
                events.append("finished")
                timedOut = $0
            })
        }
        try await waitFor { timedOut != nil }
        if case .failure(.timedOut)? = timedOut {} else { throw Check.expectation }
        try requires(!first.start(url, finish: { _ in events.append("forbidden-after-timeout") }))
        slow.signal()

        var final: Result<Data, SLBridgePairImportIssue>?
        try await waitFor {
            first.start(url, timeout: .seconds(3), finish: { final = $0 })
        }
        try await waitFor { final != nil }
        let result = try final?.get()
        try requires(result == expected)
        try requires(events == ["finished"])
    }
}
