import SwiftUI

struct Panel: View {
    @EnvironmentObject private var desk: Desk
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    @State private var dragOffset: CGFloat = 0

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

    private var sheetShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 34,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 34,
            style: .continuous
        )
    }

    private var headerBar: some View {
        VStack(spacing: 10) {
            Capsule()
                .fill(Color.primary.opacity(scheme == .dark ? 0.34 : 0.28))
                .frame(width: 38, height: 5)
                .padding(.top, 10)

            ZStack {
                Text(mode.rawValue)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .shadow(color: (scheme == .dark ? Color.black : Color.white).opacity(0.35), radius: 3, y: 0.5)

                SLGlassGroup(spacing: 10) {
                    HStack {
                        if primaryList {
                            Button("返回") { primaryList = false }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .frame(minWidth: 44, minHeight: 36)
                                .slGlass(in: Capsule(), style: .home, interactive: true)
                                .buttonStyle(.plain)
                        } else if mode == .spaces {
                            Button(reorder ? "保存" : "排序") { withAnimation { reorder.toggle() } }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 14)
                                .frame(minWidth: 44, minHeight: 36)
                                .slGlass(in: Capsule(), style: .home, interactive: true)
                                .buttonStyle(.plain)
                        }
                        Spacer()
                        Button("完成") { close() }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minWidth: 44, minHeight: 36)
                            .slGlass(in: Capsule(), style: .home, interactive: true)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("done")
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    dragOffset = max(0, value.translation.height)
                }
                .onEnded { value in
                    if value.translation.height > 90 || value.predictedEndTranslation.height > 180 {
                        close()
                    } else {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.16)) {
                            dragOffset = 0
                        }
                    }
                }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Group {
                switch mode {
                case .options: options
                case .spaces: spaces
                default: catalog
                }
            }
        }
        .background(PanelSheetBackground())
        .clipShape(sheetShape)
        .offset(y: dragOffset)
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
            Button("取消", role:.cancel) {}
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
            Button("删除空间",role:.destructive) { desk.data.remove(active.id); close() }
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
                .padding(.top, 12)
                .padding(.bottom, 36)
            }
        }
        .scrollContentBackground(.hidden)
        .slSoftScrollEdgeEffect()
    }

    private var options: some View {
        ScrollView {
            SLGlassGroup(spacing: 14) {
                VStack(spacing: 18) {
                    glassCard(header: active.name, footer: "长按云海空白处可布置桌面。长按组件可编辑内容或设为主按钮。") {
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

                    glassCard {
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
                    if desk.data.spaces.count > 1 {
                        glassCard {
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
        }
        .scrollContentBackground(.hidden)
        .slSoftScrollEdgeEffect()
    }

    private var catalog: some View {
        let matches = results
        return ScrollView {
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
            .padding(.top, 12)
            .padding(.bottom, 36)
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
                    ? [Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.38), Color(red: 0.769, green: 0.839, blue: 0.910).opacity(0.10), .clear]
                    : [.white.opacity(0.86), .white.opacity(0.24), .clear],
                startPoint: .top, endPoint: .bottom
            )
            ZStack {
                Color.clear
                UnevenRoundedRectangle(
                    topLeadingRadius: 34,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 34,
                    style: .continuous
                )
                .strokeBorder(rim, lineWidth: 1.0)
            }
        }
    }
}
