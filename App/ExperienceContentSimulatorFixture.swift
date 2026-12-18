import Foundation

/// This factory can never configure Release or a physical device. The simulator
/// branch stores only test data under a UUID-bound temporary directory and sends no network traffic.
@MainActor struct SLContentSimulatorFixture {
    let directory: URL
    let trust: SLContentTrust
    let session: SLContentGitHubSession

    static func current() -> Self? {
        #if DEBUG && targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        guard let idText = env["SL_CONTENT_TEST_ID"], let id = UUID(uuidString: idText),
              let mode = env["SL_CONTENT_TEST_MODE"],
              ["healthy", "bad-local", "bad-builtin"].contains(mode) else { return nil }
        return try? make(mode: mode, id: id)
        #else
        return nil
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    private static func make(mode: String, id: UUID) throws -> Self {
        let directory = URL.temporaryDirectory.appending(path: "SL-XCUI-content-\(id.uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacyFile = directory.appending(path: "ExperienceUpdateState.json")
        let ledger = directory.appending(path: "ExperienceContentState.json")
        let key = Data(base64Encoded: "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=")!
        let trust = try SLContentTrust(publicKey: key, floor: 5)
        let legacy = ExperienceUpdateStore(file: legacyFile, appBuild: 4)
        let store = SLContentStore(file: ledger, legacy: legacy, trust: trust)
        let signed = Data(base64Encoded: "U0xYVQEAs0J8epfvGBaTBF7rN00dg5lvNkiBEE0qgv5Z/dgU9V3b/Q7qhuNdbN41uLA3rVXPaPBLFJ57jZUyq+r2sOamBHsiZm9ybWF0Ijoic2wtZXhwZXJpZW5jZS11cGRhdGUiLCJzY2hlbWEiOjEsInJldmlzaW9uIjo3LCJtaW5pbXVtQnVpbGQiOjQsImRlbnNpdHkiOiJzcGFjaW91cyJ9")!

        switch mode {
        case "healthy":
            if !FileManager.default.fileExists(atPath: legacyFile.path) {
                let standard = ExperiencePack(format: "sl-experience-update", schema: 1, revision: 9000,
                                              minimumBuild: 4, density: .standard)
                try legacy.save(.builtIn.applying(standard, appBuild: 4))
            }
        case "bad-local":
            let before = try store.load()
            guard try before.pack(before.selection, trust: trust, build: 4)?.density == .spacious,
                  FileManager.default.fileExists(atPath: legacyFile.path) else {
                throw SLContentError.invalidStore
            }
            try Data("simulator-test-ledger-broken".utf8).write(to: ledger, options: .atomic)
        case "bad-builtin":
            // The distinct test did not create a legacy state or touch any user's records.
            guard !FileManager.default.fileExists(atPath: legacyFile.path) else { throw SLContentError.invalidStore }
            try Data("simulator-test-ledger-broken".utf8).write(to: ledger, options: .atomic)
        default: throw SLContentError.invalidStore
        }

        let client = SLGitHubContentClient(config: .init(clientID: "SimulatorOnly", repositoryID: 42, ownerID: 21, trust: trust)) { request, limit in
            guard request.httpMethod == "GET", request.url?.host == "api.github.com",
                  request.value(forHTTPHeaderField: "Authorization") == "Bearer ghu_sim_fixture_only"
            else { throw SLContentError.invalidResponse }
            let bytes: Data
            switch request.url?.path {
            case "/user":
                bytes = Data(#"{"login":"li2nengnai","id":21}"#.utf8)
            case "/repos/li2nengnai/SL":
                bytes = Data(#"{"id":42,"full_name":"li2nengnai/SL","private":true}"#.utf8)
            case "/repos/li2nengnai/SL/contents/ExperienceUpdates/latest.slx":
                bytes = try JSONSerialization.data(withJSONObject: [
                    "type": "file", "encoding": "base64", "size": signed.count,
                    "path": "ExperienceUpdates/latest.slx", "content": signed.base64EncodedString()
                ])
            default: throw SLContentError.invalidResponse
            }
            guard bytes.count <= limit else { throw SLContentError.invalidResponse }
            return (200, bytes)
        }
        let session = SLContentGitHubSession(client: client, intent: { .allowed }, setIntent: { _ in },
                                             restore: { .simulatorFixture(now: Date()) }, save: { _ in }, erase: {})
        return Self(directory: directory, trust: trust, session: session)
    }
    #endif
}
