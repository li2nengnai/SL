import Foundation
import Security

struct SLGitHubContentConfiguration {
    let clientID: String
    let repositoryID: UInt64
    let ownerID: UInt64
    let trust: SLContentTrust

    static func bundled(_ bundle: Bundle = .main) -> Self? {
        guard let client = bundle.object(forInfoDictionaryKey: "SLContentGitHubClientID") as? String,
              (12...128).contains(client.utf8.count), asciiIdentifier(client),
              let repoText = bundle.object(forInfoDictionaryKey: "SLContentGitHubRepositoryID") as? String,
              let repo = UInt64(repoText), repo > 0,
              let ownerText = bundle.object(forInfoDictionaryKey: "SLContentGitHubOwnerID") as? String,
              let owner = UInt64(ownerText), owner > 0,
              let revisionText = bundle.object(forInfoDictionaryKey: "SLContentMinimumRevision") as? String,
              let revision = UInt32(revisionText),
              let raw = bundle.object(forInfoDictionaryKey: "SLContentSigningPublicKey") as? String,
              let key = releaseKey(raw),
              let trust = try? SLContentTrust(publicKey: key, floor: revision) else { return nil }
        return Self(clientID: client, repositoryID: repo, ownerID: owner, trust: trust)
    }

    static func releaseKey(_ base64: String) -> Data? {
        // Compare the decoded value: alternate Base64 padding bits may decode to the same key.
        let publicFixture = Data(base64Encoded: "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=")!
        guard let key = Data(base64Encoded: base64), key.count == 32, key != publicFixture,
              !key.allSatisfy({ $0 == 0 }) else { return nil }
        return key
    }

    fileprivate static func asciiIdentifier(_ value: String) -> Bool {
        value.utf8.allSatisfy {
            (0x30...0x39).contains($0) || (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0)
                || $0 == 0x5F || $0 == 0x2D
        }
    }
}

struct SLGitHubContentClient {
    static let devicePage = URL(string: "https://github.com/login/device")!
    private static let startURL = URL(string: "https://github.com/login/device/code")!
    private static let tokenURL = URL(string: "https://github.com/login/oauth/access_token")!
    private static let ownerURL = URL(string: "https://api.github.com/user")!
    private static let repoURL = URL(string: "https://api.github.com/repos/li2nengnai/SL")!
    static let contentPath = "ExperienceUpdates/latest.slx"
    private static let contentURL = URL(string: "https://api.github.com/repos/li2nengnai/SL/contents/ExperienceUpdates/latest.slx?ref=main")!
    let config: SLGitHubContentConfiguration
    let send: @Sendable (URLRequest, Int) async throws -> (Int, Data)
    var now: @Sendable () -> Date = { Date() }

    init(config: SLGitHubContentConfiguration,
         send: (@Sendable (URLRequest, Int) async throws -> (Int, Data))? = nil) {
        self.config = config
        self.send = send ?? { request, limit in try await Self.sendBounded(request, limit: limit) }
    }

    struct DeviceCode {
        let code: String
        let userCode: String
        let expires: Date
        let interval: UInt64
    }

    struct Token: Codable {
        fileprivate let access: String
        fileprivate let refresh: String
        let expires: Date
        let refreshExpires: Date

        func usable(now: Date) -> Bool { expires.timeIntervalSince(now) > 30 }

        #if DEBUG && targetEnvironment(simulator)
        static func simulatorFixture(now: Date) -> Self {
            Self(access: "ghu_sim_fixture_only", refresh: "ghr_sim_fixture_only",
                 expires: now.addingTimeInterval(3600), refreshExpires: now.addingTimeInterval(7200))
        }
        #endif
    }

    enum Poll {
        case pending, slower, approved(Token)
    }

    func begin() async throws -> DeviceCode {
        struct Code: Decodable {
            let device_code: String
            let user_code: String
            let verification_uri: String
            let expires_in: UInt64
            let interval: UInt64?
        }
        let request = Self.form(Self.startURL, ["client_id": config.clientID, "scope": "offline_access"])
        let data = try await checked(request, limit: 4096)
        let c = try JSONDecoder().decode(Code.self, from: data)
        let delay = c.interval ?? 5
        guard c.verification_uri == Self.devicePage.absoluteString,
              (1...1800).contains(c.expires_in), (1...60).contains(delay),
              (20...128).contains(c.device_code.utf8.count), (6...20).contains(c.user_code.utf8.count),
              SLGitHubContentConfiguration.asciiIdentifier(c.device_code),
              SLGitHubContentConfiguration.asciiIdentifier(c.user_code) else { throw SLContentError.invalidResponse }
        return DeviceCode(code: c.device_code, userCode: c.user_code,
                          expires: now().addingTimeInterval(Double(c.expires_in)), interval: max(5, delay))
    }

    func poll(_ code: DeviceCode) async throws -> Poll {
        guard code.expires > now() else { throw SLContentError.expiredCode }
        let d = try await checked(Self.form(Self.tokenURL, ["client_id": config.clientID,
            "device_code": code.code, "repository_id": String(config.repositoryID),
            "grant_type": "urn:ietf:params:oauth:grant-type:device_code"]), limit: 8192)
        return try parseToken(d, canWait: true)
    }

    func refresh(_ old: Token) async throws -> Token {
        guard old.refreshExpires > now() else { throw SLContentError.permissionLost }
        // GitHub's refresh endpoint explicitly omits client_secret for Device Flow tokens.
        let d = try await checked(Self.form(Self.tokenURL, ["client_id": config.clientID,
            "refresh_token": old.refresh, "grant_type": "refresh_token"]), limit: 8192)
        guard case .approved(let value) = try parseToken(d, canWait: false) else { throw SLContentError.invalidResponse }
        return value
    }

    func checkOwnerAndRepo(_ token: Token) async throws {
        struct Owner: Decodable { let login: String; let id: UInt64 }
        struct Repo: Decodable {
            let id: UInt64
            let full_name: String
            let isPrivate: Bool
            enum CodingKeys: String, CodingKey { case id, full_name; case isPrivate = "private" }
        }
        let who = try JSONDecoder().decode(Owner.self, from: try await checked(Self.api(Self.ownerURL, token), limit: 16_384))
        guard who.id == config.ownerID, who.login.lowercased() == "li2nengnai" else { throw SLContentError.permissionLost }
        let repo = try JSONDecoder().decode(Repo.self, from: try await checked(Self.api(Self.repoURL, token), limit: 24_576))
        guard repo.id == config.repositoryID, repo.full_name.lowercased() == "li2nengnai/sl", repo.isPrivate else {
            throw SLContentError.permissionLost
        }
    }

    func fetchEnvelope(_ token: Token) async throws -> Data {
        struct File: Decodable { let type: String; let path: String; let encoding: String; let size: Int; let content: String }
        let data = try await checked(Self.api(Self.contentURL, token), limit: 12_288, missingIsFile: true)
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.type == "file", file.path == Self.contentPath, file.encoding == "base64",
              (71...SLContentTrust.maxEnvelope).contains(file.size) else { throw SLContentError.invalidResponse }
        let singleLine = file.content.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        guard let envelope = Data(base64Encoded: singleLine), envelope.count == file.size else {
            throw SLContentError.invalidResponse
        }
        return envelope
    }

    private func parseToken(_ data: Data, canWait: Bool) throws -> Poll {
        struct Response: Decodable {
            let access_token: String?; let refresh_token: String?
            let expires_in: Int?; let refresh_token_expires_in: Int?
            let token_type: String?; let error: String?
        }
        let r = try JSONDecoder().decode(Response.self, from: data)
        if let error = r.error {
            switch error {
            case "authorization_pending" where canWait: return .pending
            case "slow_down" where canWait: return .slower
            case "expired_token" where canWait: throw SLContentError.expiredCode
            case "access_denied", "bad_refresh_token", "expired_token": throw SLContentError.permissionLost
            default: throw SLContentError.invalidResponse
            }
        }
        func valid(_ value: String, _ prefix: String) -> Bool {
            value.hasPrefix(prefix) && (8...512).contains(value.utf8.count)
                && SLGitHubContentConfiguration.asciiIdentifier(value)
        }
        guard let a = r.access_token, let f = r.refresh_token, valid(a, "ghu_"), valid(f, "ghr_"),
              r.token_type?.lowercased() == "bearer",
              let e = r.expires_in, (1...28_800).contains(e),
              let until = r.refresh_token_expires_in, (1...15_897_600).contains(until)
        else { throw SLContentError.invalidResponse }
        let instant = now()
        return .approved(Token(access: a, refresh: f, expires: instant.addingTimeInterval(Double(e)),
                               refreshExpires: instant.addingTimeInterval(Double(until))))
    }

    private func checked(_ request: URLRequest, limit: Int, missingIsFile: Bool = false) async throws -> Data {
        try Task.checkCancellation()
        let (status, body) = try await send(request, limit)
        try Task.checkCancellation()
        // Treat rate limiting / temporary service failures as retryable, not revoked credentials.
        if status == 401 { throw SLContentError.permissionLost }
        if missingIsFile && status == 404 { throw SLContentError.missingFile }
        if !missingIsFile && status == 404 { throw SLContentError.permissionLost }
        guard status == 200, body.count <= limit, !body.isEmpty else { throw SLContentError.invalidResponse }
        return body
    }

    private static func form(_ url: URL, _ values: [String: String]) -> URLRequest {
        var encoded = URLComponents()
        encoded.queryItems = values.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = Data((encoded.percentEncodedQuery ?? "").utf8)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private static func api(_ url: URL, _ token: Token) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("Bearer " + token.access, forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2026-03-10", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }

    private static func sendBounded(_ request: URLRequest, limit: Int) async throws -> (Int, Data) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration, delegate: SLRejectGitHubRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.url == request.url else { throw SLContentError.invalidResponse }
        guard http.statusCode == 200 else { return (http.statusCode, Data()) }
        guard http.value(forHTTPHeaderField: "Content-Range") == nil, http.expectedContentLength <= Int64(limit),
              ["application/json", "application/vnd.github+json"].contains(http.mimeType?.lowercased() ?? "")
        else { throw SLContentError.invalidResponse }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw SLContentError.invalidResponse }
            data.append(byte)
        }
        return (http.statusCode, data)
    }
}

private final class SLRejectGitHubRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct SLContentTokenVault {
    let account: String
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.li2nengnai.sl.private-content-device-flow.v1",
         kSecAttrAccount as String: account, kSecAttrSynchronizable as String: false]
    }

    func read() throws -> SLGitHubContentClient.Token? {
        var match = query
        match[kSecReturnData as String] = true
        match[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let code = SecItemCopyMatching(match as CFDictionary, &result)
        if code == errSecItemNotFound { return nil }
        guard code == errSecSuccess, let data = result as? Data, data.count <= 4096 else { throw SLContentError.noConnection }
        return try JSONDecoder().decode(SLGitHubContentClient.Token.self, from: data)
    }

    func save(_ token: SLGitHubContentClient.Token) throws {
        let data = try JSONEncoder().encode(token)
        let attributes: [String: Any] = [kSecValueData as String: data,
                                         kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw SLContentError.noConnection }
        let add = SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        guard add == errSecSuccess else { throw SLContentError.noConnection }
    }

    func clear() throws {
        let result = SecItemDelete(query as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw SLContentError.noConnection }
    }
}
