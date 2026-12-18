import Foundation
import CryptoKit

enum SLBridgeProblem: Error {
    case format, trust, old, conflicting, disk, unavailable, timeout, http, invalidTLS
}

struct SLBridgePair: Codable, Equatable, Sendable {
    let version: UInt8
    let host: String
    let port: UInt16
    let rootDER: String
    let leafSHA256: String
    let signingKey: String

    func checked() throws -> Self {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { UInt8($0) }
        guard version == 1, parts.count == 4, numbers.count == 4,
            numbers.map({ String($0) }).joined(separator: ".") == host,
            numbers[0] == 100, (64...127).contains(numbers[1]), port >= 1024,
            leafSHA256.utf8.count == 64,
            leafSHA256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
            let key = SLBridgeContract.decodeB64(signingKey), key.count == 32,
            let ca = SLBridgeContract.decodeB64(rootDER), (128...2500).contains(ca.count)
        else { throw SLBridgeProblem.format }
        return self
    }

    var fingerprint: String {
        (try? SLBridgeContract.canonical(self)).map { SLBridgeContract.sha($0) } ?? ""
    }
}

enum SLBridgeLayout: String, Codable, Sendable { case split, stack }
enum SLBridgeAction: String, Codable, Sendable { case wrongBook = "wrong-book", flashcards }
enum SLBridgeReason: String, Codable, Sendable {
    case practice = "wrong-needs-practice", cards = "cards-due-today"
}
struct SLBridgePayload: Codable, Equatable, Sendable {
    let action: SLBridgeAction
    let layout: SLBridgeLayout
    let minBuild: UInt32
    let reason: SLBridgeReason
    let revision: UInt64
    let serviceVersion: String
    let version: UInt8
}

enum SLBridgeContract {
    static let maxPacket = 2_048
    static let maxConfig = 4_096
    struct Envelope: Codable { let payload: String; let signature: String }

    static func canonical<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
    static func exact<T: Codable>(_ type: T.Type, _ data: Data) throws -> T {
        guard !data.isEmpty else { throw SLBridgeProblem.format }
        let value = try JSONDecoder().decode(type, from: data)
        // Reject duplicates/aliases, unknown fields, ambiguous numbers and alternate byte representations.
        guard try canonical(value) == data else { throw SLBridgeProblem.format }
        return value
    }
    static func decodeB64(_ text: String) -> Data? {
        guard let bytes = Data(base64Encoded: text), bytes.base64EncodedString() == text else { return nil }
        return bytes
    }
    static func sha(_ bytes: Data) -> String {
        SHA256.hash(data: bytes).map { String(format: "%02x", Int($0)) }.joined()
    }
    static func verify(_ pack: Data, pair: SLBridgePair, appBuild: UInt32) throws -> SLBridgePayload {
        guard pack.count <= maxPacket else { throw SLBridgeProblem.format }
        let envelope = try exact(Envelope.self, pack)
        guard let bytes = decodeB64(envelope.payload), bytes.count <= 512,
              let signature = decodeB64(envelope.signature), signature.count == 64,
              let key = decodeB64(pair.signingKey),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
              publicKey.isValidSignature(signature, for: Data("SL-bridge-manifest-v1\u{0}".utf8) + bytes)
        else { throw SLBridgeProblem.trust }
        let payload = try exact(SLBridgePayload.self, bytes)
        guard payload.version == 1, payload.minBuild >= 6, payload.minBuild <= appBuild,
              (1...9_007_199_254_740_991).contains(payload.revision),
              (payload.action == .wrongBook && payload.reason == .practice && payload.serviceVersion == "A")
                || (payload.action == .flashcards && payload.reason == .cards && payload.serviceVersion == "B")
        else { throw SLBridgeProblem.format }
        return payload
    }
    static func shouldSave(_ next: SLBridgePayload, bytes: Data, previous: SLBridgePayload?, previousBytes: Data?) throws -> Bool {
        guard let previous, let previousBytes else { return true }
        if next.revision < previous.revision { throw SLBridgeProblem.old }
        if next.revision == previous.revision {
            guard bytes == previousBytes else { throw SLBridgeProblem.conflicting }
            return false
        }
        return true
    }
    static func readSmall(_ url: URL, max: Int) throws -> Data {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        let bytes = try h.read(upToCount: max + 1) ?? Data()
        guard bytes.count <= max else { throw SLBridgeProblem.format }
        return bytes
    }
}

struct SLBridgeLedger: Codable, Sendable {
    let pair: SLBridgePair
    let packet: Data?
}

struct SLBridgeLocalStore {
    let file: URL

    init(file: URL = URL.applicationSupportDirectory.appending(path: "SLPrivateBridge", directoryHint: .isDirectory).appending(path: "State-v1.json", directoryHint: .notDirectory)) {
        self.file = file
    }

    func load() throws -> SLBridgeLedger {
        try SLBridgeContract.exact(SLBridgeLedger.self, SLBridgeContract.readSmall(file, max: 12_288))
    }

    func save(_ value: SLBridgeLedger) throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        #if os(iOS)
        let protection: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let protection: Data.WritingOptions = [.atomic]
        #endif
        try SLBridgeContract.canonical(value).write(to: file, options: protection)
    }
}
