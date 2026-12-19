import Foundation

private enum TestFailure: Error {
    case failed(String)
}

private func verify(_ condition: Bool, _ name: String) throws {
    guard condition else { throw TestFailure.failed(name) }
    print("PASS: \(name)")
}

private func expect(_ fail: ExperienceUpdateError, _ name: String, action: () throws -> Void) throws {
    do { try action() }
    catch let actual as ExperienceUpdateError {
        try verify(actual == fail, name)
        return
    }
    throw TestFailure.failed(name)
}

private func packJSON(_ revision: UInt32 = 1, build: UInt32 = 1,
                      density: String = "spacious", suffix: String = "") -> Data {
    Data("""
    {"format":"sl-experience-update","schema":1,"revision":\(revision),"minimumBuild":\(build),"density":"\(density)"\(suffix)}
    """.utf8)
}

@main struct ExperienceUpdateProbe {
    static func main() throws {
        let fixtures = Array(CommandLine.arguments.dropFirst())
        if let filename = fixtures.first {
            let input = try Data(contentsOf: URL(fileURLWithPath: filename))
            let sample = try ExperiencePack.decode(input, appBuild: 4)
            try verify(sample.density == .spacious && sample.revision == 1, "checked-in pack sample")
        }
        let parent = FileManager.default.temporaryDirectory.standardizedFileURL
        let folder = parent.appendingPathComponent("SLExperienceProbe-" + UUID().uuidString, isDirectory: true)
        guard folder.deletingLastPathComponent().path == parent.path,
              !FileManager.default.fileExists(atPath: folder.path) else { throw TestFailure.failed("scoped test directory") }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ExperienceUpdateStore(file: folder.appendingPathComponent("experience.json"), appBuild: 4)

        let start = try store.load()
        try verify(start == .builtIn && start.density == .standard && !start.canRestore, "offline packaged default")

        let one = try ExperiencePack.decode(packJSON(), appBuild: store.appBuild)
        let applied = try start.applying(one, appBuild: store.appBuild)
        try verify(applied.density == .spacious && applied.canRestore && start == .builtIn, "preview stage leaves current value intact")
        try store.save(applied)
        let reopened = try store.load()
        try verify(reopened == applied, "atomic state persisted and reopened")
        let acceptedBytes = try Data(contentsOf: store.file)

        try expect(.invalidFile, "reject executable/URL fields") {
            _ = try ExperiencePack.decode(packJSON(suffix: #","script":"run()","url":"https://example.invalid/a.js""#), appBuild: 4)
        }
        try expect(.invalidFile, "reject duplicate keys") {
            _ = try ExperiencePack.decode(packJSON(suffix: #","revision":2"#), appBuild: 4)
        }
        try expect(.invalidFile, "reject Unicode escape alias of an existing key") {
            _ = try ExperiencePack.decode(packJSON(suffix: #","d\u0065nsity":"standard""#), appBuild: 4)
        }
        try expect(.invalidFile, "reject escaped sole field name") {
            let text = String(decoding: packJSON(), as: UTF8.self)
                .replacingOccurrences(of: #""density""#, with: #""d\u0065nsity""#)
            _ = try ExperiencePack.decode(Data(text.utf8), appBuild: 4)
        }
        try expect(.invalidFile, "reject escaped preset value") {
            _ = try ExperiencePack.decode(packJSON(density: #"spaci\u006fus"#), appBuild: 4)
        }
        try expect(.invalidFile, "reject fractional or exponent revisions") {
            let text = String(decoding: packJSON(), as: UTF8.self)
                .replacingOccurrences(of: #""revision":1"#, with: #""revision":1e0"#)
            _ = try ExperiencePack.decode(Data(text.utf8), appBuild: 4)
        }
        try expect(.invalidFile, "reject nested values") {
            let text = String(decoding: packJSON(), as: UTF8.self)
                .replacingOccurrences(of: #""spacious""#, with: #"{"variant":"spacious"}"#)
            _ = try ExperiencePack.decode(Data(text.utf8), appBuild: 4)
        }
        try expect(.invalidFile, "reject trailing tokens") {
            _ = try ExperiencePack.decode(packJSON() + Data("{}".utf8), appBuild: 4)
        }
        try expect(.invalidFile, "reject unknown density") {
            _ = try ExperiencePack.decode(packJSON(density: "not-a-preset"), appBuild: 4)
        }
        try expect(.invalidFile, "reject malformed JSON") {
            _ = try ExperiencePack.decode(Data("{broken".utf8), appBuild: 4)
        }
        try expect(.tooLarge, "reject oversized payload") {
            _ = try ExperiencePack.decode(Data(repeating: 32, count: 4097), appBuild: 4)
        }
        try expect(.newerAppRequired, "reject incompatible app build") {
            _ = try ExperiencePack.decode(packJSON(build: 5), appBuild: 4)
        }
        try expect(.staleRevision, "reject same revision") {
            _ = try applied.applying(one, appBuild: 4)
        }
        try verify(Data(contentsOf: store.file) == acceptedBytes, "rejects do not change saved bytes")

        let two = try ExperiencePack.decode(packJSON(2, density: "standard"), appBuild: 4)
        let replacement = try applied.applying(two, appBuild: 4)
        try verify(replacement.density == .standard && replacement.previous == one, "second version holds actual previous version")
        try store.save(replacement)
        let restored = try store.load().restored()
        try store.save(restored)
        try verify(store.load().active == one && restored.highestRevision == 2 && !restored.canRestore, "rollback persisted, newer revision not forgotten")
        try expect(.staleRevision, "cannot silently replay rolled-back revision") {
            _ = try restored.applying(two, appBuild: 4)
        }
        let restoredDefault = try applied.restored()
        try verify(restoredDefault.active == nil && restoredDefault.density == .standard, "first apply can return to built-in layout")

        let badLocation = ExperienceUpdateStore(file: store.file.appendingPathComponent("grandchild"), appBuild: 4)
        do { try badLocation.save(applied); throw TestFailure.failed("failure must not save") }
        catch is TestFailure { throw TestFailure.failed("failure must not save") }
        catch { try verify(store.load() == restored, "store write failure leaves last good unrelated record") }

        try Data("bad cache".utf8).write(to: store.file, options: .atomic)
        do { _ = try store.load(); throw TestFailure.failed("corrupt cache must not activate") }
        catch is TestFailure { throw TestFailure.failed("corrupt cache must not activate") }
        catch { try verify(Data(contentsOf: store.file) == Data("bad cache".utf8), "corrupt cache rejected and not overwritten") }
    }
}
