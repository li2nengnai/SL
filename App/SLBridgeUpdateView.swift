import Foundation
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SLBridgeUpdateState: ObservableObject {
    @Published private(set) var pair: SLBridgePair?
    @Published private(set) var manifest: SLBridgePayload?
    @Published private(set) var status: String?
    @Published private(set) var layoutStatus: String?
    @Published private(set) var recommendationStatus: String?
    @Published private(set) var isChecking = false
    @Published private(set) var unavailableCache = false

    private var lastBytes: Data?
    private var requestNonce = UUID()
    private var task: Task<Void, Never>?
    private let ledger = SLBridgeLocalStore()
    let build: UInt32

    init() {
        build = UInt32(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        do {
            let state = try ledger.load()
            let selected = try state.pair.checked()
            if let packet = state.packet {
                manifest = try SLBridgeContract.verify(packet, pair: selected, appBuild: build)
                lastBytes = packet
            }
            pair = selected
        } catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile {
            // First launch only. Other read failures preserve the file and block writes.
        } catch {
            unavailableCache = true
            status = "上次的电脑更新记录无法验证。原文件未覆盖，无法更新；其他 SL 数据不受影响。"
        }
    }

    func loadPair(_ url: URL) throws -> SLBridgePair {
        guard !unavailableCache, !isChecking, build >= 6 else { throw SLBridgeProblem.disk }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let draft = try SLBridgeContract.exact(SLBridgePair.self,
            SLBridgeContract.readSmall(url, max: SLBridgeContract.maxConfig)).checked()
        guard SLBridgeHTTPS.validAnchor(draft), pair == nil || pair?.signingKey == draft.signingKey
        else { throw SLBridgeProblem.trust }
        return draft
    }

    func acceptPair(_ proposal: SLBridgePair, code: String) throws {
        guard !unavailableCache, !isChecking, code.count == 12, pair == nil || pair?.signingKey == proposal.signingKey,
              code.lowercased() == String(proposal.fingerprint.prefix(12)) else { throw SLBridgeProblem.trust }
        let validated = try proposal.checked()
        try persist(.init(pair: validated, packet: lastBytes))
        pair = validated
        report("配对已保存，尚未连接。首次点「从电脑更新」验证电脑。")
    }

    func update() {
        guard !unavailableCache, build >= 6, let pair, !isChecking else { return }
        let ticket = UUID()
        requestNonce = ticket
        isChecking = true
        status = nil
        layoutStatus = nil
        recommendationStatus = nil
        task = Task {
            defer {
                if requestNonce == ticket { isChecking = false; task = nil }
            }
            do {
                let packet = try await SLBridgeHTTPS.fetch(pair)
                try Task.checkCancellation()
                guard requestNonce == ticket, self.pair == pair else { return }
                let updated = try SLBridgeContract.verify(packet, pair: pair, appBuild: build)
                let prior = manifest
                if try !SLBridgeContract.shouldSave(updated, bytes: packet, previous: prior, previousBytes: lastBytes) {
                    layoutStatus = "保持当前版式"
                    recommendationStatus = "保持当前推荐"
                    report("已是最新版。")
                    return
                }
                try persist(.init(pair: pair, packet: packet))
                lastBytes = packet
                manifest = updated
                layoutStatus = prior?.layout == updated.layout ? "保持当前版式" : "已更新版式"
                recommendationStatus = prior?.action == updated.action && prior?.serviceVersion == updated.serviceVersion
                    ? "保持当前推荐" : "已更新推荐"
                report("电脑更新已应用。")
            } catch {
                guard requestNonce == ticket, !Task.isCancelled else { return }
                let message: String
                switch error as? SLBridgeProblem {
                case .invalidTLS: message = "电脑证书未通过。请在自己的 Windows 核对配对信息。"
                case .trust: message = "更新包签名不匹配。"
                case .old: message = "电脑给的是旧版本。"
                case .conflicting: message = "电脑给了同版本号但不同的内容。"
                case .disk: message = "无法保存经过验证的更新。"
                case .format, .http: message = "电脑响应不符合此版 SL 的更新格式。"
                default: message = "暂时连不上电脑。请确认电脑开机、Tailscale 连接后重试。"
                }
                report(message + " 未应用更新，保留上一版。")
            }
        }
    }

    func cancel(showNotice: Bool = true) {
        guard isChecking else { return }
        requestNonce = UUID()
        task?.cancel()
        task = nil
        isChecking = false
        if showNotice { report("已取消，未更换当前版本。") }
    }

    func report(_ message: String) {
        status = message
        AccessibilityNotification.Announcement(message).post()
    }

    private func persist(_ new: SLBridgeLedger) throws {
        do { try save(new) } catch { throw SLBridgeProblem.disk }
    }

    private func save(_ new: SLBridgeLedger) throws {
        guard !unavailableCache else { throw SLBridgeProblem.disk }
        try ledger.save(new)
    }
}

struct SLBridgeUpdateView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @StateObject private var store = SLBridgeUpdateState()
    @State private var showPicker = false
    @State private var pending: SLBridgePair?
    @State private var code = ""
    var body: some View {
        Form {
            Section("从我的电脑更新") {
                if store.pair == nil && !store.unavailableCache {
                    Button { showPicker = true } label: {
                        Label("导入电脑配对文件", systemImage: "link")
                    }.accessibilityIdentifier("sl-bridge-pair")
                }
                if store.pair != nil {
                    Button { store.update() } label: {
                        Label("从电脑更新", systemImage: "arrow.triangle.2.circlepath")
                    }.disabled(store.isChecking || store.unavailableCache)
                        .accessibilityIdentifier("sl-bridge-update")
                    Button("重新核对电脑") { showPicker = true }
                        .disabled(store.isChecking || store.unavailableCache)
                        .accessibilityIdentifier("sl-bridge-repair")
                }
                if store.isChecking {
                    ProgressView("正在连接电脑").accessibilityIdentifier("sl-bridge-checking")
                    Button("取消") { store.cancel() }.accessibilityIdentifier("sl-bridge-cancel")
                }
                if let message = store.status {
                    Text(message).foregroundStyle(.secondary).accessibilityIdentifier("sl-bridge-feedback")
                }
                if let outcome = store.layoutStatus { LabeledContent("版式", value: outcome).accessibilityIdentifier("sl-bridge-layout-status") }
                if let outcome = store.recommendationStatus {
                    LabeledContent("推荐", value: outcome).accessibilityIdentifier("sl-bridge-recommendation-status")
                }
            }
            Section {
                if let manifest = store.manifest {
                    let vertically = manifest.layout == .stack
                    let layout = vertically || typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
                    layout {
                        Label(manifest.action == .wrongBook ? "整理错题" : "复习背卡",
                            systemImage: manifest.action == .wrongBook ? "book.closed" : "rectangle.on.rectangle")
                            .font(.headline)
                            .accessibilityIdentifier("sl-bridge-recommendation")
                        Text(manifest.reason == .practice ? "演示：优先处理未整理的错题" : "演示：优先复习到期卡片")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .accessibilityIdentifier(vertically ? "sl-bridge-layout-stack" : "sl-bridge-layout-split")
                    LabeledContent("版式", value: vertically ? "上下排列" : typeSize.isAccessibilitySize ? "上下排列（大字号适配）" : "左右排列")
                    LabeledContent("电脑推荐版本", value: manifest.serviceVersion)
                    LabeledContent("样板版本", value: String(manifest.revision))
                } else if !store.unavailableCache {
                    Text("还没有电脑更新。").foregroundStyle(.secondary)
                }
            } header: { Text("学习总览样板") }
              footer: { Text("仅演示版式和电脑推荐，不读取或改动你的学习记录。需要撤回时，由电脑发布编号更高的恢复版。资料库间距仍在「体验更新」里。") }
            Section {
                LabeledContent("App Build", value: String(store.build))
            }
        }
        .navigationTitle("电脑更新")
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.json]) { result in
            do {
                pending = try store.loadPair(result.get())
                code = ""
            } catch let error as CocoaError where error.code == .userCancelled {
                // The system normally suppresses completion on cancel; never report it as failure.
            } catch {
                store.report("无法读取配对文件。请使用你的电脑生成的文件。")
            }
        }
        .sheet(isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil; code = "" } })) {
            NavigationStack {
                Form {
                    Section("核对自己的电脑") {
                        Text("请抄入 Windows 上显示的前 12 位配对码，不要从收到的配对文件照抄。")
                        TextField("12 位配对码", text: $code)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    Button("确认配对") {
                        guard let pending else { return }
                        do { try store.acceptPair(pending, code: code); self.pending = nil; code = "" }
                        catch { store.report("配对码不符或保存失败，未连接电脑。"); self.pending = nil; code = "" }
                    }
                }
                .navigationTitle("确认电脑")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { pending = nil; code = "" } } }
            }
        }
        .onDisappear { store.cancel(showNotice: false) }
    }
}