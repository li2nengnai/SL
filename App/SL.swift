import SwiftUI

@main
struct SLApp: App {
    @UIApplicationDelegateAdaptor(SLRemoteOrientation.self) private var orientation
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
    @State private var homePinArea = CGSize.zero
    @State private var remotePreview = false
    @State private var homeTool: Tool?
    @State private var layoutBeforeEdit: Space?
    @State private var blocked = false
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
            Sky(active: homeTool == nil && page == nil && editor == nil && study == nil && !remotePreview && !editing,
                live: desk.data.motion, speed: desk.data.speed)
        }
        .sensoryFeedback(.selection, trigger: desk.data.current)
        .sensoryFeedback(.impact(weight: .light), trigger: editing)
        #if DEBUG && targetEnvironment(simulator)
        .overlay {
            if ProcessInfo.processInfo.environment["SL_WIDGET_PROOF"] == "1" {
                SLWidgetProof(open: openWidget)
            }
        }
        #endif
        .sheet(item: $page, onDismiss: afterPanel) { selected in
            Panel(start: selected, homePinArea: homePinArea, choose: { item in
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
            NavigationStack { ToolEditor(item: item) }
                .presentationDetents(item.kind == .memo ? [.medium, .large] : [.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $homeTool) { item in
            Group {
                if item.id == Tool.remoteDesktopID {
                    SLRemoteDesktopEntry()
                } else {
                    StudyView(start: item.value)
                        .interactiveDismissDisabled()
                }
            }
            .presentationDetents([.fraction(0.84), .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(34)
        }
        .fullScreenCover(item: $study) { tool in
            StudyView(start: tool.value)
        }
        .fullScreenCover(isPresented: $remotePreview) { SLRemoteDesktopEntry() }
        .onOpenURL(perform: openWidget)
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
                        var restored = active
                        restored.pins = old.pins.filter { desk.data.tool($0.id) != nil }
                        restored.primary = desk.data.tool(old.primary) == nil ? "new" : old.primary
                        desk.data.active = restored
                    }
                    finishEdit()
                }.frame(height: 44)
                Spacer()
                Text("布置桌面").font(.headline)
                Spacer()
                Button("完成", action: finishEdit).bold().frame(height: 44).accessibilityIdentifier("finish-edit")
            } else {
                Button { page = .spaces } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            Text(context.date, format: .dateTime.month(.defaultDigits).day().weekday(.wide))
                                .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                        }
                        HStack(spacing: 8) {
                            Text(active.name)
                                .font(.system(size: min(headerSize, 48), weight: .bold))
                                .tracking(-0.8).lineLimit(1).minimumScaleFactor(0.68)
                                .contentTransition(.interpolate)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 24, height: 24).background(.primary.opacity(0.075), in: Circle())
                        }
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(SoftPress()).accessibilityIdentifier("spaces").accessibilityHint("切换或新建空间")
                    .accessibilityValue("第 \(desk.data.spaceIndex + 1) 个空间，共 \(desk.data.spaces.count) 个")
                Spacer(minLength: 8)
                Button { page = .recent } label: {
                    Image(systemName: "clock.arrow.circlepath").frame(width: 46, height: 46).slGlass(Circle(), interactive: true)
                }.buttonStyle(SoftPress()).accessibilityLabel("最近").padding(.trailing, 8)
                Button { page = .options } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 46, height: 46).slGlass(Circle(), interactive: true)
                }.buttonStyle(SoftPress()).accessibilityLabel("空间设置").accessibilityIdentifier("options")
                    .contextMenu {
                        Button("编排当前页面", systemImage: "rectangle.3.group") { layouts.requestedEditor = SLPageKey.home(active.id) }
                        Button("摆放桌面组件", systemImage: "rectangle.grid.2x2", action: beginEdit)
                            .accessibilityIdentifier("sl-home-arrange-pins")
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
                        pinView(item, pin: pin, in: size)
                    }
                }
            }.coordinateSpace(name: "sl-home-grid").id(active.id).transition(reduce ? .identity : .opacity)
                .onAppear { homePinArea = size }
                .onChange(of: size) { _, updated in homePinArea = updated }
        }
    }

    private func pinView(_ item: Tool, pin: Pin, in size: CGSize) -> some View {
        let frame = pin.frame(in: size)
        let w = frame.width, h = frame.height, x = frame.minX, y = frame.minY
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
                    .overlay(alignment: .topLeading) {
                        Button { withAnimation(motion) { desk.data.active.pins.removeAll { $0.id == pin.id } } } label: {
                            Image(systemName: "minus.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white,.black)
                                .font(.title3).frame(width: 44,height: 44)
                        }.offset(x: -18, y: -16).accessibilityLabel("移除" + item.name)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Button {
                            var resized = pin
                            resized.size = (pin.size + 1) % 3
                            if resized.size == 2 && !active.canPlace(resized, in: size) { resized.size = 0 }
                            withAnimation(motion) { commitPin(resized, in: size) }
                        } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right.circle.fill").symbolRenderingMode(.palette)
                                .foregroundStyle(.black,.white).font(.title3).frame(width: 44,height: 44)
                        }.offset(x: 15, y: 14).accessibilityLabel("调整大小")
                    }
                    .modifier(PinDrag { delta in
                        var moved = pin
                        moved.x = snapped(x + delta.width, extent: size.width, item: w)
                        moved.y = snapped(y + delta.height, extent: size.height, item: h)
                        commitPin(moved, in: size)
                    })
            } else {
                Button { launch(item, fromHome: true) } label: {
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
        .offset(x: x, y: y)
    }

    private func commitPin(_ pin: Pin, in area: CGSize) {
        blocked = false
        guard let index = active.pins.firstIndex(where: { $0.id == pin.id }),
              pin != active.pins[index] else { return }
        guard active.canPlace(pin, in: area) else {
            blocked = true
            return
        }
        desk.data.active.pins[index] = pin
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
        var pin = active.pins[index]
        let x = min(pin.x * size.width, max(0, size.width - width))
        let y = min(pin.y * size.height, max(0, size.height - height))
        pin.x = snapped(x + dx, extent: size.width, item: width)
        pin.y = snapped(y + dy, extent: size.height, item: height)
        withAnimation(motion) { commitPin(pin, in: size) }
    }
    private var footer: some View {
        VStack(spacing: 14) {
            // Keep the measured pin area stable through editing and recent-item changes.
            HStack(spacing: 10) {
                if editing {
                    Text(blocked ? "位置已占用，已回到原位" : "拖动摆放，右下角调整大小")
                        .font(.footnote.weight(.medium)).lineLimit(2).minimumScaleFactor(0.75)
                        .multilineTextAlignment(.center)
                        .sensoryFeedback(.warning, trigger: blocked) { _, value in value }
                } else {
                    if active.id != "personal", let home = desk.data.spaces.first(where: { $0.id == "personal" }) {
                        Button { switchSpace(home.id) } label: {
                            Image(systemName: "house").frame(width: 44, height: 44).slGlass(Circle(), interactive: true)
                        }.accessibilityLabel("回到" + home.name).accessibilityIdentifier("return-home")
                    }
                    if active.resume, let last = active.recent.first, last != main.id,
                       let item = desk.data.tool(last), item.kind != .space {
                        Button { launch(item, fromHome: true) } label: {
                            Label("继续 · " + item.name, systemImage: "arrow.uturn.forward").lineLimit(1)
                                .padding(.horizontal, 16).frame(height: 44).slGlass(Capsule(), interactive: true)
                        }.accessibilityIdentifier("resume")
                    } else if active.pins.isEmpty {
                        Button { page = .library } label: {
                            Label("挑选桌面组件", systemImage: "plus").frame(minHeight: 44)
                        }
                    }
                }
            }.frame(height: 44).font(.subheadline.weight(.semibold)).buttonStyle(SoftPress())
            HStack(spacing: 12) {
                Button {
                    if editing { page = .primary }
                    else { launch(main, fromHome: true) }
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
                    .accessibilityHint(editing ? "" : "长按可切换空间或打开设置")
                    .contextMenu {
                        if !editing {
                            ForEach(desk.data.spaces) { space in
                                Button(space.name, systemImage: space.id == active.id ? "checkmark" : space.icon) {
                                    switchSpace(space.id)
                                }.disabled(space.id == active.id)
                            }
                            Divider()
                            Button("空间设置", systemImage: "slider.horizontal.3") { page = .options }
                        }
                    }
            }.buttonStyle(SoftPress()).shadow(color: .black.opacity(0.12),radius: 14,y: 5)
        }.frame(maxWidth: .infinity).padding(.top, 14)
    }

    private func switchSpace(_ id: String) {
        withAnimation(motion) { desk.data.current = id }
    }
    private func beginEdit() {
        blocked = false
        layoutBeforeEdit = active
        withAnimation(motion) { editing = true }
    }
    private func finishEdit() {
        withAnimation(motion) { editing = false }
    }
    private func afterPanel() {
        if let item = pending { pending = nil; launch(item) }
    }
    private func openWidget(_ url: URL) {
        // Never dismiss an unfinished note, layout, study session or live connection.
        guard let action = SLWidgetAction(url: url), !editing, editor == nil,
              homeTool == nil, study == nil, !remotePreview, page == nil else { return }
        let id: String
        switch action {
        case .note: id = "new"
        case .remote: id = Tool.remoteDesktopID
        case .focus: id = "/plan"
        case .library: page = .library; return
        }
        if let item = Tool.builtins.first(where: { $0.id == id }) { launch(item) }
    }

    private func launch(_ item: Tool, fromHome: Bool = false) {
        if fromHome && (item.id == Tool.remoteDesktopID || item.kind == .study) {
            homeTool = item
            return
        }
        if item.id == Tool.remoteDesktopID {
            remotePreview = true
            return
        }
        switch item.kind {
        case .space: switchSpace(item.id)
        case .study:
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
        case .counter:
            var next = item
            next.value = String((Int(item.value) ?? 0) + 1)
            var updated = desk.data
            updated.save(next)
            updated.touch(item.id)
            desk.data = updated
        default:
            desk.data.touch(item.id)
            editor = item
        }
    }
}

private struct PinDrag: ViewModifier {
    let drop: (CGSize) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @GestureState private var translation = CGSize.zero

    func body(content: Content) -> some View {
        content
            .scaleEffect(translation != .zero && !reduce ? 1.04 : 1)
            .offset(translation)
            .zIndex(translation == .zero ? 0 : 1)
            .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .named("sl-home-grid"))
                .updating($translation) { value, delta, _ in delta = value.translation }
                .onEnded { drop($0.translation) })
    }
}

struct SoftPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.964 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(SLMotion.press(reduced: reduce), value: configuration.isPressed)
    }
}
