import Foundation

private struct Failure: Error { let message: String }
private func require(_ ok: Bool, _ message: String) throws {
    if !ok { throw Failure(message: message) }
}
private func reject(_ wanted: SLContentError, _ operation: () async throws -> Void) async throws {
    do { try await operation(); throw Failure(message: "Expected \(wanted)") }
    catch let error as SLContentError { try require(error == wanted, "Wrong rejection: \(error), wanted \(wanted)") }
}

private actor FakeGitHub {
    var pollCount = 0
    var refreshCount = 0
    var revoked = false
    var mismatchedOwner = false
    var mismatchedRepo = false
    var isPrivate = true
    var holdNext = false
    private var heldFile: CheckedContinuation<Void, Never>?
    private var heldNotice: CheckedContinuation<Void, Never>?
    let v7: Data

    init(_ packet: Data) { v7 = packet }
    func revoke() { revoked = true }
    func ownerMismatch(_ value: Bool) { mismatchedOwner = value }
    func repoMismatch(_ value: Bool) { mismatchedRepo = value }
    func privacy(_ value: Bool) { isPrivate = value }
    func holdNextContent() { holdNext = true }
    func waitForHeldContent() async {
        guard heldFile == nil else { return }
        await withCheckedContinuation { heldNotice = $0 }
    }
    func releaseHeldContent() {
        let waiting = heldFile
        heldFile = nil
        waiting?.resume()
    }

    func send(_ request: URLRequest, limit: Int) async throws -> (Int, Data) {
        try require(limit <= 24_576 && request.url?.scheme == "https", "bounded HTTPS only")
        guard let url = request.url else { throw Failure(message: "missing URL") }
        let body = request.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
        try require(!body.contains("client_secret") && !body.contains("password"), "secretless Device Flow")
        let auth = request.value(forHTTPHeaderField: "Authorization")
        if url.host == "github.com" {
            try require(request.httpMethod == "POST" && auth == nil, "only provider flow")
            if url.path == "/login/device/code" {
                try require(body.contains("client_id=AppClientOnly") && body.contains("scope=offline_access"), "initial Device Flow")
                return reply("""
                {"device_code":"DEVICE-TEST-1234567890","user_code":"TEST-ONLY","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}
                """)
            }
            try require(url.path == "/login/oauth/access_token", "fixed token endpoint")
            if body.contains("grant_type=refresh_token") {
                refreshCount += 1
                try require(body.contains("refresh_token=ghr_test_only_001"), "using refreshed credential from fixture")
                return reply("""
                {"access_token":"ghu_test_only_002","refresh_token":"ghr_test_only_002","token_type":"bearer","expires_in":28800,"refresh_token_expires_in":15897600}
                """)
            }
            try require(body.contains("device_code=DEVICE-TEST-1234567890") && body.contains("repository_id=42"), "Device Flow bound to repository")
            pollCount += 1
            if pollCount == 1 { return reply(#"{"error":"authorization_pending"}"#) }
            if pollCount == 2 { return reply(#"{"error":"slow_down"}"#) }
            return reply("""
            {"access_token":"ghu_test_only_001","refresh_token":"ghr_test_only_001","token_type":"bearer","expires_in":28800,"refresh_token_expires_in":15897600}
            """)
        }
        try require(url.host == "api.github.com" && request.httpMethod == "GET" &&
                    auth?.hasPrefix("Bearer ghu_test_") == true, "fixed authorized read API")
        if url.path == "/user" {
            return mismatchedOwner ? reply(#"{"login":"another-owner","id":32}"#) : reply(#"{"login":"li2nengnai","id":21}"#)
        }
        if url.path == "/repos/li2nengnai/SL" {
            if revoked { return (404, Data()) }
            let info: [String: Any] = ["id": mismatchedRepo ? 999 : 42, "full_name": "li2nengnai/SL", "private": isPrivate]
            return (200, try JSONSerialization.data(withJSONObject: info))
        }
        try require(url.absoluteString ==
            "https://api.github.com/repos/li2nengnai/SL/contents/ExperienceUpdates/latest.slx?ref=main",
            "only pinned signed file")
        if holdNext {
            holdNext = false
            await withCheckedContinuation { continuation in
                heldFile = continuation
                let notify = heldNotice
                heldNotice = nil
                notify?.resume()
            }
        }
        let file: [String: Any] = ["type": "file", "path": "ExperienceUpdates/latest.slx",
                                    "encoding": "base64", "content": v7.base64EncodedString(), "size": v7.count]
        return (200, try JSONSerialization.data(withJSONObject: file))
    }

    private func reply(_ string: String) -> (Int, Data) { (200, Data(string.utf8)) }
}

@main struct SLContentHotUpdateProbe {
    @MainActor static func main() async throws {
        guard CommandLine.arguments.count == 2 else { throw Failure(message: "Need scratch fixtures") }
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        func fixture(_ name: String) throws -> Data { try Data(contentsOf: scratch.appendingPathComponent(name + ".slx")) }
        let key = Data(base64Encoded: "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=")!
        for raw in ["11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=",
                    "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURp=",
                    "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURq=",
                    "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURr="] {
            try require(SLGitHubContentConfiguration.releaseKey(raw) == nil,
                        "release trust must reject the public test key under every spelling")
        }
        let trust = try SLContentTrust(publicKey: key, floor: 5)
        let v7 = try fixture("v7")
        let mock = FakeGitHub(v7)
        let client = SLGitHubContentClient(config: .init(clientID: "AppClientOnly", repositoryID: 42, ownerID: 21, trust: trust)) { req, limit in
            try await mock.send(req, limit: limit)
        }

        var vault: SLGitHubContentClient.Token?
        var eraseFails = false
        var restoreCount = 0
        var sleeps: [UInt64] = []
        let journal = SLContentAuthorizationJournal(file: scratch.appendingPathComponent("authorization-intent"))
        func newSession() -> SLContentGitHubSession {
            SLContentGitHubSession(client: client, intent: journal.read, setIntent: journal.write,
                                   restore: { restoreCount += 1; return vault }, save: { vault = $0 },
                                   erase: {
                                       guard !eraseFails else { throw Failure(message: "Keychain denied deletion") }
                                       vault = nil
                                   }, pause: { sleeps.append($0) })
        }
        let session = newSession()
        let legacy = ExperienceUpdateStore(file: scratch.appendingPathComponent("legacy.json"), appBuild: 4)
        let installation = SLContentStore(file: scratch.appendingPathComponent("state.json"), legacy: legacy, trust: trust)
        let local = ExperiencePack(format: "sl-experience-update", schema: 1, revision: 90_000, minimumBuild: 4, density: .standard)
        try legacy.save(.builtIn.applying(local, appBuild: 4))
        let legacyBytes = try Data(contentsOf: legacy.file)

        try await reject(.noConnection) { _ = try await session.fetch() }
        try await session.connect { challenge in
            precondition(challenge.userCode == "TEST-ONLY")
        }
        try require(vault != nil && session.connected && sleeps == [5, 5, 10], "authorized with secretless poll/backoff")

        let receipt = try await session.fetch()
        try session.validateBeforeApply(receipt)
        try require(!FileManager.default.fileExists(atPath: installation.file.path), "fetch does not commit on its own")
        let starting = try installation.load()
        guard case .apply(let next, let pack) = try starting.online(receipt.envelope, trust: trust, build: 4) else {
            throw Failure(message: "high offline revision blocked online")
        }
        try require(pack.revision == 7 && pack.density == .spacious && next.local.highestRevision == 90_000,
                    "independent local/online watermarks")
        try installation.save(next)
        let reopened = try installation.load()
        guard case .current = try reopened.online(v7, trust: trust, build: 4) else {
            throw Failure(message: "same active release must report current")
        }
        try installation.save(reopened.restored())
        let afterRollback = try installation.load()
        try require(afterRollback.selection == .local(local), "rollback restores prior selection")
        try await reject(.rolledBackRelease) { _ = try afterRollback.online(v7, trust: trust, build: 4) }
        try await reject(.oldRelease) { _ = try afterRollback.online(fixture("v6"), trust: trust, build: 4) }
        try await reject(.conflictingRelease) { _ = try afterRollback.online(fixture("conflict"), trust: trust, build: 4) }
        try await reject(.invalidSignature) { _ = try afterRollback.online(fixture("corrupt"), trust: trust, build: 4) }
        for sample in ["future", "duplicate"] {
            do {
                _ = try afterRollback.online(fixture(sample), trust: trust, build: 4)
                throw Failure(message: "must reject " + sample)
            } catch is ExperienceUpdateError {}
        }
        guard case .apply(let changed, _) = try afterRollback.online(fixture("v8"), trust: trust, build: 4) else {
            throw Failure(message: "new online version should work")
        }
        try installation.save(changed)
        try require(try Data(contentsOf: legacy.file) == legacyBytes, "legacy file remains read only")

        guard let before = vault else { throw Failure(message: "missing fixture authorization") }
        await mock.ownerMismatch(true)
        try await reject(.permissionLost) { try await client.checkOwnerAndRepo(before) }
        await mock.ownerMismatch(false)
        await mock.repoMismatch(true)
        try await reject(.permissionLost) { try await client.checkOwnerAndRepo(before) }
        await mock.repoMismatch(false)
        await mock.privacy(false)
        try await reject(.permissionLost) { try await client.checkOwnerAndRepo(before) }
        await mock.privacy(true)
        _ = try await client.refresh(before)

        // The older network response is actually held over an await. Session cancellation
        // revokes its generation even when the transport itself disregards cancellation.
        await mock.holdNextContent()
        let late = Task { try await session.fetch() }
        await mock.waitForHeldContent()
        session.cancel()
        await mock.releaseHeldContent()
        try await reject(.cancelled) { _ = try await late.value }
        try await reject(.cancelled) { try session.validateBeforeApply(receipt) }
        try require(try installation.load() == changed, "cancelled network completion cannot update layout")

        eraseFails = true
        try await reject(.signoutPending) { try session.disconnect() }
        try require(vault != nil && !session.connected && session.needsCleanup, "failed deletion keeps recovery visible")
        try require(try journal.read() == .clearing, "signout intent is durable before erasing Keychain")
        let restart = newSession()
        try require(restoreCount == 0 && !restart.connected && restart.needsCleanup, "cold launch may not read old Keychain")
        try await reject(.noConnection) { _ = try await restart.fetch() }
        eraseFails = false
        try restart.disconnect()
        try require(try journal.read() == .signedOut && vault == nil && !restart.needsCleanup, "retry cleared access")
        let secondRestart = newSession()
        try require(restoreCount == 0 && !secondRestart.connected, "successful retry stays signed out after restart")
        try await secondRestart.connect { _ in }
        await mock.revoke()
        try await reject(.permissionLost) { _ = try await secondRestart.fetch() }
        try require(vault == nil && !secondRestart.connected, "detected revocation clears this device")
        try require(try installation.load() == changed, "revocation does not change applied layout")

        let fallbackLegacy = ExperienceUpdateStore(file: scratch.appendingPathComponent("fallback-legacy.json"), appBuild: 4)
        let corruptURL = scratch.appendingPathComponent("fallback-ledger.json")
        let fallbackStore = SLContentStore(file: corruptURL, legacy: fallbackLegacy, trust: trust)
        try fallbackLegacy.save(.builtIn.applying(local, appBuild: 4))
        let baseline = try fallbackStore.load()
        guard case .apply(let visibleOnline, _) = try baseline.online(v7, trust: trust, build: 4) else {
            throw Failure(message: "expected a visible online roomy layout")
        }
        try fallbackStore.save(visibleOnline)
        let onlineReopen = fallbackStore.loadWithFallback()
        try require(onlineReopen.fallback == nil, "healthy ledger must not fall back")
        let onlinePack = try onlineReopen.history.pack(onlineReopen.history.selection, trust: trust, build: 4)
        try require(onlinePack?.density == .spacious, "fixture actually starts in online spacious")
        let damaged = Data("damaged-fixture".utf8)
        try damaged.write(to: corruptURL, options: .atomic)
        let localReopen = fallbackStore.loadWithFallback()
        try require(localReopen.fallback == .local(.standard), "cold load must describe local standard")
        let visibleLocal = try localReopen.history.pack(localReopen.history.selection, trust: trust, build: 4)
        try require(visibleLocal == local, "cold load really uses old local pack")
        let noLocal = ExperienceUpdateStore(file: scratch.appendingPathComponent("not-created.json"), appBuild: 4)
        let builtInReopen = SLContentStore(file: corruptURL, legacy: noLocal, trust: trust).loadWithFallback()
        try require(builtInReopen.fallback == .builtIn && builtInReopen.history.selection == .builtIn,
                    "missing legacy falls back to built-in")
        try require(try Data(contentsOf: corruptURL) == damaged, "cold fallback never overwrites damaged ledger")

        var gate = SLUpdateRequestGate()
        let oldGateTicket = gate.start()
        gate.cancel()
        let new = gate.start()
        try require(!gate.permits(oldGateTicket) && gate.permits(new), "late check invalidated")
        print("SL_PRIVATE_CONTENT_UPDATE_SWIFT_PROBE_PASS")
    }
}
