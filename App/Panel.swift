import SwiftUI

struct Panel: View {
    @EnvironmentObject private var desk: Desk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let start: Page
    let choose: (Tool) -> Void
    let edit: () -> Void
    @Binding var editingTool: Bool
    @State private var query = ""
    @State private var newItem: Tool?
    @State private var rename = ""
    @State private var showName = false
    @State private var create = false
    @State private var confirmRemove = false
    @State private var reorder = false
    @State private var primaryList = false

    private var active: Space { desk.data.active }
    private var mode: Page { primaryList ? .primary : start }
    private var results: [Tool] {
        let options = desk.data.catalog.filter { tool in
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
            .clearNavigationBackgroundIfAvailable()
            .navigationTitle(mode.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("done")
                }
                ToolbarItem(placement: .cancellationAction) {
                    if primaryList {
                        Button("返回") { primaryList = false }
                    } else if mode == .spaces {
                        Button(reorder ? "保存" : "排序") { withAnimation { reorder.toggle() } }
                    }
                }
            }
        }
        .sheet(item: $newItem) { item in
            NavigationStack {
                ToolEditor(item: item, pinNew: desk.data.tool(item.id) == nil) { saved in
                    if mode == .primary { desk.data.active.primary = saved.id }
                }
            }.presentationDragIndicator(.visible)
        }
        .onChange(of: newItem != nil) { _, active in
            editingTool = active
        }
        .onDisappear { editingTool = false }
        .alert(create ? "新建空间" : "空间名称", isPresented: $showName) {
            TextField("名称", text: $rename)
            Button("取消", role:.cancel) {}
            Button("保存") {
                let title = rename.trimmingCharacters(in: .whitespacesAndNewlines)
                if create {
                    let space = Space(name: title)
                    desk.data.spaces.append(space)
                    desk.data.current = space.id
                    dismiss()
                } else { desk.data.active.name = title }
            }.disabled(rename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("删除「" + active.name + "」的布局？资料库里的内容仍然保留。", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("删除空间",role:.destructive) { desk.data.remove(active.id); dismiss() }
        }
    }

    @ViewBuilder
    private func glassCard<Content: View>(
        header: String? = nil,
        footer: String? = nil,
        interactive: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        VStack(alignment: .leading, spacing: 8) {
            if let header, !header.isEmpty {
                Text(header)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .shadow(color: (scheme == .dark ? Color.black : Color.white).opacity(0.35), radius: 2, y: 0.5)
                    .padding(.horizontal, 14)
            }
            VStack(spacing: 0) {
                content()
            }
            .clipShape(shape)
            .slGlass(in: shape, style: .sheetCard, interactive: interactive)
            .contentShape(shape)
            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .shadow(color: (scheme == .dark ? Color.black : Color.white).opacity(0.35), radius: 2, y: 0.5)
                    .padding(.horizontal, 14)
            }
        }
    }

    private var rowDivider: some View {
        Divider()
            .overlay(scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07))
            .padding(.leading, 16)
    }

    private var spaces: some View {
        ScrollView {
            SLGlassGroup(spacing: 14) {
                VStack(spacing: 18) {
                    glassCard(footer: "也可以在云海上左右轻扫切换空间。") {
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

                    glassCard(interactive: true) {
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
                .padding(.vertical, 12)
            }
        }
        .scrollContentBackground(.hidden)
        .slSoftScrollEdgeEffect()
    }

    private var options: some View {
        ScrollView {
            SLGlassGroup(spacing: 14) {
                VStack(spacing: 18) {
                    glassCard(header: active.name) {
                        Button(action: edit) {
                            Label("布置桌面", systemImage: "rectangle.3.group")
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

                    glassCard(footer: "开启系统的「减弱动态效果」后，云海保持静止。") {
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
                    }

                    glassCard(footer: "在云海空白处长按可自由摆放。长按组件可以编辑内容或将它设为主按钮。") {
                        Button { choose(desk.data.tool("/import-export")!) } label: {
                            Label("学习备份", systemImage: "archivebox")
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        rowDivider

                        HStack {
                            Text("SL")
                            Spacer()
                            Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 48)
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .scrollContentBackground(.hidden)
        .slSoftScrollEdgeEffect()
    }

    private var catalog: some View {
        ScrollView {
            SLGlassGroup(spacing: 14) {
                VStack(spacing: 18) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary.opacity(0.68))
                        TextField(
                            "",
                            text: $query,
                            prompt: Text("搜索工具、笔记、空间")
                                .foregroundStyle(.primary.opacity(0.58))
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.primary)
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.primary.opacity(0.55))
                                    .frame(width: 32, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除搜索")
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .slGlass(in: Capsule(), style: .sheetCard, interactive: true)

                    if mode == .library || mode == .add {
                        glassCard(interactive: true) {
                        Menu {
                            Button("随手记",systemImage:"note.text") { newItem = Tool(name:"",icon:"note.text",kind:.memo) }
                            Button("网页或项目",systemImage:"link") { newItem = Tool(name:"",icon:"link",kind:.link) }
                            Button("快捷指令",systemImage:"square.stack.3d.up") { newItem = Tool(name:"",icon:"square.stack.3d.up",kind:.shortcut) }
                            Button("照片",systemImage:"photo") { newItem = Tool(name:"照片",icon:"photo",kind:.photo) }
                            Button("时钟",systemImage:"clock") { newItem = Tool(name:"当地时间",icon:"clock",kind:.clock) }
                            Button("纪念日",systemImage:"calendar") { newItem = Tool(name:"",icon:"calendar",kind:.countdown) }
                            Button("计数器",systemImage:"plus.circle") { newItem = Tool(name:"",icon:"plus.circle",kind:.counter,value:"0") }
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
                    glassCard(header: active.name) {
                        if results.isEmpty {
                            Text("这里会保留最近打开的内容。")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .padding(.horizontal, 16)
                        } else {
                            ForEach(Array(results.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }

                    glassCard {
                        if let history = desk.data.tool("/history") {
                            Button { choose(history) } label: {
                                Text("查看学习记录")
                                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                    .padding(.horizontal, 16)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if !active.recent.isEmpty {
                            if desk.data.tool("/history") != nil { rowDivider }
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
                } else {
                    let matches = results
                    let personal = matches.filter { $0.kind != .study && $0.kind != .space }
                    let studyItems = matches.filter { $0.kind == .study }
                    let spaceItems = matches.filter { $0.kind == .space }

                    if !personal.isEmpty {
                        glassCard(header: "个人") {
                            ForEach(Array(personal.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }
                    if !studyItems.isEmpty {
                        glassCard(header: "学习") {
                            ForEach(Array(studyItems.enumerated()), id: \.element.id) { idx, item in
                                if idx > 0 { rowDivider }
                                row(item)
                            }
                        }
                    }
                    if mode != .primary && !spaceItems.isEmpty {
                        glassCard(header: "空间") {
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
            .padding(.vertical, 12)
            }
        }
        .scrollContentBackground(.hidden)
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
                    dismiss()
                case .add:
                    if !pinned { desk.data.addPin(item) }
                    dismiss()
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
                    else { desk.data.addPin(item) }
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

struct PanelSheetBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Rectangle()
                .fill(scheme == .dark ? Color(red: 0.086, green: 0.118, blue: 0.157) : Color(red: 0.969, green: 0.961, blue: 0.945))
        } else {
            let rim = LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.32), Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.10), .clear]
                    : [.white.opacity(0.75), .white.opacity(0.22), .clear],
                startPoint: .top, endPoint: .bottom
            )
            ZStack {
                Color.clear
                UnevenRoundedRectangle(
                    topLeadingRadius: 32,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 32,
                    style: .continuous
                )
                .strokeBorder(rim, lineWidth: 0.75)
            }
        }
    }
}

private struct SLPanelSheetChromeModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if reduceTransparency {
                content
                    .presentationBackground(
                        scheme == .dark
                            ? Color(red: 0.086, green: 0.118, blue: 0.157)
                            : Color(red: 0.969, green: 0.961, blue: 0.945)
                    )
            } else {
                // Native iOS 26 Liquid Glass partial-detent sheet (no custom material or stroke override).
                content
            }
        } else {
            content
                .presentationCornerRadius(32)
                .presentationBackground { PanelSheetBackground() }
        }
        #else
        content
            .presentationCornerRadius(32)
            .presentationBackground { PanelSheetBackground() }
        #endif
    }
}

extension View {
    func slPanelSheetChrome() -> some View {
        modifier(SLPanelSheetChromeModifier())
    }
}

private extension View {
    @ViewBuilder
    func clearNavigationBackgroundIfAvailable() -> some View {
        if #available(iOS 18.0, *) {
            self.containerBackground(.clear, for: .navigation)
        } else {
            self
        }
    }
}
