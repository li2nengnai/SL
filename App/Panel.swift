import SwiftUI
import UIKit

struct Panel: View {
    @EnvironmentObject private var desk: Desk
    @Environment(\.colorScheme) private var scheme
    let start: Page
    let choose: (Tool) -> Void
    let edit: () -> Void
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
    @State private var allStudyTools = false
    @State private var copiedSummary = false

    @AppStorage("sl.showStudyModules") private var showStudyModules = false
    @AppStorage("sl.hostEndpoint") private var hostEndpoint = ""
    @AppStorage("sl.preferDirect") private var preferDirect = true
    @AppStorage("sl.bgKeepAlive") private var bgKeepAlive = true
    @AppStorage("sl.videoQuality") private var videoQuality = "auto"
    @AppStorage("sl.stillEnhance") private var stillEnhance = true
    @AppStorage("sl.edgeFrost") private var edgeFrost = true
    @AppStorage("sl.pointerSensitivity") private var pointerSensitivity = 1.0
    @AppStorage("sl.naturalScroll") private var naturalScroll = true
    @AppStorage("sl.homeMotto") private var homeMotto = "云端常明"
    @AppStorage("sl.voicePolish") private var voicePolish = true
    @AppStorage("sl.voiceCancelHysteresis") private var voiceCancelHysteresis = true

    private var active: Space { desk.data.active }
    private var mode: Page { primaryList ? .primary : start }
    private var results: [Tool] {
        let options = desk.data.catalog.filter { tool in
            (showStudyModules || tool.kind != .study) &&
            tool.id != active.id && (mode != .primary || tool.kind != .space) &&
            (query.isEmpty || tool.name.localizedCaseInsensitiveContains(query) ||
             (tool.kind != .study && tool.value.localizedCaseInsensitiveContains(query)))
        }
        if mode == .recent { return active.recent.compactMap { id in options.first { $0.id == id } } }
        return options
    }

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .options: options
                case .spaces: spaces
                default: catalog
                }
            }
            .slSheetSurface()
            .navigationTitle(mode.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if primaryList {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("返回") { primaryList = false }
                    }
                } else if mode == .spaces {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(reorder ? "保存" : "排序") { withAnimation { reorder.toggle() } }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { close() }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("done")
                }
            }
        }
        .sheet(item: $newItem, onDismiss: {
            if let saved = pendingPin {
                pendingPin = nil
                desk.addPin(saved)
            }
        }) { item in
            NavigationStack {
                ToolEditor(item: item, pinNew: true, onPinNew: { pendingPin = $0 }) { saved in
                    if mode == .primary { desk.data.active.primary = saved.id }
                }
            }
            .presentationCornerRadius(32)
            .presentationDragIndicator(.visible)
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

    private var rowDivider: some View {
        Divider()
            .overlay(SLPalette.divider(for: scheme))
            .padding(.leading, 16)
    }

    private var spaces: some View {
        ScrollView {
            VStack(spacing: 18) {
                SLSheetCard(footer: "也可以在云海上左右轻扫切换空间。") {
                    ForEach(Array(desk.data.spaces.enumerated()), id: \.element.id) { idx, space in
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
                                        guard idx > 0 else { return }
                                        withAnimation { desk.data.spaces.swapAt(idx, idx - 1) }
                                    } label: {
                                        Image(systemName: "chevron.up")
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("上移" + space.name)
                                    .disabled(idx == 0)
                                    .opacity(idx == 0 ? 0.3 : 1)
                                    Button {
                                        guard idx + 1 < desk.data.spaces.count else { return }
                                        withAnimation { desk.data.spaces.swapAt(idx, idx + 1) }
                                    } label: {
                                        Image(systemName: "chevron.down")
                                            .frame(width: 44, height: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("下移" + space.name)
                                    .disabled(idx + 1 >= desk.data.spaces.count)
                                    .opacity(idx + 1 >= desk.data.spaces.count ? 0.3 : 1)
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
    }

    private var options: some View {
        ScrollView {
            VStack(spacing: 18) {
                // 1. 连接与宿主
                SLSheetCard(header: "连接与宿主") {
                    HStack(spacing: 12) {
                        Text("宿主地址")
                        Spacer(minLength: 8)
                        TextField("当前由工作台配置 · 47831", text: $hostEndpoint)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)

                    rowDivider

                    Toggle("优先直连", isOn: $preferDirect)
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

                // 3. 触控与指针
                SLSheetCard(header: "触控与指针") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("指针灵敏度")
                            Spacer()
                            Text(String(format: "%.1f×", pointerSensitivity))
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $pointerSensitivity, in: 0.5...2.5, step: 0.1)
                            .tint(SLPalette.mistCyan(for: scheme))
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)

                    rowDivider

                    Toggle("自然滚动", isOn: $naturalScroll)
                        .tint(Color(uiColor: .systemGreen))
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)

                    rowDivider

                    SLPointerTestPad(sensitivity: pointerSensitivity)
                        .padding(14)
                }

                // 4. 首页与外观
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
                            Text(desk.data.tool(active.primary)?.name ?? "")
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

                // 5. 语音与工作台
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

                    HStack(spacing: 8) {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(.secondary)
                        Text("SL 工作空间（5 位伙伴） · 已锁定保护")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .frame(minHeight: 48)
                    .padding(.horizontal, 16)
                }

                // 6. 关于与空间管理
                SLSheetCard(header: "关于与空间管理") {
                    if showStudyModules {
                        Button { choose(desk.data.tool("/import-export")!) } label: {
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

                    if desk.data.spaces.count > 1 {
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
    }

    private var appVersionString: String {
        let ver = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(ver) (\(build))"
    }

    private func copyDiagnosticSummary() {
        let host = hostEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = [
            "SkyLine (S·L) \(appVersionString)",
            "空间: \(active.name) (共 \(desk.data.spaces.count) 个)",
            "宿主: \(host.isEmpty ? "工作台配置·47831" : host)",
            "直连: \(preferDirect), 后台保活: \(bgKeepAlive)",
            "画质: \(videoQuality), 静止增强: \(stillEnhance), 边缘柔化: \(edgeFrost)",
            String(format: "指针灵敏度: %.1f×, 自然滚动: %@", pointerSensitivity, naturalScroll ? "开" : "关"),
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
                .background(SLPalette.cardFill(for: scheme), in: searchShape)
                .overlay(searchShape.strokeBorder(SLPalette.cardStroke(for: scheme), lineWidth: 0.5))
                .clipShape(searchShape)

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

                    if showStudyModules || !active.recent.isEmpty {
                        SLSheetCard {
                            if showStudyModules, let history = desk.data.tool("/history") {
                                Button { choose(history) } label: {
                                    Text("查看学习记录")
                                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                        .padding(.horizontal, 16)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                            if !active.recent.isEmpty {
                                if showStudyModules && desk.data.tool("/history") != nil { rowDivider }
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
                    let personal = matches.filter { $0.kind != .study && $0.kind != .space }
                    let studyItems = matches.filter { $0.kind == .study }
                    let spaceItems = matches.filter { $0.kind == .space }

                    if !personal.isEmpty {
                        SLSheetCard(header: "个人") {
                            ForEach(Array(personal.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }
                    if !studyItems.isEmpty {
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
                    if matches.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .scrollContentBackground(.hidden)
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
