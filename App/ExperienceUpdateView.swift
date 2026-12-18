import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor final class ExperienceUpdates: ObservableObject {
    @Published private(set) var state: ExperienceUpdateState = .builtIn
    @Published private(set) var cacheUnavailable = false
    let appVersion: String
    private let store: ExperienceUpdateStore

    init() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let buildText = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        appVersion = "\(version)（\(buildText)）"
        let url = URL.applicationSupportDirectory.appending(path: "SL", directoryHint: .isDirectory)
            .appending(path: "ExperienceUpdateState.json", directoryHint: .notDirectory)
        store = ExperienceUpdateStore(file: url, appBuild: UInt32(buildText) ?? 0)
        do { state = try store.load() }
        catch { cacheUnavailable = true }
    }

    func preview(_ url: URL) throws -> ExperiencePack {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let pack = try ExperiencePack.decode(ExperiencePack.readSmallFile(url), appBuild: store.appBuild)
        _ = try state.applying(pack, appBuild: store.appBuild)
        return pack
    }

    func apply(_ pack: ExperiencePack) throws {
        let next = try state.applying(pack, appBuild: store.appBuild)
        try store.save(next)
        state = next
        cacheUnavailable = false
    }

    func restorePrevious() throws {
        let next = try state.restored()
        try store.save(next)
        state = next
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
        updates.state.previous.map { "第 \($0.revision) 版（\($0.density.title)）" }
            ?? "App 内置（标准间距）"
    }

    var body: some View {
        Form {
            Section("当前版本") {
                LabeledContent("App 版本", value: updates.appVersion)
                LabeledContent("体验版本", value: updates.state.active.map { "第 \($0.revision) 版" } ?? "App 内置")
                LabeledContent("资料库样式", value: updates.state.density.title)
                if updates.cacheUnavailable {
                    Text("体验更新记录无法读取，正在使用内置样式。无法核实曾用版本，应用下一份有效体验包后将重新记录。")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("选择体验更新包", systemImage: "doc.badge.arrow.up") {
                    pending = nil
                    notice = nil
                    importing = true
                }.accessibilityIdentifier("experience-import")
                if let notice {
                    Label(notice, systemImage: noticeIsError ? "exclamationmark.circle" : "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("experience-feedback")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 5) {
                    Text("目前只从「文件」读取体验包，不会联网检查。")
                    if updates.state.highestRevision > 0 {
                        Text("已接受过第 \(updates.state.highestRevision) 版。正常退回也不会重新允许同版或更早版本。")
                    }
                }
            }

            if let pending {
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
            if updates.state.canRestore {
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
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do { pending = try updates.preview(result.get()) }
            catch let error as CocoaError where error.code == .userCancelled {}
            catch {
                report((error as? ExperienceUpdateError)?.errorDescription ?? "读不到这份体验包，原体验不变。", error: true)
            }
        }
        .confirmationDialog("退回到\(restoreTarget)？", isPresented: $confirmingRestore, titleVisibility: .visible) {
            Button("确认退回", role: .destructive) {
                let destination = restoreTarget
                perform("已退回\(destination)。") { try updates.restorePrevious() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只恢复资料库间距。已用过的体验版本不能重新导入。")
        }
    }

    private func densityComparison(_ next: ExperienceDensity) -> some View {
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 20))
        return layout {
            comparisonValue("当前间距", updates.state.density)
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
            report((error as? ExperienceUpdateError)?.errorDescription ?? "保存失败，原体验不变。", error: true)
        }
    }
}
