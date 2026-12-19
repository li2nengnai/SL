import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor final class ExperienceUpdates: ObservableObject {
    @Published private(set) var history = SLContentHistory()
    @Published private(set) var cacheUnavailable = false
    @Published private(set) var cachedFallback: SLContentStore.Fallback?
    @Published private(set) var connected = false
    @Published private(set) var needsAuthorizationCleanup = false
    let appVersion: String
    private let legacy: ExperienceUpdateStore
    private let unified: SLContentStore?
    private let trust: SLContentTrust?
    private let session: SLContentGitHubSession?
    private var gate = SLUpdateRequestGate()
    private var build: UInt32 { legacy.appBuild }

    var onlineConfigured: Bool { session != nil }
    var writesBlocked: Bool { onlineConfigured && cacheUnavailable }
    var current: ExperiencePack? { describe(history.selection) }
    var previous: ExperiencePack? { history.previous.flatMap(describe) }
    var previousWasOnline: Bool { if case .some(.signed(_)) = history.previous { return true }; return false }
    var selectedFromOnline: Bool { if case .signed = history.selection { return true }; return false }
    var density: ExperienceDensity { current?.density ?? .standard }

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let buildText = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        appVersion = "\(version)（\(buildText)）"
        let fixture = SLContentSimulatorFixture.current()
        let directory = fixture?.directory
            ?? URL.applicationSupportDirectory.appending(path: "SL", directoryHint: .isDirectory)
        let local = ExperienceUpdateStore(file: directory.appending(path: "ExperienceUpdateState.json"), appBuild: UInt32(buildText) ?? 0)
        legacy = local
        if let fixture {
            trust = fixture.trust
            unified = SLContentStore(file: directory.appending(path: "ExperienceContentState.json"), legacy: local, trust: fixture.trust)
            session = fixture.session
        } else if let config = SLGitHubContentConfiguration.bundled(), local.appBuild > 0 {
            trust = config.trust
            unified = SLContentStore(file: directory.appending(path: "ExperienceContentState.json"), legacy: local, trust: config.trust)
            let vault = SLContentTokenVault(account: "\(config.clientID)/\(config.repositoryID)/\(config.ownerID)")
            let marker = "ExperienceContentAuthorization-\(config.clientID)-\(config.repositoryID)-\(config.ownerID).v1"
            let journal = SLContentAuthorizationJournal(file: directory.appending(path: marker))
            session = SLContentGitHubSession(client: SLGitHubContentClient(config: config),
                                            intent: journal.read, setIntent: journal.write, restore: vault.read,
                                            save: vault.save, erase: vault.clear)
        } else {
            trust = nil
            unified = nil
            session = nil
        }
        connected = session?.connected ?? false
        needsAuthorizationCleanup = session?.needsCleanup ?? false
        if let unified {
            let result = unified.loadWithFallback()
            history = result.history
            cachedFallback = result.fallback
            cacheUnavailable = result.fallback != nil
        } else {
            do { history = try SLContentHistory(legacy: local.load()) }
            catch { cacheUnavailable = true }
        }
    }

    private func describe(_ selection: SLContentHistory.Selection) -> ExperiencePack? {
        try? history.pack(selection, trust: trust, build: build)
    }

    private func save(_ value: SLContentHistory) throws {
        if let unified {
            // Do not silently forget a signed watermark if the new ledger is unreadable.
            guard !cacheUnavailable else { throw SLContentError.invalidStore }
            try unified.save(value)
        } else {
            try legacy.save(value.local)
        }
        history = value
        cacheUnavailable = false
        cachedFallback = nil
    }

    func preview(_ url: URL) throws -> ExperiencePack {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let pack = try ExperiencePack.decode(ExperiencePack.readSmallFile(url), appBuild: build)
        _ = try history.applyingLocal(pack, build: build)
        return pack
    }

    func apply(_ pack: ExperiencePack) throws {
        cancelOnline()
        try save(history.applyingLocal(pack, build: build))
    }

    func restorePrevious() throws {
        cancelOnline()
        if unified == nil { try save(SLContentHistory(legacy: history.local.restored())) }
        else { try save(history.restored()) }
    }

    func cancelOnline() {
        gate.cancel()
        session?.cancel()
    }

    func disconnect() throws {
        cancelOnline()
        defer { refreshAuthorizationState() }
        try session?.disconnect()
    }

    func connect(displayCode: (SLGitHubContentClient.DeviceCode) -> Void) async throws {
        guard let session else { throw SLContentError.badConfiguration }
        let mark = gate.start()
        defer { if gate.permits(mark) { refreshAuthorizationState(); gate.cancel() } }
        try await session.connect { code in
            guard gate.permits(mark), !Task.isCancelled else { return }
            displayCode(code)
        }
    }

    private func refreshAuthorizationState() {
        connected = session?.connected ?? false
        needsAuthorizationCleanup = session?.needsCleanup ?? false
    }

    enum Outcome {
        case current
        case updated(ExperiencePack)
    }

    func applyOnline() async throws -> Outcome {
        guard let session, let trust, unified != nil else { throw SLContentError.badConfiguration }
        guard !cacheUnavailable else { throw SLContentError.invalidStore }
        let mark = gate.start()
        defer { if gate.permits(mark) { refreshAuthorizationState(); gate.cancel() } }
        let data = try await session.fetch()
        try Task.checkCancellation()
        guard gate.permits(mark) else { throw SLContentError.cancelled }
        try session.validateBeforeApply(data)
        switch try history.online(data.envelope, trust: trust, build: build) {
        case .current:
            return .current
        case .apply(let next, let pack):
            try save(next)
            return .updated(pack)
        }
    }
}

struct ExperienceUpdateView: View {
    @EnvironmentObject private var updates: ExperienceUpdates
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var importing = false
    @State private var pending: ExperiencePack?
    @State private var confirmingRestore = false
    @State private var notice: String?
    @State private var noticeIsError = false

    private var restoreTarget: String {
        updates.previous.map { (updates.previousWasOnline ? "线上" : "本地") + "第 \($0.revision) 版（\($0.density.title)）" }
            ?? "App 内置（标准间距）"
    }

    var body: some View {
        Form {
            Section("当前版本") {
                LabeledContent("App 版本", value: updates.appVersion)
                LabeledContent("体验版本", value: updates.current.map { (updates.selectedFromOnline ? "线上" : "本地") + "第 \($0.revision) 版" } ?? "App 内置")
                LabeledContent("资料库样式", value: updates.density.title)
                if updates.cacheUnavailable {
                    if let fallback = updates.cachedFallback {
                        Text("无法读取上次更新记录。原记录未改动。当前显示：\(fallback.title)。暂时不能更新、导入或退回。")
                            .accessibilityIdentifier("experience-cache-fallback")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("体验更新记录无法读取，正在使用内置样式。无法核实曾用版本，应用下一份有效体验包后将重新记录。")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            SLContentOnlineSection(updates: updates)

            Section {
                Button("选择体验更新包", systemImage: "doc.badge.arrow.up") {
                    pending = nil
                    notice = nil
                    importing = true
                }.accessibilityIdentifier("experience-import")
                .disabled(updates.writesBlocked)
                if let notice {
                    Label(notice, systemImage: noticeIsError ? "exclamationmark.circle" : "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("experience-feedback")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    Text("下面是从「文件」手动导入的备选方式。它不影响在线版本记录。")
                    if updates.history.local.highestRevision > 0 {
                        Text("已接受过第 \(updates.history.local.highestRevision) 版。正常退回也不会重新允许同版或更早版本。")
                    }
                }
            }

            if let pending, !updates.writesBlocked {
                Section("更新预览") {
                    LabeledContent("体验版本", value: "第 \(pending.revision) 版")
                    densityComparison(pending.density)
                    Text("仅调整资料库间距。桌面、云海和学习记录不变。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("应用体验更新") {
                        perform("已应用第 \(pending.revision) 版体验更新。") { try updates.apply(pending) }
                    }.accessibilityIdentifier("experience-apply")
                    Button("取消预览", role: .cancel) { self.pending = nil }
                }
            }
            if updates.history.previous != nil, !updates.writesBlocked {
                Section {
                    Button(role: .destructive) {
                        confirmingRestore = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("退回上一版体验")
                            Text("目标：" + restoreTarget)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }.accessibilityIdentifier("experience-rollback")
                }
            }
        }
        .navigationTitle("体验更新")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: updates.writesBlocked) { _, blocked in
            if blocked { pending = nil; confirmingRestore = false; importing = false }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard !updates.writesBlocked else { return }
            do { pending = try updates.preview(result.get()) }
            catch let error as CocoaError where error.code == .userCancelled {}
            catch {
                report((error as? ExperienceUpdateError)?.errorDescription ?? "读不到这份体验包，原体验不变。", error: true)
            }
        }
        .confirmationDialog("退回到\(restoreTarget)？", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("确认退回", role: .destructive) {
                guard !updates.writesBlocked else { return }
                let destination = restoreTarget
                perform("已退回\(destination)。") { try updates.restorePrevious() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只恢复资料库间距。之前已应用的版本不会自动重新使用。")
        }
    }

    private func densityComparison(_ next: ExperienceDensity) -> some View {
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 20))
        return layout {
            comparisonValue("当前间距", updates.density)
            comparisonValue("将应用间距", next)
        }
    }

    private func comparisonValue(_ title: String, _ value: ExperienceDensity) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value.title).font(.body.weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func report(_ message: String, error: Bool) {
        notice = message
        noticeIsError = error
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    private func perform(_ success: String, action: () throws -> Void) {
        do {
            try action()
            pending = nil
            report(success, error: false)
        } catch {
            report((error as? LocalizedError)?.errorDescription ?? "保存失败，原体验不变。", error: true)
        }
    }
}
