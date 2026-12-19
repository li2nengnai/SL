import CryptoKit
import Foundation

enum SLContentError: LocalizedError, Equatable {
    case badConfiguration, invalidSignature, invalidStore, oldRelease, conflictingRelease, rolledBackRelease
    case noConnection, permissionLost, missingFile, invalidResponse, expiredCode, cancelled
    case signoutPending, signoutUnconfirmed

    var errorDescription: String? {
        switch self {
        case .badConfiguration: return "暂未配置可信的私人更新源。"
        case .invalidSignature: return "更新包未通过验证，未改变当前间距。"
        case .invalidStore: return "无法核对本机更新记录，未覆盖原记录。"
        case .oldRelease: return "线上包早于已接受版本，未改变当前间距。"
        case .conflictingRelease: return "线上版本号相同但内容不同，未应用。"
        case .rolledBackRelease: return "这版已用过。退回后不会自动重新应用同版。"
        case .noConnection: return "请先连接你自己的 GitHub。"
        case .permissionLost: return "这次检查发现 GitHub 授权无效，未应用更新。"
        case .missingFile: return "暂未找到私人更新包，或你的授权不含此文件。"
        case .invalidResponse: return "没有收到完整可信的回应，未更新。"
        case .expiredCode: return "GitHub 连接码已过期，请重新连接。"
        case .cancelled: return "操作已取消。"
        case .signoutPending: return "暂未完成清除。本机已停止使用原授权，可重试清除。"
        case .signoutUnconfirmed: return "无法确认断开能否保留到重启。此会话已禁用，可重试或到 GitHub 撤销授权。"
        }
    }
}

struct SLContentTrust: Sendable {
    static let magic = Data([0x53, 0x4C, 0x58, 0x55, 0x01, 0x00])
    static let maxEnvelope = 70 + ExperiencePack.maximumBytes
    let publicKey: Data
    let floor: UInt32

    init(publicKey: Data, floor: UInt32) throws {
        guard publicKey.count == 32, (1...ExperiencePack.maximumRevision).contains(floor),
              (try? Curve25519.Signing.PublicKey(rawRepresentation: publicKey)) != nil else {
            throw SLContentError.badConfiguration
        }
        self.publicKey = publicKey
        self.floor = floor
    }

    func verify(_ envelope: Data, appBuild: UInt32, enforceFloor: Bool) throws -> ExperiencePack {
        guard (71...Self.maxEnvelope).contains(envelope.count),
              envelope.starts(with: Self.magic) else { throw SLContentError.invalidSignature }
        let signature = Data(envelope.dropFirst(6).prefix(64))
        let payload = Data(envelope.dropFirst(70))
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard key.isValidSignature(signature, for: Self.magic + payload) else { throw SLContentError.invalidSignature }
        let pack = try ExperiencePack.decode(payload, appBuild: appBuild)
        guard !enforceFloor || pack.revision >= floor else { throw SLContentError.oldRelease }
        return pack
    }
}

/// The offline and online version ledgers never advance each other.
/// The selection/previous pair describes the layout actually used, regardless of its source.
struct SLContentHistory: Codable, Equatable {
    enum Selection: Codable, Equatable {
        case builtIn
        case local(ExperiencePack)
        case signed(Data)
    }

    var local: ExperienceUpdateState
    private(set) var selection: Selection
    private(set) var previous: Selection?
    private(set) var latestSigned: Data?
    let schema: UInt32

    init(legacy: ExperienceUpdateState = .builtIn) {
        schema = 1
        local = legacy
        selection = legacy.active.map { .local($0) } ?? .builtIn
        previous = legacy.canRestore ? (legacy.previous.map { .local($0) } ?? .builtIn) : nil
        latestSigned = nil
    }

    enum Offer {
        case current
        case apply(SLContentHistory, ExperiencePack)
    }

    func online(_ env: Data, trust: SLContentTrust, build: UInt32) throws -> Offer {
        let incoming = try trust.verify(env, appBuild: build, enforceFloor: true)
        if let latestSigned {
            let accepted = try trust.verify(latestSigned, appBuild: build, enforceFloor: false)
            guard incoming.revision >= accepted.revision else { throw SLContentError.oldRelease }
            if incoming.revision == accepted.revision {
                guard incoming == accepted else { throw SLContentError.conflictingRelease }
                if case .signed(let shown) = selection,
                   try trust.verify(shown, appBuild: build, enforceFloor: false) == accepted { return .current }
                throw SLContentError.rolledBackRelease
            }
        }
        var history = self
        history.latestSigned = env
        history.previous = selection
        history.selection = .signed(env)
        return .apply(history, incoming)
    }

    func applyingLocal(_ pack: ExperiencePack, build: UInt32) throws -> Self {
        var updated = self
        updated.local = try local.applying(pack, appBuild: build)
        updated.previous = selection
        updated.selection = .local(pack)
        return updated
    }

    func restored() throws -> Self {
        guard let previous else { throw ExperienceUpdateError.nothingToRestore }
        var updated = self
        updated.selection = previous
        updated.previous = nil
        return updated
    }

    func pack(_ value: Selection, trust: SLContentTrust?, build: UInt32) throws -> ExperiencePack? {
        switch value {
        case .builtIn: return nil
        case .local(let pack):
            try pack.validate(appBuild: build)
            return pack
        case .signed(let envelope):
            guard let trust else { throw SLContentError.invalidStore }
            return try trust.verify(envelope, appBuild: build, enforceFloor: false)
        }
    }

    func validate(trust: SLContentTrust?, build: UInt32) throws {
        guard schema == 1 else { throw SLContentError.invalidStore }
        try local.validate(appBuild: build)
        let high = try latestSigned.flatMap { try pack(.signed($0), trust: trust, build: build) }
        for choice in [Optional(selection), previous].compactMap({ $0 }) {
            let value = try pack(choice, trust: trust, build: build)
            switch choice {
            case .builtIn: continue
            case .local:
                guard let value, value.revision <= local.highestRevision else { throw SLContentError.invalidStore }
            case .signed:
                guard let value, let high, value.revision <= high.revision,
                      value.revision < high.revision || value == high else { throw SLContentError.invalidStore }
            }
        }
    }
}

struct SLContentStore {
    static let maxBytes = 24 * 1024
    let file: URL
    let legacy: ExperienceUpdateStore
    let trust: SLContentTrust?

    func load() throws -> SLContentHistory {
        // The audited v2 file is a read-only migration source, never promoted into signed history.
        guard FileManager.default.fileExists(atPath: file.path) else { return try SLContentHistory(legacy: legacy.load()) }
        let bits = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard bits.isRegularFile == true, bits.isSymbolicLink != true, (bits.fileSize ?? 0) <= Self.maxBytes else {
            throw SLContentError.invalidStore
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: Self.maxBytes + 1) ?? Data()
        guard bytes.count <= Self.maxBytes, try handle.read(upToCount: 1)?.isEmpty != false else {
            throw SLContentError.invalidStore
        }
        let value = try JSONDecoder().decode(SLContentHistory.self, from: bytes)
        try value.validate(trust: trust, build: legacy.appBuild)
        return value
    }

    enum Fallback: Equatable {
        case local(ExperienceDensity)
        case builtIn

        var title: String {
            switch self {
            case .local(let density): return "本地\(density.title)"
            case .builtIn: return "App 内置标准间距"
            }
        }
    }

    func loadWithFallback() -> (history: SLContentHistory, fallback: Fallback?) {
        do { return (try load(), nil) }
        catch {
            if let previous = try? legacy.load(), let saved = previous.active {
                return (SLContentHistory(legacy: previous), .local(saved.density))
            }
            return (SLContentHistory(), .builtIn)
        }
    }

    func save(_ value: SLContentHistory) throws {
        try value.validate(trust: trust, build: legacy.appBuild)
        let bytes = try JSONEncoder().encode(value)
        guard bytes.count <= Self.maxBytes else { throw SLContentError.invalidStore }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
    }
}

struct SLUpdateRequestGate {
    private var active: UUID?
    mutating func start() -> UUID { let id = UUID(); active = id; return id }
    func permits(_ id: UUID) -> Bool { active == id }
    mutating func cancel() { active = nil }
}
