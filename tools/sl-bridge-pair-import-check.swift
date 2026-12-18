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

    static func main() throws {
        let mock = SLBridgePair(version: 1, host: "100.64.0.5", port: 18754,
            rootDER: Data(repeating: 0, count: 128).base64EncodedString(),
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
        print("SL_PAIR_IMPORT_APPLE_FIXTURES_PASS")
    }
}
