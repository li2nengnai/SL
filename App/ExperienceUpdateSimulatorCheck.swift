#if DEBUG && targetEnvironment(simulator)
import Foundation

private enum SLExperienceSimulatorError: Error {
    case failed(String)
}

@MainActor enum ExperienceUpdateSimulatorCheck {
    static func run() throws {
        let system = FileManager.default
        let directory = system.temporaryDirectory.appendingPathComponent(
            "SLExperienceSimulator-" + UUID().uuidString, isDirectory: true
        )
        let cache = URL.applicationSupportDirectory.appending(path: "SL", directoryHint: .isDirectory)
            .appending(path: "ExperienceUpdateState.json", directoryHint: .notDirectory)
        guard !system.fileExists(atPath: cache.path) else {
            throw SLExperienceSimulatorError.failed("Use a clean simulator container")
        }
        try system.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            try? system.removeItem(at: directory)
            if system.fileExists(atPath: cache.path) { try? system.removeItem(at: cache) }
        }

        func check(_ condition: Bool, _ explanation: String) throws {
            guard condition else { throw SLExperienceSimulatorError.failed(explanation) }
        }
        func fixture(_ leaf: String, _ body: String) throws -> URL {
            let file = directory.appendingPathComponent(leaf)
            try Data(body.utf8).write(to: file, options: .atomic)
            return file
        }

        let v1 = try fixture("one.json", #"{"format":"sl-experience-update","schema":1,"revision":1,"minimumBuild":1,"density":"spacious"}"#)
        let v2 = try fixture("two.json", #"{"format":"sl-experience-update","schema":1,"revision":2,"minimumBuild":1,"density":"standard"}"#)
        let alias = try fixture("invalid.json", #"{"format":"sl-experience-update","schema":1,"revision":2,"minimumBuild":1,"density":"spacious","d\u0065nsity":"standard"}"#)

        let model = ExperienceUpdates()
        try check(model.state == .builtIn, "initial built-in view")
        let pack = try model.preview(v1)
        try check(model.state == .builtIn && !system.fileExists(atPath: cache.path), "preview has no writes")
        try model.apply(pack)
        try check(model.state.density == .spacious && model.state.highestRevision == 1, "first applied version")
        let firstBytes = try Data(contentsOf: cache)
        do {
            _ = try model.preview(alias)
            throw SLExperienceSimulatorError.failed("escaped duplicate import was not rejected")
        } catch ExperienceUpdateError.invalidFile {}
        try check(Data(contentsOf: cache) == firstBytes, "invalid import preserved cache")

        let reopened = ExperienceUpdates()
        try check(reopened.state == model.state, "new app model reopens persistent state")
        try reopened.apply(reopened.preview(v2))
        try check(reopened.state.previous?.revision == 1 && reopened.state.density == .standard, "second version and reversible state")
        try reopened.restorePrevious()
        let restored = ExperienceUpdates()
        try check(restored.state.active?.revision == 1 && restored.state.density == .spacious, "restored version persisted")
        try check(restored.state.highestRevision == 2 && !restored.state.canRestore, "highest accepted version survived rollback")
        do {
            _ = try restored.preview(v2)
            throw SLExperienceSimulatorError.failed("rolled-back version accepted again")
        } catch ExperienceUpdateError.staleRevision {}

        let broken = Data("corrupt simulator fixture".utf8)
        try broken.write(to: cache, options: .atomic)
        let recovered = ExperienceUpdates()
        try check(recovered.cacheUnavailable && recovered.state == .builtIn, "corruption falls back")
        try check(Data(contentsOf: cache) == broken, "unreadable cache not changed on startup")
    }
}
#endif
