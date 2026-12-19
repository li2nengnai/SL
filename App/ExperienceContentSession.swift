import Foundation

enum SLContentAuthorizationIntent: String {
    case signedOut = "signed-out-v1"
    case allowed = "allowed-v1"
    case clearing = "clear-before-reconnect-v1"
}

/// Separate from layout persistence and from Keychain. Only a durably allowed
/// marker permits loading a token at startup; missing/corrupt markers never do.
struct SLContentAuthorizationJournal {
    let file: URL

    func read() throws -> SLContentAuthorizationIntent {
        guard FileManager.default.fileExists(atPath: file.path) else { return .signedOut }
        let bytes = try ExperiencePack.readSmallFile(file)
        guard let raw = String(data: bytes, encoding: .ascii),
              let value = SLContentAuthorizationIntent(rawValue: raw) else { throw SLContentError.signoutPending }
        return value
    }

    func write(_ intent: SLContentAuthorizationIntent) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(intent.rawValue.utf8).write(to: file, options: .atomic)
    }
}

/// App-main actor serializes identity changes. A cancelled attempt can never replace a
/// new session or write an older result. No polling happens except while user is connecting.
@MainActor final class SLContentGitHubSession {
    private var token: SLGitHubContentClient.Token?
    private var generation = UUID()
    private let client: SLGitHubContentClient
    private let setIntent: (SLContentAuthorizationIntent) throws -> Void
    private let save: (SLGitHubContentClient.Token) throws -> Void
    private let erase: () throws -> Void
    private let pause: (UInt64) async throws -> Void

    var connected: Bool { token != nil && !needsCleanup }
    private(set) var needsCleanup = false

    init(client: SLGitHubContentClient, intent: () throws -> SLContentAuthorizationIntent,
         setIntent: @escaping (SLContentAuthorizationIntent) throws -> Void,
         restore: () throws -> SLGitHubContentClient.Token?,
         save: @escaping (SLGitHubContentClient.Token) throws -> Void, erase: @escaping () throws -> Void,
         pause: @escaping (UInt64) async throws -> Void = { seconds in try await Task.sleep(for: .seconds(Int(seconds))) }) {
        self.client = client
        self.setIntent = setIntent
        self.save = save
        self.erase = erase
        self.pause = pause
        do {
            switch try intent() {
            case .signedOut: break
            case .clearing: needsCleanup = true
            case .allowed: token = try restore()
            }
        } catch {
            token = nil
            needsCleanup = true
        }
    }

    func cancel() { generation = UUID() }

    func disconnect() throws {
        cancel()
        token = nil
        needsCleanup = true
        do { try setIntent(.clearing) }
        catch {
            // If the journal is unwritable, verified deletion still prevents resurrection.
            do { try erase() }
            catch { throw SLContentError.signoutUnconfirmed }
            // Keep retry visible if the journal is unwritable; across restarts no token remains.
            throw SLContentError.signoutPending
        }

        do {
            try erase()
            try setIntent(.signedOut)
        } catch {
            // The durable marker keeps this App from loading the old token on restart.
            throw SLContentError.signoutPending
        }
        needsCleanup = false
    }

    private func check(_ expected: UUID) throws {
        try Task.checkCancellation()
        guard generation == expected else { throw SLContentError.cancelled }
    }

    func connect(displayCode: (SLGitHubContentClient.DeviceCode) -> Void) async throws {
        guard !needsCleanup else { throw SLContentError.signoutPending }
        let current = generation
        let challenge = try await client.begin()
        try check(current)
        displayCode(challenge)
        var interval = challenge.interval
        while client.now() < challenge.expires {
            try await pause(interval)
            try check(current)
            let response = try await client.poll(challenge)
            try check(current)
            switch response {
            case .pending: continue
            case .slower: interval += 5
            case .approved(let newToken):
                try await client.checkOwnerAndRepo(newToken)
                try check(current)
                // Never leave a new Keychain entry eligible for restoration on a partial write.
                try setIntent(.clearing)
                needsCleanup = true
                do {
                    try save(newToken)
                    try setIntent(.allowed)
                } catch {
                    token = nil
                    throw SLContentError.signoutPending
                }
                needsCleanup = false
                token = newToken
                return
            }
        }
        throw SLContentError.expiredCode
    }

    struct Download {
        let envelope: Data
        fileprivate let generation: UUID
        fileprivate let expires: Date
    }

    func fetch() async throws -> Download {
        let current = generation
        guard !needsCleanup, var currentToken = token else { throw SLContentError.noConnection }
        do {
            if !currentToken.usable(now: client.now()) {
                currentToken = try await client.refresh(currentToken)
                try check(current)
                try save(currentToken)
                token = currentToken
            }
            let envelope = try await client.fetchEnvelope(currentToken)
            try check(current)
            try await client.checkOwnerAndRepo(currentToken)
            try check(current)
            guard currentToken.expires > client.now() else { throw SLContentError.permissionLost }
            return Download(envelope: envelope, generation: current, expires: currentToken.expires)
        } catch let error as SLContentError where error == .permissionLost {
            if generation == current { try disconnect() }
            throw error
        }
    }

    func validateBeforeApply(_ download: Download) throws {
        try check(download.generation)
        guard !needsCleanup, token != nil, download.expires > client.now() else { throw SLContentError.permissionLost }
    }
}
