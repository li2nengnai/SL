import Foundation

enum SLBridgePairImportIssue: Error, Equatable, LocalizedError, Sendable {
    case empty, tooLarge, notFile, download, access, provider, unreadable
    case archive, invalidJSON, certificate, differentSigner, busy, timedOut

    var errorDescription: String? {
        switch self {
        case .empty: return "没有配对资料。请选择 Windows 生成的文件，或粘贴完整 JSON。"
        case .tooLarge: return "配对资料超过 4 KB。请选择 SL-pair.json，不要选择整份压缩包或聊天记录。"
        case .notFile: return "这里只能导入普通文件，不能导入文件夹或链接。"
        case .download: return "文件还没有下载到这台 iPhone。先在「文件」中下载或存到「我的 iPhone」，然后再选。"
        case .access: return "iPhone 没有授予读取权限。请在「文件」中把副本存到「我的 iPhone」，或用「粘贴配对资料」。"
        case .provider: return "系统没能从这个文件位置取到配对资料。请先存到「我的 iPhone」，或用「粘贴配对资料」。"
        case .unreadable: return "无法读取这个文件。请重新选文件，或用「粘贴配对资料」。"
        case .archive: return "这是 ZIP 压缩包。请先在「文件」中解压，再选里面的 SL-pair.json。"
        case .invalidJSON: return "这不是 Windows 生成的完整配对 JSON。请只复制原文，不加代码框或换行。"
        case .certificate: return "配对里的电脑证书未通过。请在自己的 Windows 上重新生成配对资料。"
        case .busy: return "系统还在处理上一次文件请求。你可以稍后重选，或用「粘贴配对资料」。"
        case .timedOut: return "这次读取等得太久，未保存配对。可把文件存到「我的 iPhone」，或用「粘贴配对资料」。"
        case .differentSigner: return "这份配对资料不是原来配对的签名钥。旧配对和记录没有改动。"
        }
    }
}

enum SLBridgePairImport {
    static func checkSize(_ count: Int) throws {
        if count == 0 { throw SLBridgePairImportIssue.empty }
        if count > SLBridgeContract.maxConfig { throw SLBridgePairImportIssue.tooLarge }
    }

    static func pasteBytes(_ text: String) throws -> Data {
        try checkSize(text.utf8.count)
        return Data(text.utf8)
    }

    static func parse(_ data: Data) throws -> SLBridgePair {
        try checkSize(data.count)
        if data.starts(with: [0x50, 0x4b, 0x03, 0x04]) || data.starts(with: [0x50, 0x4b, 0x05, 0x06]) {
            throw SLBridgePairImportIssue.archive
        }
        do {
            return try SLBridgeContract.exact(SLBridgePair.self, data).checked()
        } catch {
            throw SLBridgePairImportIssue.invalidJSON
        }
    }

    static func confirmed(_ proposal: SLBridgePair, code: String, current: SLBridgePair?,
                          validAnchor: (SLBridgePair) -> Bool) throws -> SLBridgePair {
        guard code.count == 12, current == nil || current?.signingKey == proposal.signingKey,
              code.lowercased() == String(proposal.fingerprint.prefix(12)) else { throw SLBridgeProblem.trust }
        let validated = try proposal.checked()
        guard validAnchor(validated) else { throw SLBridgePairImportIssue.certificate }
        return validated
    }

    static func readCoordinated(_ url: URL) throws -> Data {
        // A local URL need not be security-scoped. With a granted scope, release it only after the coordinated read.
        guard url.isFileURL else { throw SLBridgePairImportIssue.notFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let original = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        if original?.isDirectory == true || original?.isSymbolicLink == true { throw SLBridgePairImportIssue.notFile }
        var coordinatorError: NSError?
        var output: Result<Data, SLBridgePairImportIssue>?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinatorError) { readable in
            do { output = .success(try readRegularFile(readable)) }
            catch { output = .failure(readIssue(error)) }
        }
        if let coordinatorError {
            let issue = readIssue(coordinatorError)
            throw issue == .unreadable ? SLBridgePairImportIssue.provider : issue
        }
        guard let output else { throw SLBridgePairImportIssue.unreadable }
        return try output.get()
    }

    private static func readRegularFile(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isDirectory != true, values.isSymbolicLink != true else {
            throw SLBridgePairImportIssue.notFile
        }
        if let size = values.fileSize, size > SLBridgeContract.maxConfig { throw SLBridgePairImportIssue.tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var bytes = Data()
        // Size metadata can go stale on a file provider. The actual read is bounded independently.
        let maxPlusOne = SLBridgeContract.maxConfig + 1
        while bytes.count < maxPlusOne, let chunk = try file.read(upToCount: maxPlusOne - bytes.count), !chunk.isEmpty {
            bytes.append(chunk)
        }
        try checkSize(bytes.count)
        return bytes
    }

    static func readIssue(_ error: Error) -> SLBridgePairImportIssue {
        if let issue = error as? SLBridgePairImportIssue { return issue }
        let reason = error as NSError
        if reason.domain == NSCocoaErrorDomain {
            switch CocoaError.Code(rawValue: reason.code) {
            case .fileReadNoPermission: return .access
            case .fileNoSuchFile, .fileReadNoSuchFile: return .download
            default: break
            }
        }
        return .unreadable
    }
}


// File Providers may be blocked in NSFileCoordinator even after their view is
// dismissed. A single process-wide gate holds the slot until the real read
// returns, not until the user's wait ends. No backlog or retries are queued.
final class SLBridgePairReadGate: @unchecked Sendable {
    static let shared = SLBridgePairReadGate()
    private let lock = NSLock()
    private var inFlight = false

    private func reserve() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !inFlight else { return false }
        inFlight = true
        return true
    }

    private func release() {
        lock.lock()
        inFlight = false
        lock.unlock()
    }

    func start(_ url: URL, read: @escaping @Sendable (URL) throws -> Data)
        -> Task<Result<Data, SLBridgePairImportIssue>, Never>? {
        guard reserve() else { return nil }
        return Task.detached(priority: .userInitiated) {
            defer { self.release() }
            do { return .success(try read(url)) }
            catch { return .failure(SLBridgePairImport.readIssue(error)) }
        }
    }
}

@MainActor
final class SLBridgePairReadSession {
    private let gate: SLBridgePairReadGate
    private var ticket: UUID?
    private var reader: Task<Void, Never>?
    private var timer: Task<Void, Never>?

    init(gate: SLBridgePairReadGate = .shared) { self.gate = gate }

    func start(_ url: URL, timeout: Duration = .seconds(8),
               read: @escaping @Sendable (URL) throws -> Data = { try SLBridgePairImport.readCoordinated($0) },
               finish: @escaping (Result<Data, SLBridgePairImportIssue>) -> Void) -> Bool {
        guard ticket == nil, let worker = gate.start(url, read: read) else { return false }
        let id = UUID()
        let deadline = ContinuousClock.now.advanced(by: timeout)
        ticket = id
        reader = Task { [weak self] in
            let outcome = await worker.value
            guard !Task.isCancelled, let self, self.ticket == id else { return }
            self.cancel()
            finish(ContinuousClock.now < deadline ? outcome : .failure(.timedOut))
        }
        timer = Task { [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard !Task.isCancelled, let self, self.ticket == id else { return }
            self.cancel()
            finish(.failure(.timedOut))
        }
        return true
    }

    func cancel() {
        ticket = nil
        reader?.cancel()
        timer?.cancel()
        reader = nil
        timer = nil
    }
}
