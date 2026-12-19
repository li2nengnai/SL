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

    func validatePair(_ bytes: Data) throws -> SLBridgePair {
        guard !unavailableCache, !isChecking, build >= 6 else { throw SLBridgeProblem.disk }
        let draft = try SLBridgePairImport.parse(bytes)
        guard SLBridgeHTTPS.validAnchor(draft) else { throw SLBridgePairImportIssue.certificate }
        guard pair == nil || pair?.signingKey == draft.signingKey else { throw SLBridgePairImportIssue.differentSigner }
        return draft
    }

    func acceptPair(_ proposal: SLBridgePair, code: String) throws {
        guard !unavailableCache, !isChecking else { throw SLBridgeProblem.disk }
        let validated = try SLBridgePairImport.confirmed(proposal, code: code, current: pair, validAnchor: SLBridgeHTTPS.validAnchor)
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
                case .http: message = "电脑没有返回完整的更新响应。请检查电脑端的 SL 服务。"
                case .format: message = "更新内容不符合此版 SL 的格式或版本要求。"
                case .timeout, .unavailable: message = "重试后仍连不上电脑。请确认电脑已唤醒，且两端 Tailscale 在线。"
                default: message = error is DecodingError ? "无法读取电脑返回的更新内容。" : "未能完成电脑更新。"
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

@MainActor
struct SLBridgeUpdateView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @StateObject private var store = SLBridgeUpdateState()
    @State private var showPicker = false
    @State private var showPairSheet = false
    @State private var pending: SLBridgePair?
    @State private var code = ""
    @State private var pastedPair = ""
    @State private var pairError: String?
    private enum PairSheetField: Hashable { case payload, code }
    @FocusState private var pairSheetField: PairSheetField?
    @State private var readingPair = false
    @State private var pairReadSession = SLBridgePairReadSession()
    var body: some View {
        Form {
            Section("从我的电脑更新") {
                if store.pair == nil && !store.unavailableCache {
                    Button { showPicker = true } label: {
                        Label("导入电脑配对文件", systemImage: "link")
                    }.disabled(readingPair || store.isChecking)
                        .accessibilityIdentifier("sl-bridge-pair")
                }
                if !store.unavailableCache {
                    Button { openPaste() } label: {
                        Label("粘贴配对资料", systemImage: "doc.on.clipboard")
                    }.disabled(readingPair || store.isChecking)
                        .accessibilityIdentifier("sl-bridge-paste")
                }
                if store.pair != nil {
                    Button { store.update() } label: {
                        Label("从电脑更新", systemImage: "arrow.triangle.2.circlepath")
                    }.disabled(store.isChecking || store.unavailableCache || readingPair)
                        .accessibilityIdentifier("sl-bridge-update")
                    Button("重新核对电脑") { showPicker = true }
                        .disabled(store.isChecking || store.unavailableCache || readingPair)
                        .accessibilityIdentifier("sl-bridge-repair")
                }
                if readingPair {
                    ProgressView("正在读取配对文件").accessibilityIdentifier("sl-bridge-import-reading")
                    Button("取消读取") { cancelRead(showNotice: true) }
                }
                if store.isChecking {
                    ProgressView("正在连接电脑，断线时会自动重试一次").accessibilityIdentifier("sl-bridge-checking")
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
        // Some iOS providers label a genuine JSON as text or generic data. Only the picker filter is broadened.
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.json, .plainText, .data]) { result in
            switch result {
            case .success(let url): beginRead(url)
            case .failure(let error):
                let reason = error as NSError
                if reason.domain != NSCocoaErrorDomain || reason.code != CocoaError.Code.userCancelled.rawValue {
                    store.report(SLBridgePairImport.readIssue(error).localizedDescription)
                }
            }
        }
        .sheet(isPresented: $showPairSheet, onDismiss: clearPairSheet) {
            NavigationStack {
                Form {
                    if pending != nil {
                        Section("核对自己的电脑") {
                            Text("请抄入 Windows 上显示的 12 位配对码，不要从收到的配对资料照抄。")
                            TextField("12 位配对码", text: $code)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($pairSheetField, equals: .code)
                                .accessibilityIdentifier("sl-bridge-code")
                        }
                    } else {
                        Section("配对 JSON") {
                            Text("在下面长按并粘贴 Windows 生成的配对资料原文。不是 12 位配对码，也不用选文件。")
                            TextEditor(text: $pastedPair)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                                .focused($pairSheetField, equals: .payload)
                                .frame(minHeight: 144)
                                .accessibilityLabel("配对资料")
                                .accessibilityIdentifier("sl-bridge-paste-editor")
                        }
                    }
                    if let pairError {
                        Text(pairError).foregroundStyle(.secondary).accessibilityIdentifier("sl-bridge-sheet-error")
                    }
                }
                .navigationTitle(pending == nil ? "粘贴配对资料" : "确认电脑")
                .navigationBarTitleDisplayMode(.inline)
                .scrollDismissesKeyboard(.interactively)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showPairSheet = false }
                    }
                    // Do not place either action in the scrolling form: a keyboard
                    // or a long paste can otherwise hide the next step.
                    ToolbarItem(placement: .confirmationAction) {
                        if let candidate = pending {
                            Button("确认配对") {
                                pairSheetField = nil
                                accept(candidate)
                            }.accessibilityIdentifier("sl-bridge-confirm")
                        } else {
                            Button("核对") {
                                pairSheetField = nil
                                do { try present(SLBridgePairImport.pasteBytes(pastedPair)) }
                                catch { reportPairError(error) }
                            }.accessibilityLabel("核对配对资料")
                                .accessibilityIdentifier("sl-bridge-validate-paste")
                        }
                    }
                }
            }
        }
        .onDisappear {
            cancelRead(showNotice: false)
            store.cancel(showNotice: false)
        }
    }

    private func openPaste() {
        clearPairSheet()
        showPairSheet = true
    }

    private func clearPairSheet() {
        pairSheetField = nil
        pending = nil
        pastedPair = ""
        pairError = nil
        code = ""
    }

    private func present(_ bytes: Data) throws {
        pending = try store.validatePair(bytes)
        code = ""
        pastedPair = ""
        pairError = nil
        showPairSheet = true
    }

    private func accept(_ candidate: SLBridgePair) {
        do {
            try store.acceptPair(candidate, code: code)
            showPairSheet = false
        } catch {
            code = ""
            reportPairError(error, fallback: "核对码不符或未能保存。请核对 Windows 上当前的 12 位码，旧配对没有更改。")
        }
    }

    private func reportPairError(_ error: Error, fallback: String = "当前不能更改配对，旧配对和记录没有更改。") {
        let message = (error as? SLBridgePairImportIssue)?.localizedDescription ?? fallback
        if showPairSheet { pairError = message }
        store.report(message)
    }

    private func beginRead(_ url: URL) {
        let started = pairReadSession.start(url) { result in
            readingPair = false
            do { try present(result.get()) }
            catch { reportPairError(error) }
        }
        if started { readingPair = true }
        else { reportPairError(SLBridgePairImportIssue.busy) }
    }

    private func cancelRead(showNotice: Bool) {
        guard readingPair else { return }
        pairReadSession.cancel()
        readingPair = false
        if showNotice { store.report("已停止等待文件，没有保存配对。也可以用「粘贴配对资料」。") }
    }
}
