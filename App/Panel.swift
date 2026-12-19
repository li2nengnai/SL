import SwiftUI

struct Panel: View {
    @EnvironmentObject private var layouts: SLPageLayouts
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var experienceUpdates: ExperienceUpdates
    @Environment(\.dismiss) private var dismiss
    @State private var composing = false
    let start: Page
    let homePinArea: CGSize
    let choose: (Tool) -> Void
    let edit: () -> Void
    @State private var query = ""
    @State private var newItem: Tool?
    @State private var rename = ""
    @State private var showName = false
    @State private var create = false
    @State private var confirmRemove = false
    @State private var reorder = false
    @State private var primaryList = false
    @State private var placementNotice: String?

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
            SLComposedPage(key: SLPageKey.panel(mode),
                           titles: [.context: "页面说明", .main: "当前列表", .actions: "顺手操作"], composing: $composing) { part in
                switch part {
                case .context:
                    SLRouteStrip(label: panelContext, icon: "circle.grid.2x2")
                case .main:
                    switch mode {
                    case .options: options
                    case .spaces: spaces
                    default: catalog
                    }
                case .actions:
                    panelAction
                }
            }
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
                        Button(reorder ? "保存" : "排序") { if !composing { withAnimation { reorder.toggle() } } }
                            .disabled(composing)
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
        .alert(create ? "新建空间" : "空间名称", isPresented: $showName) {
            TextField("名称", text: $rename)
            Button("取消", role:.cancel) {}
            Button("保存") {
                guard !composing else { return }
                let title = rename.trimmingCharacters(in: .whitespacesAndNewlines)
                if create {
                    let space = Space(name: title)
                    desk.data.spaces.append(space)
                    desk.data.current = space.id
                    dismiss()
                } else { desk.data.active.name = title }
            }.disabled(composing || rename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .alert("放到桌面", isPresented: Binding(
            get: { placementNotice != nil },
            set: { if !$0 { placementNotice = nil } }
        )) {
            Button("知道了", role: .cancel) { placementNotice = nil }
        } message: {
            Text(placementNotice ?? "")
        }
        .confirmationDialog("删除「" + active.name + "」的布局？资料库里的内容仍然保留。", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("删除空间",role:.destructive) {
                guard !composing else { return }
                desk.data.remove(active.id); dismiss()
            }
        }
    }

    private var panelContext: String {
        switch mode {
        case .library: return "把常用工具留在手边。"
        case .spaces: return "不同空间，各自的布置。"
        case .recent: return "继续上一次打开的内容。"
        case .options: return "设置只在这台设备上生效。"
        case .add: return "在当前空间放入一件东西。"
        case .primary: return "选择一个最常用的动作。"
        }
    }

    @ViewBuilder private var panelAction: some View {
        if mode == .library || mode == .add {
            HStack(spacing: 7) {
                    Menu {
                        Button("随手记",systemImage:"note.text") { newItem = Tool(name:"",icon:"note.text",kind:.memo) }
                        Button("网页或项目",systemImage:"link") { newItem = Tool(name:"",icon:"link",kind:.link) }
                        Button("快捷指令",systemImage:"square.stack.3d.up") { newItem = Tool(name:"",icon:"square.stack.3d.up",kind:.shortcut) }
                        Button("照片",systemImage:"photo") { newItem = Tool(name:"照片",icon:"photo",kind:.photo) }
                        Button("时钟",systemImage:"clock") { newItem = Tool(name:"当地时间",icon:"clock",kind:.clock) }
                        Button("纪念日",systemImage:"calendar") { newItem = Tool(name:"",icon:"calendar",kind:.countdown) }
                        Button("计数器",systemImage:"plus.circle") { newItem = Tool(name:"",icon:"plus.circle",kind:.counter,value:"0") }
                    } label: { Label("新建并放到桌面",systemImage:"plus.circle.fill").frame(minHeight: 44).padding(.horizontal, 8) }
                    .accessibilityIdentifier("create-item")

                if mode == .library {
                    Menu {
                        Button("摆放桌面组件", systemImage: "rectangle.grid.2x2", action: edit)
                        Button("编排首页", systemImage: "rectangle.3.group") {
                            layouts.requestedEditor = SLPageKey.home(active.id)
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }.accessibilityLabel("桌面编排")
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 12).buttonStyle(.plain)
        } else {
            Button {
                switch mode {
                case .options:
                    layouts.requestedEditor = SLPageKey.home(active.id)
                    dismiss()
                case .spaces:
                    create = true
                    rename = active.name.isEmpty ? "我的空间" : ""
                    showName = true
                default: dismiss()
                }
            } label: {
                Label(mode == .spaces ? "新建空间" : mode == .options ? "编排首页" : "回到空间",
                      systemImage: mode == .spaces ? "plus" : mode == .options ? "rectangle.3.group" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .slGlass(Capsule(), interactive: true)
            }.accessibilityIdentifier(mode == .options ? "home-layout-start" : "panel-main-action")
                .buttonStyle(SoftPress()).padding(.horizontal, 17).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var spaces: some View {
        List {
            Section {
                ForEach(desk.data.spaces) { space in
                    Button {
                        choose(space.link)
                    } label: {
                        HStack {
                            Label(space.name, systemImage: space.icon)
                            Spacer()
                            if active.id == space.id { Image(systemName: "checkmark").fontWeight(.semibold) }
                        }.frame(minHeight: 38).contentShape(Rectangle())
                    }
                }.onMove { src, dest in desk.data.spaces.move(fromOffsets: src, toOffset: dest) }
            } footer: { Text("也可以在云海上左右轻扫切换空间。") }
            Button { create = true; rename = ""; showName = true } label: {
                Label("新建空间", systemImage:"plus").frame(minHeight: 36)
            }.accessibilityIdentifier("new-space")
        }.environment(\.editMode, .constant(reorder ? .active : .inactive))
    }

    private var options: some View {
        Form {
            Section {
                Button(action: edit) { Label("布置桌面",systemImage:"rectangle.3.group") }
                    .accessibilityIdentifier("arrange")
                Button { primaryList = true } label: {
                    HStack {
                        Label("主按钮",systemImage:"capsule")
                        Spacer()
                        Text(desk.data.tool(active.primary)?.name ?? "").foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName:"chevron.right").font(.footnote)
                    }
                }
                Toggle("显示上次打开的内容", isOn: $desk.data.active.resume)
                Button { create = false; rename = active.name; showName = true } label: {
                    Label("重命名空间",systemImage:"pencil")
                }
                if desk.data.spaces.count > 1 {
                    Button("删除这个空间",role:.destructive) { confirmRemove = true }
                }
            } header: { Text(active.name) }
            Section {
                Picker("外观", selection: $desk.data.appearance) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                }
                Toggle("云海涌动",isOn:$desk.data.motion)
                if desk.data.motion {
                    Picker("速度",selection:$desk.data.speed) {
                        Text("舒缓").tag(0.6)
                        Text("自然").tag(1.0)
                        Text("澎湃").tag(1.5)
                    }
                }
            } footer: { Text("开启系统的「减弱动态效果」后，云海保持静止。") }
            Section {
                Button { choose(desk.data.tool("/import-export")!) } label: {
                    Label("学习备份",systemImage:"archivebox")
                }
                NavigationLink { ExperienceUpdateView() } label: {
                    Label("体验更新", systemImage: "square.and.arrow.down")
                }.accessibilityIdentifier("experience-updates")
                NavigationLink { SLBridgeUpdateView() } label: {
                    Label("电脑更新", systemImage: "desktopcomputer")
                }.accessibilityIdentifier("sl-bridge-settings")
                LabeledContent("SL", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
            } footer: { Text("在云海空白处长按可自由摆放。长按组件可以编辑内容或将它设为主按钮。") }
        }
    }

    private var catalog: some View {
        List {
            if mode == .recent {
                Section(active.name) {
                    ForEach(results) { row($0) }
                    if results.isEmpty { Text("这里会保留最近打开的内容。").foregroundStyle(.secondary) }
                }
                Section {
                    if let history = desk.data.tool("/history") { Button("查看学习记录") { choose(history) } }
                    if !active.recent.isEmpty { Button("清空最近列表",role:.destructive) { desk.data.active.recent = [] } }
                }
            } else {
                let matches = results
                Section("个人") { ForEach(matches.filter { $0.kind != .study && $0.kind != .space }) { row($0) } }
                Section("学习") { ForEach(matches.filter { $0.kind == .study }) { row($0) } }
                if mode != .primary {
                    Section("空间") { ForEach(matches.filter { $0.kind == .space }) { row($0) } }
                }
                if matches.isEmpty { ContentUnavailableView.search(text: query) }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索工具、笔记、空间")
    }

    @discardableResult
    private func addToCurrentSpace(_ item: Tool) -> Bool {
        if item.id != Tool.remoteDesktopID {
            desk.data.addPin(item)
            return true
        }
        guard homePinArea.width > 0, homePinArea.height > 0 else {
            placementNotice = "桌面还没准备好。回到当前空间，再试一次。"
            return false
        }
        guard let candidate = desk.data.remotePinInFreeCell(in: homePinArea) else {
            placementNotice = "这个空间没有空位。可以先移除一个组件，或换到另一个空间。"
            return false
        }
        desk.data.active.pins.append(candidate)
        return true
    }

    private func row(_ item: Tool) -> some View {
        let pinned = active.pins.contains { $0.id == item.id }
        let rowHeight: CGFloat = mode == .library && experienceUpdates.density == .spacious ? 56 : 40
        return HStack {
            Button {
                switch mode {
                case .primary:
                    desk.data.active.primary = item.id
                    dismiss()
                case .add:
                    if pinned || addToCurrentSpace(item) { dismiss() }
                default:
                    choose(item)
                }
            } label: {
                if item.id == Tool.remoteDesktopID && mode != .add && mode != .primary {
                    HStack(spacing: 12) {
                        Image(systemName: item.icon)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name)
                            Text("在 SL 内打开，也可放到当前空间")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, minHeight: max(rowHeight, 44), alignment: .leading)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                } else {
                    Label(item.name,systemImage:item.icon).lineLimit(2)
                        .frame(maxWidth: .infinity,minHeight: rowHeight,alignment: .leading).contentShape(Rectangle())
                }
            }.buttonStyle(.plain).accessibilityIdentifier("tool-" + item.id)
            if mode == .primary {
                if active.primary == item.id { Image(systemName: "checkmark") }
            } else {
                Button {
                    if pinned { desk.data.active.pins.removeAll { $0.id == item.id } }
                    else { addToCurrentSpace(item) }
                } label: {
                    Image(systemName:pinned ? "checkmark.circle.fill":"plus.circle")
                        .font(.title3).frame(width: 44,height: 44)
                }.buttonStyle(.plain)
                    .accessibilityLabel(pinned ? "从桌面移除" : "放到桌面")
                    .accessibilityIdentifier("pin-toggle-" + item.id)
            }
        }
        .swipeActions {
            if desk.data.items.contains(where: { $0.id == item.id }) {
                Button("编辑") { newItem = item }.tint(.indigo)
            }
        }
    }
}
