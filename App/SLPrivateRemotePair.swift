import Foundation
import Security

enum SLPrivateRemoteIssue: Error { case format, certificate, code, storage }

/// A separate trust namespace: no URLs, no login secrets, no update signing key.
struct SLPrivateRemotePair: Codable, Equatable, Sendable {
    static let requiredPurpose = "sl.remote.view"
    static let portNumber: UInt16 = 18_756
    static let rootName = "SL Private Remote Viewing Root"
    static let maxBytes = 4_096
    let host: String
    let leafSHA256: String
    let port: UInt16
    let purpose: String
    let rootDER: String
    let version: UInt8

    static func parse(_ bytes: Data) throws -> Self {
        guard (1...maxBytes).contains(bytes.count),
              let pair = try? SLBridgeContract.exact(Self.self, bytes),
              pair.version == 1, pair.purpose == requiredPurpose, pair.port == portNumber,
              isTailnetIPv4(pair.host), pair.leafSHA256.utf8.count == 64,
              pair.leafSHA256.utf8.allSatisfy(isLowerHex)
        else { throw SLPrivateRemoteIssue.format }
        guard pair.anchor() != nil else { throw SLPrivateRemoteIssue.certificate }
        return pair
    }

    static func isTailnetIPv4(_ address: String) -> Bool {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        return parts.count == 4 && octets.count == 4
            && octets.map { String($0) }.joined(separator: ".") == address
            && octets[0] == 100 && (64...127).contains(octets[1])
    }

    private static func isLowerHex(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (97...102).contains(byte)
    }

    static func confirmed(_ bytes: Data, code: String) throws -> Self {
        let pair = try parse(bytes)
        let value = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // The computer displays this independently. It is not a password or a network message.
        let digest = SLBridgeContract.sha(bytes)
        guard value.utf8.count == 12, value.utf8.allSatisfy(isLowerHex),
              value == String(digest.prefix(12)) else { throw SLPrivateRemoteIssue.code }
        return pair
    }

    var endpoint: URL? { URL(string: "wss://\(host):\(port)/sl-remote/view/v1") }

    private func anchor() -> SecCertificate? {
        guard let der = SLBridgeContract.decodeB64(rootDER), (128...2_500).contains(der.count),
              let ca = SecCertificateCreateWithData(nil, der as CFData) else { return nil }
        var name: CFString?
        guard SecCertificateCopyCommonName(ca, &name) == errSecSuccess,
              let name, name as String == Self.rootName else { return nil }
        return ca
    }

    func validates(_ trust: SecTrust) -> Bool {
        guard let bytes = SLBridgeContract.decodeB64(rootDER), let ca = anchor(),
              SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, host as CFString)) == errSecSuccess,
              SecTrustSetAnchorCertificates(trust, [ca] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess,
              SecTrustSetNetworkFetchAllowed(trust, false) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil),
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              chain.count == 2, let leaf = chain.first, let root = chain.last,
              SecCertificateCopyData(root) as Data == bytes
        else { return false }
        return SLBridgeContract.sha(SecCertificateCopyData(leaf) as Data) == leafSHA256
    }
}

@MainActor
enum SLPrivateRemotePairStore {
    private static var key: [String: Any] {
        var account = "confirmed-public-profile"
        #if DEBUG && targetEnvironment(simulator)
        if let fixture = ProcessInfo.processInfo.environment["SL_EXPERIENCE_UI_FIXTURE"],
           let id = UUID(uuidString: fixture) {
            account = "fixture-" + id.uuidString
        }
        #endif
        return [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.li2nengnai.sl.private-remote-view.v1",
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: false]
    }

    static func load() throws -> SLPrivateRemotePair? {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw SLPrivateRemoteIssue.storage }
        return try SLPrivateRemotePair.parse(data)
    }

    static func confirmAndSave(_ bytes: Data, code: String) throws -> SLPrivateRemotePair {
        let pair = try SLPrivateRemotePair.confirmed(bytes, code: code)
        var item = key
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = bytes
        let created = SecItemAdd(item as CFDictionary, nil)
        if created == errSecSuccess { return pair }
        guard created == errSecDuplicateItem,
              SecItemUpdate(key as CFDictionary, [kSecValueData as String: bytes] as CFDictionary) == errSecSuccess
        else { throw SLPrivateRemoteIssue.storage }
        return pair
    }

    static func remove() throws {
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SLPrivateRemoteIssue.storage }
    }
}
