import SwiftUI

@main
struct SLApp: App {
    @StateObject private var desk = Desk()
    @StateObject private var learning = Learning()
    @StateObject private var experienceUpdates = ExperienceUpdates()
    @StateObject private var focusActivities = SLFocusActivities()
    @StateObject private var layouts = SLPageLayouts()
    var body: some Scene {
        WindowGroup {
            Home()
                .modifier(SLFocusLifecycle())
                .environmentObject(desk)
                .environmentObject(learning)
                .environmentObject(experienceUpdates)
                .environmentObject(focusActivities)
                .environmentObject(layouts)
                .preferredColorScheme(desk.data.appearance == 0 ? nil : desk.data.appearance == 1 ? .light : .dark)
                .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
                .tint(.primary)
        }
    }
}

enum Page: String, Identifiable {
    case recent = "最近", options = "空间设置", library = "资料库", spaces = "全部空间", add = "添加到桌面", primary = "主按钮"
    var id: String { rawValue }
}

struct Home: View {
    @EnvironmentObject private var layouts: SLPageLayouts
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var learning: Learning
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.openURL) private var openURL
    @State private var page: Page?
    @State private var editor: Tool?
    @State private var pending: Tool?
    @State private var study: Tool?
    @State private var editing = false
    @State private var graph = false
    @State private var remotePreview = false
    @State private var drag: String?
    @State private var translation = CGSize.zero
    @State private var layoutBeforeEdit: Space?
    @ScaledMetric private var headerSize = 36.0

    private var active: Space { desk.data.active }
    private var main: Tool { desk.data.tool(active.primary) ?? Tool.builtins[0] }
    private var motion: Animation? { SLMotion.settle(reduced: reduce) }

    var body: some View {
        SLComposedPage(key: SLPageKey.home(active.id),
                       titles: [.context: "空间抬头", .main: "桌面组件", .actions: "主操作"],
                       toolbarButton: false) { part in
            switch part {
            case .context: header
            case .main: canvas
            case .actions: footer
            }
        }
        .padding(.horizontal, 21)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .background {
            Sky(active: page == nil && editor == nil && study == nil && !graph && !remotePreview && !editing,
                live: desk.data.motion, speed: desk.data.speed)
        }
        .sensoryFeedback(.selection, trigger: desk.data.current)
        .sensoryFeedback(.impact(weight: .light), trigger: editing)
        .sheet(item: $page, onDismiss: afterPanel) { selected in
            Panel(start: selected, choose: { item in
                pending = item
                page = nil
            }, edit: {
                page = nil
                beginEdit()
            })
            .presentationDetents(selected == .spaces || selected == .recent ? [.medium, .large] : [.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        .sheet(item: $editor) { item in
            NavigationStack { ToolEditor(item: item, pinNew: false) }.presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $graph) { GraphLab() }
        .fullScreenCover(item: $study) { tool in
            StudyView(start: tool.value)
        }
        .fullScreenCover(isPresented: $remotePreview) { SLRemoteDesktopEntry() }
        .onAppear {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["SL_VALIDATE"] == "yes" {
                try! learning.checkOfflineStudy()
            }
            if let path = ProcessInfo.processInfo.environment["SL_CHECK_PATH"], let item = desk.data.tool(path) {
                launch(item)
            }
            #endif
        }
        .alert("SL", isPresented: Binding(get: { desk.problem != nil }, set: { if !$0 { desk.problem = nil } })) {
            Button("知道了") { desk.problem = nil }
        } message: { Text(desk.problem ?? "") }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            if editing {
                Button("取消") {
                    if let old = layoutBeforeEdit {
                        desk.data.active.pins = old.pins.filter { desk.data.tool($0.id) != nil }
                        desk.data.active.primary = desk.data.tool(old.primary) == nil ? "new" : old.primary
                    }
                    finishEdit()
                }.frame(height: 44)
                Spacer()
                Text("布置桌面").font(.headline)
                Spacer()
                Button("完成", action: finishEdit).bold().frame(height: 44).accessibilityIdentifier("finish-edit")
            } else {
                Button { page = .spaces } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text(context.date, format: .dateTime.month(.defaultDigits).day().weekday(.wide))
                                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        }
                        HStack(spacing: 9) {
                            Text(active.name)
                                .font(.system(size: min(headerSize, 48), weight: .bold))
                                .tracking(-0.9).lineLimit(1).minimumScaleFactor(0.65)
                                .contentTransition(.interpolate)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 13, weight: .bold))
                                .frame(width: 24, height: 24).background(.primary.opacity(0.07), in: Circle())
                        }
                    }.contentShape(Rectangle())
                }.accessibilityIdentifier("spaces").accessibilityHint("切换或新建空间")
                Spacer(minLength: 8)
                Button { page = .recent } label: {
                    Image(systemName: "clock.arrow.circlepath").frame(width: 46, height: 46).slGlass(Circle(), interactive: true)
                }.accessibilityLabel("最近").padding(.trailing, 8)
                Button { page = .options } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 46, height: 46).slGlass(Circle(), interactive: true)
                }.accessibilityLabel("空间设置").accessibilityIdentifier("options")
                    .contextMenu {
                        Button("编排当前页面", systemImage: "rectangle.3.group") { layouts.requestedEditor = SLPageKey.home(active.id) }
                        Button("摆放桌面组件", systemImage: "rectangle.grid.2x2", action: beginEdit)
                    }
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 21, weight: .medium))
        .frame(minHeight: 68).padding(.bottom, 18)
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let wantsShortcut = active.id == "personal" && !editing
                && !active.pins.contains { $0.id == Tool.remoteDesktopID }
            let space = wantsShortcut ? SLHomeRemotePlacement.firstFree(
                in: size, avoiding: active.pins.map { pinFrame($0, in: size) }
            ) : nil
            // Full custom layouts get a dedicated row instead of overlapping an existing pin.
            let fallback = wantsShortcut && space == nil && size.height >= 58 && size.width >= 96
            let grid = fallback ? CGSize(width: size.width, height: size.height - 58) : size
            let shortcut = space ?? (fallback ? SLHomeRemotePlacement.footer(in: size) : nil)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.4) { if !editing { beginEdit() } }
                    .gesture(DragGesture(minimumDistance: 30).onEnded { gesture in
                        let dx = gesture.translation.width
                        guard !editing, abs(dx) > abs(gesture.translation.height), abs(dx) > 52 else { return }
                        let next = desk.data.spaceIndex + (dx < 0 ? 1 : -1)
                        if desk.data.spaces.indices.contains(next) { switchSpace(desk.data.spaces[next].id) }
                    })
                if editing {
                    Canvas { context, rect in
                        for x in stride(from: 1.0, through: rect.width, by: 20) {
                            for y in stride(from: 1.0, through: rect.height, by: 20) {
                                context.fill(Path(ellipseIn: CGRect(x:x,y:y,width:2,height:2)), with:.color(.primary.opacity(0.19)))
                            }
                        }
                    }.allowsHitTesting(false)
                }
                ForEach(active.pins) { pin in
                    if let item = desk.data.tool(pin.id) {
                        pinView(item, pin: pin, in: grid).zIndex(drag == item.id ? 1 : 0)
                    }
                }
                if let shortcut {
                    Button { launch(Tool.remoteDesktop) } label: {
                        PinFace(item: Tool.remoteDesktop, size: 1)
                            .frame(width: shortcut.width, height: shortcut.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress())
                    .accessibilityLabel(Tool.remoteDesktop.name)
                    .accessibilityHint("打开 SL 内的电脑连接页面")
                    .accessibilityIdentifier("pin-remote-desktop")
                    .offset(x: shortcut.minX, y: shortcut.minY)
                }
            }.coordinateSpace(name: "sl-home-grid").id(active.id).transition(.opacity)
        }
    }

    private func pinFrame(_ pin: Pin, in size: CGSize) -> CGRect {
        let w = min(size.width, pin.size == 0 ? 52 : pin.size == 1 ? size.width * 0.46 : size.width * 0.92)
        let h = min(size.height, pin.size == 2 ? 124.0 : 52.0)
        return CGRect(x: min(pin.x * size.width, size.width - w),
                      y: min(pin.y * size.height, size.height - h), width: w, height: h)
    }

    private func pinView(_ item: Tool, pin: Pin, in size: CGSize) -> some View {
        let frame = pinFrame(pin, in: size)
        let w = frame.width, h = frame.height, x = frame.minX, y = frame.minY
        let dragging = drag == pin.id
        let delta = dragging ? translation : .zero
        return Group {
            if editing {
                PinFace(item: item, size: pin.size)
                    .frame(width: w, height: h)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("move-" + item.id)
                    .accessibilityAction(named: Text("向左移动")) { nudge(pin.id, dx: -20, dy: 0, in: size, width: w, height: h) }
                    .accessibilityAction(named: Text("向右移动")) { nudge(pin.id, dx: 20, dy: 0, in: size, width: w, height: h) }
                    .accessibilityAction(named: Text("向上移动")) { nudge(pin.id, dx: 0, dy: -20, in: size, width: w, height: h) }
                    .accessibilityAction(named: Text("向下移动")) { nudge(pin.id, dx: 0, dy: 20, in: size, width: w, height: h) }
                    .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .named("sl-home-grid")).onChanged { value in
                        drag = pin.id
                        translation = value.translation
                    }.onEnded { value in
                        guard let index = active.pins.firstIndex(where: { $0.id == pin.id }) else { return }
                        var pins = active.pins
                        var moved = pins.remove(at: index)
                        moved.x = snapped(x + value.translation.width, extent: size.width, item: w)
                        moved.y = snapped(y + value.translation.height, extent: size.height, item: h)
                        pins.append(moved)
                        withAnimation(motion) {
                            desk.data.active.pins = pins
                            drag = nil
                            translation = .zero
                        }
                    })
                    .overlay(alignment: .topLeading) {
                        Button { withAnimation(motion) { desk.data.active.pins.removeAll { $0.id == pin.id } } } label: {
                            Image(systemName: "minus.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,.black)
                                .font(.title3).frame(width: 40,height: 40)
                        }.offset(x: -18, y: -16).accessibilityLabel("移除" + item.name)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Button {
                            if let i = active.pins.firstIndex(where: { $0.id == pin.id }) {
                                withAnimation(motion) { desk.data.active.pins[i].size = (pin.size + 1) % 3 }
                            }
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(.black,.white).font(.title3).frame(width: 40,height: 40)
                        }.offset(x: 15, y: 14).accessibilityLabel("调整大小")
                    }
            } else {
                Button { launch(item) } label: {
                    PinFace(item: item, size: pin.size).frame(width: w, height: h).contentShape(Rectangle())
                }.buttonStyle(SoftPress()).accessibilityLabel(item.name).accessibilityIdentifier("pin-" + item.id)
                    .contextMenu {
                        if item.kind != .space {
                            Button("设为主按钮", systemImage: "capsule") { desk.data.active.primary = item.id }
                        }
                        if desk.data.items.contains(where: { $0.id == item.id }) {
                            Button("编辑", systemImage: "pencil") { editor = item }
                        }
                        Button("布置桌面", systemImage: "rectangle.3.group", action: beginEdit)
                        Button("从桌面移除", systemImage: "minus.circle", role: .destructive) {
                            desk.data.active.pins.removeAll { $0.id == item.id }
                        }
                    }
            }
        }
        .scaleEffect(dragging && !reduce ? 1.04 : 1)
        .offset(x: x + delta.width, y: y + delta.height)
    }

    private func snapped(_ coordinate: CGFloat, extent: CGFloat, item: CGFloat) -> Double {
        guard extent > 0, coordinate.isFinite else { return 0 }
        let limit = max(0, extent - item)
        let clamped = max(0, min(limit, coordinate))
        let guide = (clamped / 20).rounded() * 20
        let target = abs(guide - clamped) <= 7 ? max(0, min(limit, guide)) : clamped
        return Double(target / extent)
    }

    private func nudge(_ id: String, dx: CGFloat, dy: CGFloat, in size: CGSize, width: CGFloat, height: CGFloat) {
        guard editing, let index = active.pins.firstIndex(where: { $0.id == id }) else { return }
        let pin = active.pins[index]
        let x = min(pin.x * size.width, max(0, size.width - width))
        let y = min(pin.y * size.height, max(0, size.height - height))
        withAnimation(motion) {
            desk.data.active.pins[index].x = snapped(x + dx, extent: size.width, item: width)
            desk.data.active.pins[index].y = snapped(y + dy, extent: size.height, item: height)
        }
    }
    private var footer: some View {
        VStack(spacing: 14) {
            if editing {
                Text("拖动摆放，右下角切换大小")
                    .font(.footnote.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
                    .slGlass(Capsule(), interactive: true)
            } else if active.resume, let last = active.recent.first, last != main.id,
                      let item = desk.data.tool(last), item.kind != .space {
                Button { launch(item) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.uturn.forward")
                        Text("继续 · " + item.name).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }.font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: 40)
                        .slGlass(Capsule(), interactive: true)
                }.buttonStyle(SoftPress()).accessibilityIdentifier("resume")
            }
            HStack(spacing: 12) {
                Button {
                    if editing { page = .primary }
                    else { launch(main) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: editing ? "slider.horizontal.3" : main.icon)
                        Text(editing ? "更换主按钮" : main.name).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .font(.headline).frame(maxWidth: .infinity).frame(height: 62)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(.primary, in: Capsule())
                }.accessibilityIdentifier("main-action")
                Button { page = editing ? .add : .library } label: {
                    Image(systemName: editing ? "plus" : "square.grid.2x2")
                        .font(.system(size: 21, weight: .medium)).frame(width: 62,height: 62)
                        .slGlass(Circle(), interactive: true)
                }.accessibilityLabel(editing ? "添加到桌面" : "资料库").accessibilityIdentifier("library")
            }.buttonStyle(SoftPress()).shadow(color: .black.opacity(0.12),radius: 14,y: 5)
        }.frame(maxWidth: .infinity).padding(.top, 14)
    }

    private func switchSpace(_ id: String) {
        withAnimation(motion) { desk.data.current = id }
    }
    private func beginEdit() {
        layoutBeforeEdit = active
        withAnimation(motion) { editing = true }
    }
    private func finishEdit() {
        withAnimation(motion) { editing = false; drag = nil; translation = .zero }
    }
    private func afterPanel() {
        if let item = pending { pending = nil; launch(item) }
    }
    private func launch(_ item: Tool) {
        if item.id == Tool.remoteDesktopID {
            remotePreview = true
            return
        }
        switch item.kind {
        case .space: switchSpace(item.id)
        case .study:
            desk.data.touch(item.id)
            study = item
        case .compose:
            editor = Tool(name: "", icon: "note.text", kind: .memo)
        case .shortcut, .link:
            if let url = item.url {
                openURL(url) { success in
                    if success { desk.data.touch(item.id) }
                    else { desk.problem = "打不开这个地址，请检查链接或快捷指令。" }
                }
            }
        case .graph:
            desk.data.touch(item.id)
            graph = true
        case .counter:
            var next = item
            next.value = String((Int(item.value) ?? 0) + 1)
            desk.data.save(next)
            desk.data.touch(item.id)
        default:
            desk.data.touch(item.id)
            editor = item
        }
    }
}

struct SoftPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.954 : 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
            .animation(SLMotion.press(reduced: reduce), value: configuration.isPressed)
    }
}
