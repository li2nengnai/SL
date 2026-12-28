import SwiftUI
import UIKit

struct Panel: View {
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var client: RemoteClient
    @Environment(\.colorScheme) private var scheme
    let start: Page
    let choose: (Tool) -> Void
    let edit: () -> Void
    var openStudio: () -> Void = {}
    let close: () -> Void
    @Binding var editingTool: Bool
    @State private var query = ""
    @State private var newItem: Tool?
    @State private var pendingPin: Tool?
    @State private var rename = ""
    @State private var showName = false
    @State private var create = false
    @State private var confirmRemove = false
    @State private var reorder = false
    @State private var primaryList = false
    @State private var recentList = false
    @State private var allStudyTools = false
    @State private var copiedSummary = false

    private let showStudyModules = false
    private let showMathLab = false
    @AppStorage("sl.preferDirect") private var preferDirect = false
    @AppStorage("sl.bgKeepAlive") private var bgKeepAlive = true
    @AppStorage("sl.videoQuality") private var videoQuality = "auto"
    @AppStorage("sl.stillEnhance") private var stillEnhance = true
    @AppStorage("sl.edgeFrost") private var edgeFrost = true
    @AppStorage("sl.homeMotto") private var homeMotto = "云端常明"
    @AppStorage("sl.skyContrast") private var skyContrast = 0.65
    @AppStorage("sl.voicePolish") private var voicePolish = true
    @AppStorage("sl.voiceCancelHysteresis") private var voiceCancelHysteresis = true

    private var active: Space { desk.data.active }
    private var skyContrastLabel: String {
        switch skyContrast {
        case ..<0.25: "晨雾"
        case ..<0.5: "薄光"
        case ..<0.75: "天光"
        default: "降临"
        }
    }
    private var visibleSpaces: [Space] {
        desk.data.visibleSpaces(showStudyModules: showStudyModules)
    }
    private var visiblePrimaryName: String {
        if let tool = desk.data.tool(active.primary),
           tool.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab) {
            return tool.name
        }
        return Tool.builtins[0].name
    }
    private var mode: Page {
        if primaryList { return .primary }
        if recentList { return .recent }
        return start
    }
    private var results: [Tool] {
        let catalog = desk.data.catalog(showStudyModules: showStudyModules, showMathLab: showMathLab)
        let options = catalog.filter { tool in
            tool.id != active.id && (mode != .primary || tool.kind != .space) &&
            (query.isEmpty || tool.name.localizedCaseInsensitiveContains(query) ||
             (tool.kind != .study && tool.value.localizedCaseInsensitiveContains(query)))
        }
        if mode == .recent { return active.recent.compactMap { id in options.first { $0.id == id } } }
        return options
    }
    private var matchesStudioQuery: Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return false }
        return ["sl 工作室", "工作室", "studio", "小猫", "小狗", "小动物", "伙伴", "muse", "codex", "dsh", "豆包", "反重力"]
            .contains { $0.contains(trimmed) || trimmed.contains($0) }
    }

    var body: some View {
        SLPanelOverlay(onDismiss: close) {
            panelHeader
        } content: {
            Group {
                switch mode {
                case .options: options
                case .spaces: spaces
                default: catalog
                }
            }
        }
        .sheet(item: $newItem, onDismiss: {
            if let saved = pendingPin {
                pendingPin = nil
                desk.addPin(saved)
            }
        }) { item in
            ToolEditor(item: item, pinNew: true, onPinNew: { pendingPin = $0 }) { saved in
                if mode == .primary { desk.data.active.primary = saved.id }
            }
            .slPanelSheet()
        }
        .onChange(of: newItem != nil || showName) { _, active in
            editingTool = active
        }
        .onDisappear { editingTool = false }
        .alert(create ? "新建空间" : "空间名称", isPresented: $showName) {
            TextField("名称", text: $rename)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let title = rename.trimmingCharacters(in: .whitespacesAndNewlines)
                if create {
                    let space = Space(name: title)
                    desk.data.spaces.append(space)
                    desk.data.current = space.id
                    close()
                } else { desk.data.active.name = title }
            }.disabled(rename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("删除「" + active.name + "」的布局？资料库里的内容仍然保留。", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("删除空间", role: .destructive) { desk.data.remove(active.id); close() }
        }
    }

    private var panelHeader: some View {
        ZStack {
            Text(mode.rawValue)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(1)
            HStack {
                if primaryList || recentList {
                    Button("返回") {
                        primaryList = false
                        recentList = false
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                } else if mode == .spaces {
                    Button(reorder ? "保存" : "排序") { withAnimation { reorder.toggle() } }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 36)
                        .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                }
                Spacer()
                Button("完成", action: close)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("done")
            }
        }
        .frame(minHeight: 44)
    }

    private var rowDivider: some View {
        Divider()
            .overlay(SLPalette.divider(for: scheme))
            .padding(.leading, 16)
    }

    private var spaces: some View {
        let list = visibleSpaces
        return ScrollView {
            VStack(spacing: 18) {
                SLSheetCard(footer: "也可以在云海上左右轻扫切换空间。") {
                    ForEach(Array(list.enumerated()), id: \.element.id) { idx, space in
                        if idx > 0 { rowDivider }
                        HStack(spacing: 10) {
                            Button {
                                if !reorder { choose(space.link) }
                            } label: {
                                HStack {
                                    Label(space.name, systemImage: space.icon)
                                    Spacer()
                                    if !reorder && active.id == space.id {
                                        Image(systemName: "checkmark").fontWeight(.semibold)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if reorder {
                                HStack(spacing: 4) {
                                    Button {
                                        guard idx > 0,
                                              let from = desk.data.spaces.firstIndex(where: { $0.id == space.id }),
                                              let to = desk.data.spaces.firstIndex(where: { $0.id == list[idx - 1].id }) else { return }
                                        withAnimation { desk.data.spaces.swapAt(from, to) }
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("上移" + space.name)
                                    .disabled(idx == 0)
                                    .opacity(idx == 0 ? 0.3 : 1)
                                    Button {
                                        guard idx + 1 < list.count,
                                              let from = desk.data.spaces.firstIndex(where: { $0.id == space.id }),
                                              let to = desk.data.spaces.firstIndex(where: { $0.id == list[idx + 1].id }) else { return }
                                        withAnimation { desk.data.spaces.swapAt(from, to) }
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("下移" + space.name)
                                    .disabled(idx + 1 >= list.count)
                                    .opacity(idx + 1 >= list.count ? 0.3 : 1)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                SLSheetCard {
                    Button { create = true; rename = ""; showName = true } label: {
                        Label("新建空间", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("new-space")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .slSoftScrollEdgeEffect()
    }

    private var options: some View {
        ScrollView {
            VStack(spacing: 18) {
                // 1. 连接与宿主
                SLSheetCard(header: "连接与宿主") {
                    HostConnection()

                    rowDivider

                    Toggle(isOn: $preferDirect) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("优先直连")
                            Text(preferDirect ? "直连不可达时自动回退 ECS" : "优先 ECS 中转，不可达时尝试直连")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    rowDivider

                    Toggle("后台保活", isOn: $bgKeepAlive)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)
                }

                // 2. 画面与流畅度
                SLSheetCard(header: "画面与流畅度") {
                    HStack {
                        Text("画质模式")
                        Spacer()
                        Picker("画质模式", selection: $videoQuality) {
                            Text("自动").tag("auto")
                            Text("高清").tag("hd")
                            Text("流畅").tag("smooth")
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)

                    rowDivider

                    Toggle("静止画质增强", isOn: $stillEnhance)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    rowDivider

                    Toggle("边缘柔化", isOn: $edgeFrost)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)
                }

                // 3. 首页与外观
                SLSheetCard(
                    header: "首页与外观",
                    footer: "长按云海空白处可布置桌面。长按组件可编辑内容或设为主按钮；开启系统的「减弱动态效果」后，云海保持静止。"
                ) {
                    HStack {
                        Text("外观")
                        Spacer()
                        Picker("外观", selection: $desk.data.appearance) {
                            Text("跟随系统").tag(0)
                            Text("浅色").tag(1)
                            Text("深色").tag(2)
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)

                    rowDivider

                    Toggle("云海涌动", isOn: $desk.data.motion)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    if desk.data.motion {
                        rowDivider
                        HStack {
                            Text("速度")
                            Spacer()
                            Picker("速度", selection: $desk.data.speed) {
                                Text("舒缓").tag(0.6)
                                Text("自然").tag(1.0)
                                Text("澎湃").tag(1.5)
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)
                    }

                    rowDivider

                    HStack(spacing: 8) {
                        Text("云际线短签")
                        Spacer(minLength: 8)
                        TextField("云端常明", text: $homeMotto)
                            .multilineTextAlignment(.trailing)
                            .onChange(of: homeMotto) { _, newValue in
                                if newValue.count > 12 {
                                    homeMotto = String(newValue.prefix(12))
                                }
                            }
                        if homeMotto != "云端常明" {
                            Button("恢复默认") {
                                homeMotto = "云端常明"
                            }
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(SLPalette.mistCyan(for: scheme))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)

                    rowDivider

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("天光反差")
                            Spacer()
                            Text(skyContrastLabel)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.secondary)
                                .contentTransition(.opacity)
                        }
                        Slider(value: $skyContrast, in: 0...1) {
                            Text("天光反差")
                        } minimumValueLabel: {
                            Text("晨雾").font(.caption2).foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Text("降临").font(.caption2).foregroundStyle(.secondary)
                        }
                        .accessibilityValue(skyContrastLabel)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)

                    rowDivider

                    Button(action: edit) {
                        Label("布置桌面 · " + active.name, systemImage: "rectangle.3.group")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("arrange")

                    rowDivider

                    Button { primaryList = true } label: {
                        HStack {
                            Label("主按钮", systemImage: "capsule")
                            Spacer()
                            Text(visiblePrimaryName)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    rowDivider

                    Toggle("显示上次打开的内容", isOn: $desk.data.active.resume)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    rowDivider

                    Button { create = false; rename = active.name; showName = true } label: {
                        Label("重命名空间", systemImage: "pencil")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                // 4. 语音与工作台
                SLSheetCard(header: "语音与工作台") {
                    Toggle("语音润色", isOn: $voicePolish)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    rowDivider

                    Toggle("防误触取消缓冲", isOn: $voiceCancelHysteresis)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    rowDivider

                    Text("SL 工作空间（5 位伙伴） · 已锁定保护")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 16)

                    rowDivider

                    Button(action: openStudio) {
                        HStack(spacing: 10) {
                            Label("SL 工作室（5 位伙伴）", systemImage: "pawprint.fill")
                            Spacer()
                            Text("进入舞台")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("options-studio")

                    if let remoteTool = desk.data.tool("remote") {
                        rowDivider

                        Button { choose(remoteTool) } label: {
                            HStack(spacing: 10) {
                                Label("远程电脑", systemImage: remoteTool.icon)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("options-remote")
                    }
                }

                // 5. 关于与空间管理
                SLSheetCard(header: "关于与空间管理") {
                    if showStudyModules, let backup = desk.data.tool("/import-export") {
                        Button { choose(backup) } label: {
                            Label("学习备份", systemImage: "archivebox")
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        rowDivider
                    }

                    HStack {
                        Text("SkyLine (S·L)")
                        Spacer()
                        Text(appVersionString)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)

                    rowDivider

                    Button {
                        copyDiagnosticSummary()
                    } label: {
                        HStack {
                            Label("复制诊断摘要", systemImage: "doc.on.doc")
                            Spacer()
                            if copiedSummary {
                                Text("已复制")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(SLPalette.mistCyan(for: scheme))
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if visibleSpaces.count > 1 {
                        rowDivider

                        Button(role: .destructive) { confirmRemove = true } label: {
                            Text("删除这个空间")
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .slSoftScrollEdgeEffect()
    }

    private var appVersionString: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(ver) (\(build))"
    }

    private func copyDiagnosticSummary() {
        let summary = [
            "SkyLine (S·L) \(appVersionString)",
            "空间: \(active.name) (共 \(visibleSpaces.count) 个)",
            "宿主: \(client.trustedHost.map { RemoteClient.directEndpoint(for: $0) } ?? "未配对")",
            "直连: \(preferDirect), 后台保活: \(bgKeepAlive)",
            "画质: \(videoQuality), 静止增强: \(stillEnhance), 边缘柔化: \(edgeFrost)",
            "语音润色: \(voicePolish), 取消缓冲: \(voiceCancelHysteresis)"
        ].joined(separator: "\n")
        UIPasteboard.general.string = summary
        copiedSummary = true
    }

    private var catalog: some View {
        let matches = results
        let searchShape = Capsule(style: .continuous)
        return ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    TextField(
                        "",
                        text: $query,
                        prompt: Text("搜索工具、笔记、空间")
                            .foregroundStyle(.secondary)
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundStyle(.primary)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .clipShape(searchShape)
                .slGlass(in: searchShape, style: .sheetCard)

                if mode == .library || mode == .add {
                    SLSheetCard {
                        Menu {
                            Button("随手记", systemImage: "note.text") { newItem = Tool(name: "", icon: "note.text", kind: .memo) }
                            Button("网页或项目", systemImage: "link") { newItem = Tool(name: "", icon: "link", kind: .link) }
                            Button("快捷指令", systemImage: "square.stack.3d.up") { newItem = Tool(name: "", icon: "square.stack.3d.up", kind: .shortcut) }
                            Button("照片", systemImage: "photo") { newItem = Tool(name: "照片", icon: "photo", kind: .photo) }
                            Button("时钟", systemImage: "clock") { newItem = Tool(name: "当地时间", icon: "clock", kind: .clock) }
                            Button("纪念日", systemImage: "calendar") { newItem = Tool(name: "", icon: "calendar", kind: .countdown) }
                            Button("计数器", systemImage: "plus.circle") { newItem = Tool(name: "", icon: "plus.circle", kind: .counter, value: "0") }
                        } label: {
                            Label("新建并放到桌面", systemImage: "plus.circle.fill")
                                .foregroundStyle(.primary)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .tint(.primary)
                        .accessibilityIdentifier("create-item")

                        if mode == .library {
                            rowDivider
                            Button(action: openStudio) {
                                HStack {
                                    Label("SL 工作室", systemImage: "pawprint.fill")
                                    Spacer()
                                    Text("5 位伙伴")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("library-studio")

                            rowDivider
                            Button { recentList = true } label: {
                                HStack {
                                    Label("最近打开", systemImage: "clock.arrow.circlepath")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("library-recent")

                            rowDivider
                            Button(action: edit) {
                                Label("布置桌面", systemImage: "rectangle.3.group")
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if mode == .recent {
                    SLSheetCard(header: active.name) {
                        if matches.isEmpty {
                            Text("这里会保留最近打开的内容。")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                        } else {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }

                    let showHistoryEntry = showStudyModules && desk.data.tool("/history") != nil
                    if showHistoryEntry || !matches.isEmpty {
                        SLSheetCard {
                            if showHistoryEntry, let history = desk.data.tool("/history") {
                                Button { choose(history) } label: {
                                    Text("查看学习记录")
                                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                        .padding(.horizontal, 16)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            if !matches.isEmpty {
                                if showHistoryEntry { rowDivider }
                                Button(role: .destructive) { desk.data.active.recent = [] } label: {
                                    Text("清空最近列表")
                                        .foregroundStyle(.red)
                                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                        .padding(.horizontal, 16)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    let personal = matches.filter {
                        $0.kind != .study && $0.kind != .space && (showMathLab || $0.kind != .graph)
                    }
                    let studyItems = showStudyModules ? matches.filter { $0.kind == .study } : []
                    let spaceItems = matches.filter { $0.kind == .space && (showStudyModules || $0.id != "learn") }

                    if mode == .library && matchesStudioQuery {
                        SLSheetCard(header: "工作室") {
                            Button(action: openStudio) {
                                HStack {
                                    Label("SL 工作室（5 位伙伴）", systemImage: "pawprint.fill")
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !personal.isEmpty {
                        SLSheetCard(header: "个人") {
                            ForEach(Array(personal.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }
                    if showStudyModules && !studyItems.isEmpty {
                        SLSheetCard(header: "学习") {
                            let visible = query.isEmpty && !allStudyTools ? Array(studyItems.prefix(2)) : studyItems
                            ForEach(Array(visible.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                            if query.isEmpty && studyItems.count > 2 {
                                rowDivider
                                Button { allStudyTools.toggle() } label: {
                                    Label(allStudyTools ? "收起学习工具" : "全部学习工具", systemImage: allStudyTools ? "chevron.up" : "chevron.down")
                                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                        .padding(.horizontal, 16)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if mode != .primary && !spaceItems.isEmpty {
                        SLSheetCard(header: "空间") {
                            ForEach(Array(spaceItems.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }
                    if matches.isEmpty && !(mode == .library && matchesStudioQuery) {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .slSoftScrollEdgeEffect()
    }

    private func row(_ item: Tool) -> some View {
        let pinned = active.pins.contains { $0.id == item.id }
        let editable = desk.data.items.contains { $0.id == item.id }
        return HStack(spacing: 8) {
            Button {
                switch mode {
                case .primary:
                    desk.data.active.primary = item.id
                    close()
                case .add:
                    if !pinned { desk.addPin(item) }
                    close()
                default:
                    choose(item)
                }
            } label: {
                Label(item.name, systemImage: item.icon).lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tool-" + item.id)

            if editable {
                Button { newItem = item } label: {
                    Image(systemName: "pencil")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("编辑" + item.name)
            }

            if mode == .primary {
                if active.primary == item.id {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                }
            } else {
                Button {
                    if pinned { desk.data.active.pins.removeAll { $0.id == item.id } }
                    else { desk.addPin(item) }
                } label: {
                    Image(systemName: pinned ? "checkmark.circle.fill" : "plus.circle")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(pinned ? "从桌面移除" : "放到桌面")
            }
        }
        .padding(.horizontal, 16)
        .contextMenu {
            if editable {
                Button("编辑", systemImage: "pencil") { newItem = item }
            }
        }
    }
}

private struct HostConnection: View {
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var client: RemoteClient
    @State private var directAddress = ""
    @State private var relayAddress = ""
    @State private var saveError: String?
    @State private var testing = false

    private var status: String {
        switch client.stage {
        case .connecting, .waiting, .scanning:
            return "连接中 · \(client.activeRouteLabel) · \(client.diagnostic.target) · \(client.diagnostic.stage)"
        case .hostStatus, .viewOnly, .requestingControl, .controllable:
            return "已连接 · \(client.activeRouteLabel) · \(client.diagnostic.target)"
        case .failed(let reason), .ended(let reason):
            return "未连接 · \(reason)"
        case .disconnected:
            return "未连接 · 尚未测试"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("直连地址")
            TextField("wss://100.91.5.8:47831/ws", text: $directAddress)
                .accessibilityIdentifier("direct-address")
                .frame(minHeight: 44)
            Text("ECS 中转地址")
            TextField("wss://47.76.35.239:47831/ws", text: $relayAddress)
                .accessibilityIdentifier("relay-address")
                .frame(minHeight: 44)
            Text(status).foregroundStyle(.secondary).accessibilityIdentifier("connection-status")
            if let saveError { Text(saveError).foregroundStyle(.red) }
            if client.trustedHost == nil || client.pendingSaveRecord != nil {
                Text(client.keychainError ?? "请先在「远程电脑」配对并保存本机信任。")
                    .foregroundStyle(.secondary)
            }
            Button(action: testConnection) {
                Text("保存并测试连接")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
                .buttonStyle(SoftPress())
                .accessibilityIdentifier("test-connection")
                .disabled(client.trustedHost == nil || client.pendingSaveRecord != nil || client.stage.isConnecting)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .keyboardType(.URL)
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear {
            client.reloadTrustedHost()
            directAddress = client.trustedHost.map { RemoteClient.directEndpoint(for: $0) } ?? RemoteClient.defaultDirectEndpoint
            relayAddress = client.trustedHost?.wanEp ?? RemoteClient.defaultRelayEndpoint
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { stopTest() }
        }
        .onDisappear { stopTest() }
    }

    private func testConnection() {
        saveError = client.updateDualEndpoints(lanRaw: directAddress, wanRaw: relayAddress)
        guard saveError == nil else { return }
        testing = true
        client.connectTrustedHost()
    }

    private func stopTest() {
        if testing { client.cancelToDisconnected(); testing = false }
    }
}
