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
    @State private var searching = false
    @State private var folders: [LibraryFolder] = []
    @State private var newItem: Tool?
    @State private var rename = ""
    @State private var showName = false
    @State private var create = false
    @State private var confirmRemove = false
    @State private var confirmClear = false
    @State private var reorder = false
    @State private var primaryList = false
    @State private var placementNotice: String?

    private var active: Space { desk.data.active }
    private var mode: Page { primaryList ? .primary : start }
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var results: [Tool] {
        let library = desk.data
        let term = searchTerm
        let space = library.active
        let candidates = mode == .recent ? space.recent.compactMap { library.tool($0) } : library.catalog
        return candidates.filter { tool in
            tool.id != space.id && (mode != .primary || tool.kind != .space) &&
            (term.isEmpty || tool.name.localizedCaseInsensitiveContains(term) ||
             (tool.kind != .study && tool.value.localizedCaseInsensitiveContains(term)))
        }
    }

    var body: some View {
        NavigationStack(path: $folders) {
            SLComposedPage(key: SLPageKey.panel(mode),
                           titles: [.context: "页面说明", .main: "当前列表", .actions: "顺手操作"], composing: $composing) { part in
                switch part {
                case .context:
                    SLRouteStrip(label: panelContext, icon: mode == .options ? active.icon : "circle.grid.2x2")
                        .lineLimit(2)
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
            .background(Color.paper.ignoresSafeArea())
            .navigationDestination(for: LibraryFolder.self) { folder in
                let entries = results.filter { $0.folder == folder }
                List {
                    ForEach(entries) { row($0) }
                }
                .scrollContentBackground(.hidden)
                .background(Color.paper)
                .overlay {
                    if entries.isEmpty { ContentUnavailableView("这里还没有内容", systemImage: "folder") }
                }
                .navigationTitle(folder.rawValue)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }.accessibilityIdentifier("done")
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("done")
                }
                ToolbarItem(placement: .cancellationAction) {
                    if primaryList {
                        Button("返回") { query = ""; primaryList = false }
                    } else if mode == .spaces {
                        Button(reorder ? "保存" : "排序") { withAnimation(SLMotion.selection(reduced: reduce)) { reorder.toggle() } }
                            .disabled(composing)
                    }
                }
            }
        }
        .sheet(item: $newItem) { item in
            NavigationStack {
                ToolEditor(item: item, pinArea: desk.data.tool(item.id) == nil ? homePinArea : nil,
                           makePrimary: mode == .primary)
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
                    var updated = desk.data
                    updated.spaces.append(space)
                    updated.current = space.id
                    desk.data = updated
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
        case .library: return "点开目录，或直接搜索全部内容。"
        case .spaces: return "不同空间，各自的布置。"
        case .recent: return "继续上一次打开的内容。"
        case .options: return active.name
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
                    } label: {
                        Label("新建并放到桌面", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .slGlass(Capsule(), interactive: true)
                    }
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
                            .slGlass(Circle(), interactive: true)
                    }.accessibilityLabel("桌面编排")
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.vertical, 5).buttonStyle(SoftPress())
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
                case .primary where primaryList:
                    query = ""
                    primaryList = false
                default: dismiss()
                }
            } label: {
                Label(mode == .spaces ? "新建空间" : mode == .options ? "调整首页分区" : primaryList ? "返回设置" : "回到空间",
                      systemImage: mode == .spaces ? "plus" : mode == .options ? "rectangle.3.group" : "chevron.down")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .slGlass(Capsule(), interactive: true)
            }.accessibilityIdentifier(mode == .options ? "home-layout-start" : mode == .spaces ? "new-space" : "panel-main-action")
                .disabled(reorder)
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
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.disabled(reorder)
                }.onMove { src, dest in desk.data.spaces.move(fromOffsets: src, toOffset: dest) }
            } footer: { Text("也可以在云海上左右轻扫切换空间。") }
        }
        .scrollContentBackground(.hidden)
        .background(Color.paper)
        .environment(\.editMode, .constant(reorder ? .active : .inactive))
    }

    private var options: some View {
        Form {
            Section("当前空间") {
                Button(action: edit) {
                    LabeledContent {
                        Text("\(active.pins.count) 件").foregroundStyle(.secondary)
                    } label: { Label("摆放桌面组件", systemImage: "rectangle.grid.2x2") }
                }.accessibilityIdentifier("arrange")
                Button { primaryList = true } label: {
                    LabeledContent {
                        Text(desk.data.tool(active.primary)?.name ?? "随手记")
                            .foregroundStyle(.secondary).lineLimit(2)
                    } label: { Label("主按钮", systemImage: "capsule") }
                }.accessibilityIdentifier("choose-primary")
                Toggle(isOn: $desk.data.active.resume) {
                    Label("显示上次打开的内容", systemImage: "arrow.uturn.forward")
                }
                Button { create = false; rename = active.name; showName = true } label: {
                    Label("重命名空间", systemImage: "pencil")
                }
            }
            Section {
                Picker(selection: $desk.data.appearance) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                } label: { Label("外观", systemImage: "circle.lefthalf.filled") }
                Toggle(isOn: $desk.data.motion) {
                    Label("云海涌动", systemImage: "cloud")
                }.disabled(reduce)
                if desk.data.motion && !reduce {
                    Picker(selection: $desk.data.speed) {
                        Text("舒缓").tag(0.6)
                        Text("自然").tag(1.0)
                        Text("澎湃").tag(1.5)
                    } label: { Label("速度", systemImage: "speedometer") }
                }
            } header: { Text("所有空间") } footer: {
                if reduce { Text("系统已开启「减弱动态效果」。云海暂时静止，原有偏好会保留。") }
            }
            Section {
                if let backup = desk.data.tool("/import-export") {
                    Button { choose(backup) } label: { Label("学习备份", systemImage: "archivebox") }
                }
                NavigationLink { ExperienceUpdateView() } label: {
                    Label("体验更新", systemImage: "square.and.arrow.down")
                }.accessibilityIdentifier("experience-updates")
                NavigationLink { SLBridgeUpdateView() } label: {
                    Label("电脑更新", systemImage: "desktopcomputer")
                }.accessibilityIdentifier("sl-bridge-settings")
                LabeledContent {
                    Text(experienceUpdates.appVersion).foregroundStyle(.secondary)
                } label: {
                    Label("App 版本", systemImage: "info.circle")
                }
            } header: { Text("备份与更新") } footer: {
                Text("体验更新和电脑更新可应用支持的内容与样式。新版界面和原生功能需要用原签名覆盖安装 IPA。")
            }
            if desk.data.spaces.count > 1 {
                Section {
                    Button(role: .destructive) { confirmRemove = true } label: {
                        Label("删除这个空间", systemImage: "trash")
                    }
                } footer: { Text("只删除这个空间的布局。资料库内容和学习记录都会保留。") }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.paper)
    }

    private var catalog: some View {
        let matches = results
        return List {
            if mode == .recent {
                Section(active.name) {
                    ForEach(matches) { row($0) }
                    if matches.isEmpty && searchTerm.isEmpty {
                        Text("打开工具或笔记后，可以在这里继续。").foregroundStyle(.secondary)
                    }
                }
                if searchTerm.isEmpty {
                    Section {
                        if let history = desk.data.tool("/history") { Button("查看学习记录") { choose(history) } }
                        if !active.recent.isEmpty { Button("清空最近列表",role:.destructive) { confirmClear = true } }
                    }
                }
            } else if searchTerm.isEmpty {
                let groups = Dictionary(grouping: matches, by: \.folder)
                Section("常用") { ForEach(groups[nil] ?? []) { row($0) } }
                Section("目录") {
                    ForEach(LibraryFolder.allCases, id: \.self) { folder in
                        if let items = groups[folder] {
                            NavigationLink(value: folder) {
                                LabeledContent {
                                    Text("\(items.count)").foregroundStyle(.secondary).monospacedDigit()
                                } label: {
                                    Label(folder.rawValue, systemImage: folder.icon)
                                }.frame(minHeight: 44)
                            }
                            .accessibilityIdentifier("folder-" + folder.rawValue)
                        }
                    }
                }
            } else {
                ForEach(matches) { row($0) }
            }
            if matches.isEmpty && !searchTerm.isEmpty {
                ContentUnavailableView {
                    Label("没有找到匹配项", systemImage: "magnifyingglass")
                } description: {
                    Text("换个关键词，或回到完整列表。")
                } actions: {
                    Button("清除搜索") { query = ""; searching = false }.accessibilityIdentifier("clear-search")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.paper)
        .searchable(text: $query, isPresented: $searching,
                    placement: .navigationBarDrawer(displayMode: mode == .recent ? .automatic : .always),
                    prompt: mode == .recent ? "搜索最近打开的内容" : "搜索工具、笔记、空间")
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("清空这个空间的最近列表？学习记录和资料不会删除。", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空列表", role: .destructive) { desk.data.active.recent = [] }
        }
    }

    @discardableResult
    private func addToCurrentSpace(_ item: Tool) -> Bool {
        guard homePinArea.width > 0, homePinArea.height > 0 else {
            placementNotice = "桌面还没准备好。回到当前空间，再试一次。"
            return false
        }
        var updated = desk.data
        guard updated.addPin(item, in: homePinArea) else {
            placementNotice = "这个空间没有空位。可以先移除一个组件，或换到另一个空间。"
            return false
        }
        desk.data = updated
        return true
    }

    private func row(_ item: Tool) -> some View {
        let pinned = active.pins.contains { $0.id == item.id }
        let rowHeight: CGFloat = mode == .library && experienceUpdates.density == .spacious ? 56 : 44
        return HStack {
            Button {
                switch mode {
                case .primary:
                    desk.data.active.primary = item.id
                    folders.removeAll()
                    if primaryList { query = ""; primaryList = false } else { dismiss() }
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
                    .accessibilityLabel((pinned ? "从桌面移除" : "放到桌面") + item.name)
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
