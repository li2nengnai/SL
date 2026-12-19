import Foundation

enum ExperienceDensity: String, Codable, Equatable {
    case standard
    case spacious

    var title: String {
        switch self {
        case .standard: return "标准间距"
        case .spacious: return "宽松间距"
        }
    }
}

enum ExperienceUpdateError: LocalizedError, Equatable {
    case invalidFile, tooLarge, newerAppRequired, staleRevision, nothingToRestore

    var errorDescription: String? {
        switch self {
        case .invalidFile: return "这不是有效的 SL 体验更新包。"
        case .tooLarge: return "体验更新包太大，最多 4 KB。"
        case .newerAppRequired: return "这份体验包需要更新的 SL 安装包。"
        case .staleRevision: return "这个版本已用过，或早于当前更新记录。"
        case .nothingToRestore: return "没有可恢复的上一版。"
        }
    }
}

struct ExperiencePack: Codable, Equatable {
    static let maximumBytes = 4096
    static let maximumRevision: UInt32 = 999_999
    private static let fields: Set<String> = ["format", "schema", "revision", "minimumBuild", "density"]

    let format: String
    let schema: UInt32
    let revision: UInt32
    let minimumBuild: UInt32
    let density: ExperienceDensity

    static func readSmallFile(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw ExperienceUpdateError.invalidFile
        }
        if let size = values.fileSize, size > maximumBytes { throw ExperienceUpdateError.tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let bytes = try file.read(upToCount: maximumBytes + 1) ?? Data()
        guard bytes.count <= maximumBytes else { throw ExperienceUpdateError.tooLarge }
        if let remainder = try file.read(upToCount: 1), !remainder.isEmpty {
            throw ExperienceUpdateError.tooLarge
        }
        return bytes
    }

    static func decode(_ data: Data, appBuild: UInt32) throws -> Self {
        guard data.count <= maximumBytes else { throw ExperienceUpdateError.tooLarge }
        // The manifest uses canonical literal ASCII field names, positive build/revision
        // integers, and predeclared string values. Verify before Foundation normalizes
        // keys so no duplicate can hide behind JSON escape sequences.
        var scanner = ExperiencePackScanner(data)
        guard try scanner.keys() == fields,
              let pack = try? JSONDecoder().decode(Self.self, from: data)
        else { throw ExperienceUpdateError.invalidFile }
        try pack.validate(appBuild: appBuild)
        return pack
    }

    func validate(appBuild: UInt32) throws {
        guard format == "sl-experience-update", schema == 1,
              (1...Self.maximumRevision).contains(revision),
              minimumBuild > 0 else { throw ExperienceUpdateError.invalidFile }
        guard minimumBuild <= appBuild else { throw ExperienceUpdateError.newerAppRequired }
    }
}

private struct ExperiencePackScanner {
    private let bytes: [UInt8]
    private var cursor = 0

    init(_ data: Data) { bytes = Array(data) }

    mutating func keys() throws -> Set<String> {
        skipWhitespace()
        guard take(0x7B) else { throw ExperienceUpdateError.invalidFile } // {
        var keys = Set<String>()
        repeat {
            skipWhitespace()
            let key = try literal()
            guard keys.insert(key).inserted else { throw ExperienceUpdateError.invalidFile }
            skipWhitespace()
            guard take(0x3A) else { throw ExperienceUpdateError.invalidFile } // :
            skipWhitespace()
            if peek == 0x22 { _ = try literal() }
            else { try integer() }
            skipWhitespace()
        } while take(0x2C) // ,
        guard take(0x7D) else { throw ExperienceUpdateError.invalidFile } // }
        skipWhitespace()
        guard cursor == bytes.count else { throw ExperienceUpdateError.invalidFile }
        return keys
    }

    private var peek: UInt8? { cursor < bytes.count ? bytes[cursor] : nil }

    private mutating func take(_ byte: UInt8) -> Bool {
        guard peek == byte else { return false }
        cursor += 1
        return true
    }

    private mutating func skipWhitespace() {
        while let next = peek, next == 0x20 || next == 0x09 || next == 0x0D || next == 0x0A {
            cursor += 1
        }
    }

    private mutating func literal() throws -> String {
        guard take(0x22) else { throw ExperienceUpdateError.invalidFile }
        let start = cursor
        while let byte = peek, byte != 0x22 {
            // No escapes or non-ASCII keys/values. There are no free-form text fields.
            guard (0x20...0x7E).contains(byte), byte != 0x5C else {
                throw ExperienceUpdateError.invalidFile
            }
            cursor += 1
        }
        let end = cursor
        guard take(0x22) else { throw ExperienceUpdateError.invalidFile }
        return String(decoding: bytes[start..<end], as: UTF8.self)
    }

    private mutating func integer() throws {
        guard let first = peek, (0x30...0x39).contains(first) else {
            throw ExperienceUpdateError.invalidFile
        }
        cursor += 1
        while let digit = peek, (0x30...0x39).contains(digit) {
            guard first != 0x30 else { throw ExperienceUpdateError.invalidFile }
            cursor += 1
        }
    }
}

struct ExperienceUpdateState: Codable, Equatable {
    private let schema: UInt32
    let active: ExperiencePack?
    let previous: ExperiencePack?
    let highestRevision: UInt32
    let canRestore: Bool

    static let builtIn = Self(schema: 1, active: nil, previous: nil, highestRevision: 0, canRestore: false)
    var density: ExperienceDensity { active?.density ?? .standard }

    func validate(appBuild: UInt32) throws {
        try active?.validate(appBuild: appBuild)
        try previous?.validate(appBuild: appBuild)
        guard schema == 1,
              highestRevision <= ExperiencePack.maximumRevision,
              (active?.revision ?? 0) <= highestRevision,
              !canRestore || active?.revision == highestRevision,
              canRestore || previous == nil,
              previous == nil || (previous?.revision ?? 0) < (active?.revision ?? 0)
        else { throw ExperienceUpdateError.invalidFile }
    }

    func applying(_ pack: ExperiencePack, appBuild: UInt32) throws -> Self {
        try pack.validate(appBuild: appBuild)
        guard pack.revision > highestRevision else { throw ExperienceUpdateError.staleRevision }
        return Self(schema: 1, active: pack, previous: active,
                    highestRevision: pack.revision, canRestore: true)
    }

    func restored() throws -> Self {
        guard canRestore else { throw ExperienceUpdateError.nothingToRestore }
        return Self(schema: 1, active: previous, previous: nil,
                    highestRevision: highestRevision, canRestore: false)
    }
}

struct ExperienceUpdateStore {
    let file: URL
    let appBuild: UInt32

    func load() throws -> ExperienceUpdateState {
        guard FileManager.default.fileExists(atPath: file.path) else { return .builtIn }
        let saved = try JSONDecoder().decode(ExperienceUpdateState.self, from: ExperiencePack.readSmallFile(file))
        try saved.validate(appBuild: appBuild)
        return saved
    }

    func save(_ state: ExperienceUpdateState) throws {
        try state.validate(appBuild: appBuild)
        let bytes = try JSONEncoder().encode(state)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try bytes.write(to: file, options: .atomic)
    }
}
