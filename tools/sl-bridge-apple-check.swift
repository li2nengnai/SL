// macOS only; compile with App/SLBridgeContract.swift and App/SLBridgeHTTPS.swift.
import Foundation
import CryptoKit
import Security

@main
struct SLBridgeAppleCheck {
    static func main() async throws {
        #if DEBUG && os(macOS)
        if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--mac-tls-loopback" {
            let file = URL(fileURLWithPath: CommandLine.arguments[2])
            let pair = try SLBridgeContract.exact(SLBridgePair.self,
                SLBridgeContract.readSmall(file, max: SLBridgeContract.maxConfig))
            let bytes = try await SLBridgeHTTPS.fetchLocalAppleFixture(pair)
            _ = try SLBridgeContract.verify(bytes, pair: pair, appBuild: 6)
            print("SL_BRIDGE_NATIVE_MAC_TLS_PASS")
            return
        }
        #endif
        let signer = Curve25519.Signing.PrivateKey()
        let pair = SLBridgePair(version: 1, host: "100.64.0.5", port: 18754,
            rootDER: Data(repeating: 0, count: 128).base64EncodedString(), leafSHA256: String(repeating: "0", count: 64),
            signingKey: signer.publicKey.rawRepresentation.base64EncodedString())
        _ = try pair.checked()
        func sign(_ revision: UInt64, shape: SLBridgeLayout, action: SLBridgeAction = .wrongBook) throws -> (Data, SLBridgePayload) {
            let x = SLBridgePayload(action: action,layout:shape,minBuild:6,reason:action == .wrongBook ? .practice : .cards,
                                     revision:revision,serviceVersion:action == .wrongBook ? "A" : "B",version:1)
            let body = try SLBridgeContract.canonical(x)
            let signature = try signer.signature(for: Data("SL-bridge-manifest-v1\u{0}".utf8) + body)
            return (try SLBridgeContract.canonical(SLBridgeContract.Envelope(
                payload:body.base64EncodedString(),signature:signature.base64EncodedString())), x)
        }
        let (a, shapeA) = try sign(1, shape: .split)
        let (b, shapeB) = try sign(2, shape: .stack, action: .flashcards)
        guard try SLBridgeContract.verify(a,pair:pair,appBuild:6) == shapeA,
              try SLBridgeContract.shouldSave(shapeB,bytes:b,previous:shapeA,previousBytes:a),
              try !SLBridgeContract.shouldSave(shapeB,bytes:b,previous:shapeB,previousBytes:b)
        else { throw SLBridgeProblem.format }
        try mustFail { _ = try SLBridgeContract.verify(b,pair:pair,appBuild:5) }
        try mustFail { _ = try SLBridgeContract.verify(Data(b.dropLast()) + Data("x".utf8),pair:pair,appBuild:6) }
        try mustFail { _ = try SLBridgeContract.shouldSave(shapeA,bytes:a,previous:shapeB,previousBytes:b) }
        let (sameVersionVariant, conflict) = try sign(2,shape:.split)
        try mustFail { _ = try SLBridgeContract.shouldSave(conflict,bytes:sameVersionVariant,previous:shapeB,previousBytes:b) }
        func response(_ status:String="200 OK", _ type:String="application/json", _ tail:String="") -> Data {
            Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(b.count)\r\nConnection: close\r\n\(tail)\r\n".utf8) + b
        }
        guard try SLBridgeHTTPS.decodeResponse(response()) == b else { throw SLBridgeProblem.http }
        var calls = 0
        let recovered = try await SLBridgeHTTPS.retryingConnection {
            calls += 1
            if calls == 1 { return try SLBridgeHTTPS.decodeResponse(Data()) }
            return try SLBridgeHTTPS.decodeResponse(response())
        }
        guard recovered == b, calls == 2 else { throw SLBridgeProblem.http }
        for failure in [SLBridgeProblem.invalidTLS, .http, .timeout, .unavailable] {
            calls = 0
            do {
                _ = try await SLBridgeHTTPS.retryingConnection {
                    calls += 1
                    throw failure
                }
                throw SLBridgeProblem.disk
            } catch let error as SLBridgeProblem {
                let expected = failure == .timeout || failure == .unavailable ? 2 : 1
                guard error == failure, calls == expected else { throw SLBridgeProblem.http }
            }
        }
        try mustFail { _ = try SLBridgeHTTPS.decodeResponse(response("302 Found","application/json","Location: https://example.invalid/\r\n")) }
        try mustFail { _ = try SLBridgeHTTPS.decodeResponse(response("200 OK","text/html")) }
        try mustFail { _ = try SLBridgeHTTPS.decodeResponse(response("200 OK","application/json","Content-Length: \(b.count)\r\n")) }
        try mustFail { _ = try SLBridgeHTTPS.decodeResponse(response("200 OK","application/json","Transfer-Encoding: chunked\r\n")) }
        try mustFail { _ = try SLBridgeHTTPS.decodeResponse(response() + Data(repeating: 0,count:5000)) }
        let t = FileManager.default.temporaryDirectory.appending(path: "SL-Bridge-Apple-Canary-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: t, withIntermediateDirectories: false)
        let desk = t.appending(path: "SyntheticDesk.fixture")
        let progress = t.appending(path: "SyntheticProgress.fixture")
        let beforeDesk = Data("synthetic desk canary".utf8)
        let beforeProgress = Data("synthetic progress canary".utf8)
        try beforeDesk.write(to: desk)
        try beforeProgress.write(to: progress)
        let recordURL = t.appending(path: "OnlyBridgeLedger.json")
        defer {
            for item in [recordURL, desk, progress] { try? FileManager.default.removeItem(at: item) }
            try? FileManager.default.removeItem(at: t)
        }
        let actualStore = SLBridgeLocalStore(file: recordURL)
        try actualStore.save(.init(pair: pair, packet: a))
        guard try actualStore.load().packet == a else { throw SLBridgeProblem.disk }
        try actualStore.save(.init(pair: pair, packet: b))
        guard let current = try actualStore.load().packet, current == b,
            try SLBridgeContract.verify(current, pair: pair, appBuild: 6) == shapeB,
            try Data(contentsOf: desk) == beforeDesk,
            try Data(contentsOf: progress) == beforeProgress
        else { throw SLBridgeProblem.disk }
        print("SL_BRIDGE_SWIFT_CONTRACT_AND_CANARY_PASS")
    }
    static func mustFail(_ work: () throws -> Void) throws {
        do { try work() } catch { return }
        throw SLBridgeProblem.format
    }
}
