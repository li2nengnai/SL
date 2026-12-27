import SwiftUI
import UserNotifications

final class SLNotifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var target: String?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let slot = response.notification.request.content.userInfo["slot"] as? String,
              RemoteAgentSlot.defaults.contains(where: { $0.slot == slot }) else { return }
        await MainActor.run { self.target = slot }
    }

    static func notifyReview(slot: String, name: String) {
        guard UserDefaults.standard.bool(forKey: "slReviewAlerts") else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(name) 待查看"
        content.body = "输出已暂停，轻点打开对应窗口。"
        content.userInfo = ["slot": slot]
        let request = UNNotificationRequest(identifier: "sl.review.\(slot)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    static func clearReviews() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: RemoteAgentSlot.defaults.map { "sl.review.\($0.slot)" })
    }
}

@main
struct SLApp: App {
    @UIApplicationDelegateAdaptor(SLNotifications.self) private var notifications
    @StateObject private var desk = Desk()
    @StateObject private var learning = Learning()
    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.environment["SL_CHECK_WIDGET"] == "dispatch" {
                    let sample = SLActivityAttributes.ContentState(
                        phase: .viewing, connectionState: "只看", agentName: "Codex",
                        taskProgress: 1, statusDetail: "", slotId: "codex",
                        dispatches: [
                            SLDispatch(id: "gemini", name: "Gemini", status: .review),
                            SLDispatch(id: "codex", name: "Codex", status: .running),
                            SLDispatch(id: "dsh", name: "DSH", status: .sending),
                            SLDispatch(id: "doubao", name: "豆包", status: .done)
                        ])
                    VStack(spacing: 32) {
                        SLDispatchView(state: sample, stale: false, lockScreen: false)
                        SLDispatchView(state: sample, stale: false, lockScreen: true)
                        SLDispatchView(state: sample, stale: true, lockScreen: true)
                    }
                    .padding(20)
                    .frame(maxHeight: .infinity)
                    .background { Sky(active: true, live: false, speed: desk.data.speed).ignoresSafeArea() }
                } else if ProcessInfo.processInfo.environment["SL_CHECK_WIDGET"] == "yes" {
                    SLAgentQuickWidgetView(date: .now, snapshot: nil)
                        .frame(width: 320, height: 140)
                        .padding()
                        .background { Sky(active: true, live: false, speed: desk.data.speed) }
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                } else if let path = ProcessInfo.processInfo.environment["SL_CHECK_PATH"],
                          !path.isEmpty, desk.data.tool(path)?.kind == .study {
                    StudyView(start: path)
                } else {
                    Home()
                }
                #else
                Home()
                #endif
            }
                .environmentObject(desk)
                .environmentObject(learning)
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
    @EnvironmentObject private var notifications: SLNotifications
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var learning: Learning
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.openURL) private var openURL
    @StateObject private var remoteClient = RemoteClient()
    @State private var page: Page?
    @State private var editor: Tool?
    @State private var pending: Tool?
    @State private var study: Tool?
    @State private var editing = false
    @State private var graph = false
    @State private var remote = false
    @State private var remoteTargetSlot: String?
    @State private var remotePullClipboard = false
    @State private var remoteLinkNonce = 0
    @State private var deferredRemoteLink: (slot: String?, pullClipboard: Bool)?
    @State private var panelEditingTool = false
    @State private var draggingPinID: String?
    @State private var layoutBeforeEdit: Space?
    @State private var studio = false
    @State private var pendingStudio = false
    @State private var pendingRemoteAfterStudio = false
    private let showStudyModules = false
    private let showMathLab = false

    private var active: Space { desk.data.active }
    private var visibleSpaces: [Space] {
        desk.data.visibleSpaces(showStudyModules: showStudyModules)
    }
    private func isToolVisible(_ tool: Tool) -> Bool {
        tool.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab)
    }
    private var visiblePins: [Pin] {
        active.pins.filter { pin in
            guard let item = desk.data.tool(pin.id) else { return false }
            return isToolVisible(item)
        }
    }
    private var visibleResumeTool: Tool? {
        guard active.resume else { return nil }
        for id in active.recent {
            guard id != main.id,
                  let item = desk.data.tool(id),
                  item.kind != .space,
                  isToolVisible(item) else { continue }
            return item
        }
        return nil
    }
    private var main: Tool {
        if let tool = desk.data.tool(active.primary), isToolVisible(tool) {
            return tool
        }
        return Tool.builtins[0]
    }
    private var homeActive: Bool { page == nil && editor == nil && study == nil && !graph && !remote && !studio }
    private var motion: Animation? { reduce ? nil : .spring(duration: 0.36, bounce: 0.16) }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                canvas
                footer
            }
            .ignoresSafeArea(.keyboard)
            .padding(.horizontal, 21)
            .padding(.top, 12)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .allowsHitTesting(page == nil)
            .accessibilityHidden(page != nil)

            if let selected = page {
                Panel(start: selected, choose: { item in
                    pending = item
                    closePanel()
                }, edit: {
                    closePanel()
                    beginEdit()
                }, openStudio: {
                    pendingStudio = true
                    closePanel()
                }, close: closePanel, editingTool: $panelEditingTool)
                .environmentObject(remoteClient)
                .transition(reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .zIndex(20)
            }
        }
        .animation(reduce ? nil : .spring(response: 0.34, dampingFraction: 0.88), value: page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Sky(active: homeActive,
                live: desk.data.motion, speed: desk.data.speed)
        }
        .sensoryFeedback(.selection, trigger: desk.data.current)
        .sensoryFeedback(.impact(weight: .light), trigger: editing)
        .onChange(of: page) { oldValue, newValue in
            if oldValue != nil && newValue == nil {
                afterPanel()
            }
        }
        .sheet(item: $editor, onDismiss: consumeDeferredRemoteLinkIfIdle) { item in
            ToolEditor(item: item, pinNew: false)
                .slPanelSheet()
        }
        .sheet(isPresented: $graph) { GraphLab() }
        .fullScreenCover(isPresented: $studio, onDismiss: afterStudioDismiss) {
            SLStudioStageHostView(client: remoteClient, onConnectRemote: {
                pendingRemoteAfterStudio = true
                studio = false
            })
        }
        .fullScreenCover(isPresented: $remote, onDismiss: {
            remoteTargetSlot = nil
            remotePullClipboard = false
        }) {
            RemoteView(client: remoteClient, initialSlot: remoteTargetSlot, autoPullClipboard: remotePullClipboard, deepLinkNonce: remoteLinkNonce)
        }
        .fullScreenCover(item: $study, onDismiss: consumeDeferredRemoteLinkIfIdle) { tool in
            StudyView(start: tool.value)
        }
        .onChange(of: panelEditingTool) { _, isEditing in
            if !isEditing { consumeDeferredRemoteLinkIfIdle() }
        }
        .onChange(of: notifications.target, initial: true) { _, slot in
            guard let slot else { return }
            notifications.target = nil
            routeRemoteLink((slot, false))
        }
        .onOpenURL { url in
            if let parsed = SLRemoteDeepLink.parse(url) {
                routeRemoteLink(parsed)
            }
        }
        .onAppear {
            ensureVisibleSpace()
            #if DEBUG && targetEnvironment(simulator)
            let env = ProcessInfo.processInfo.environment
            if env["SL_VALIDATE"] == "yes" {
                try! learning.checkOfflineStudy()
            }
            if let sheet = env["SL_CHECK_SHEET"] {
                switch sheet {
                case "spaces": page = .spaces
                case "options": page = .options
                case "library": page = .library
                default: break
                }
            } else if env["SL_CHECK_REMOTE_DEMO"] != nil {
                remote = true
            } else if let path = env["SL_CHECK_PATH"], let item = desk.data.tool(path), item.kind != .study {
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
                SLGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            if let old = layoutBeforeEdit {
                                desk.data.active.pins = old.pins.filter { desk.data.tool($0.id) != nil }
                                desk.data.active.primary = desk.data.tool(old.primary) == nil ? "new" : old.primary
                            }
                            finishEdit()
                        } label: {
                            Text("取消")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .padding(.horizontal, 15).frame(minHeight: 36)
                                .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                        Spacer()
                        Text("布置桌面")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(action: finishEdit) {
                            Text("完成")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .padding(.horizontal, 16).frame(minHeight: 36)
                                .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                        .accessibilityIdentifier("finish-edit")
                    }
                }
            } else {
                SLGlassTopBar(
                    spaceName: active.name,
                    stage: remoteClient.stage,
                    onSpaceTap: { page = .spaces },
                    onStudioTap: { studio = true },
                    onRemoteTap: {
                        if let item = desk.data.tool("remote") {
                            launch(item)
                        } else {
                            remote = true
                        }
                    },
                    onSettingsTap: { page = .options },
                    onRecentTap: { page = .recent },
                    onEditDesktopTap: beginEdit
                )
                .padding(.horizontal, -5)
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 21, weight: .medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(minHeight: 44).padding(.bottom, 14)
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let brandFrame = CGRect(
                x: 0,
                y: max(0, size.height - 64),
                width: min(size.width, 240),
                height: min(size.height, 64)
            )
            let brandOccluded = size.height < 80 || visiblePins.contains { pin in
                pin.frame(in: size).intersects(brandFrame)
            }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.4) { if !editing { beginEdit() } }
                    .gesture(DragGesture(minimumDistance: 30).onEnded { gesture in
                        let dx = gesture.translation.width
                        guard !editing, abs(dx) > abs(gesture.translation.height), abs(dx) > 52 else { return }
                        let list = visibleSpaces
                        guard let currentIdx = list.firstIndex(where: { $0.id == active.id }) else { return }
                        let next = currentIdx + (dx < 0 ? 1 : -1)
                        if list.indices.contains(next) { switchSpace(list[next].id) }
                    })
                if editing {
                    Canvas { context, rect in
                        for x in stride(from: 2.0, through: rect.width, by: 22) {
                            for y in stride(from: 2.0, through: rect.height, by: 22) {
                                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.4, height: 2.4)), with: .color(.primary.opacity(0.16)))
                            }
                        }
                    }.allowsHitTesting(false)
                }
                ForEach(visiblePins) { pin in
                    if let item = desk.data.tool(pin.id) {
                        pinView(item, pin: pin, in: size)
                    }
                }
            }
            .background(alignment: .bottomLeading) {
                if !editing && !brandOccluded {
                    SLHorizonBrandView(active: homeActive && page == nil, maxWidth: brandFrame.width)
                        .padding(.bottom, 8)
                        .allowsHitTesting(false)
                }
            }
            .id(active.id).transition(.opacity)
                .onChange(of: size, initial: true) { _, value in desk.canvasSize = value }
        }
    }

    private func pinView(_ item: Tool, pin: Pin, in size: CGSize) -> some View {
        let rect = pin.frame(in: size)
        let w = rect.width, h = rect.height
        return Group {
            if editing {
                EditingPinCard(
                    item: item,
                    pin: pin,
                    width: w,
                    height: h,
                    active: homeActive && page == nil,
                    reduce: reduce,
                    onDragStateChanged: { active in
                        if active { draggingPinID = pin.id }
                        else if draggingPinID == pin.id { draggingPinID = nil }
                    },
                    onDragEnded: { value in
                        guard let index = active.pins.firstIndex(where: { $0.id == pin.id }) else { return }
                        var moved = pin
                        moved.x = max(0, min(size.width - w, rect.minX + value.translation.width)) / size.width
                        moved.y = max(0, min(size.height - h, rect.minY + value.translation.height)) / size.height
                        guard desk.data.canPlace(moved, in: size) else { return }
                        desk.data.active.pins[index] = moved
                    },
                    onRemove: {
                        withAnimation(motion) { desk.data.active.pins.removeAll { $0.id == pin.id } }
                    },
                    onResize: {
                        if let i = active.pins.firstIndex(where: { $0.id == pin.id }) {
                            var next = pin
                            for _ in 0..<2 {
                                next.size = (next.size + 1) % 3
                                if desk.data.canPlace(next, in: size) {
                                    withAnimation(motion) { desk.data.active.pins[i] = next }
                                    return
                                }
                            }
                            desk.problem = "没有足够空位，请先移动组件。"
                        }
                    }
                )
            } else {
                let pinCorner: CGFloat = pin.size == 2 ? 26 : 25
                Button { launch(item) } label: {
                    PinFace(item: item, size: pin.size).frame(width: w, height: h).contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(nativeGlass: item.kind != .photo))
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: pinCorner, style: .continuous))
                .accessibilityLabel(item.name).accessibilityIdentifier("pin-" + item.id)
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
        .offset(x: rect.minX, y: rect.minY)
        .zIndex(editing && draggingPinID == pin.id ? 1 : 0)
    }

    private var primaryActionGradient: LinearGradient {
        let colors: [Color] = scheme == .dark
            ? [Color(red: 0.965, green: 0.961, blue: 0.941), Color(red: 0.906, green: 0.898, blue: 0.875)]
            : [Color(red: 0.102, green: 0.114, blue: 0.125), Color(red: 0.051, green: 0.059, blue: 0.067)]
        return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
    }

    private var primaryActionInk: Color {
        scheme == .dark
            ? Color(red: 0.075, green: 0.082, blue: 0.094)
            : Color(red: 0.980, green: 0.976, blue: 0.965)
    }

    private var footer: some View {
        SLGlassGroup(spacing: 12) {
            VStack(spacing: 10) {
                ZStack {
                    if editing {
                        Text("拖动摆放，右下角切换大小")
                            .font(.footnote.weight(.medium))
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .padding(.horizontal, 14).frame(minHeight: 36)
                            .slGlass(in: Capsule(), style: .homeThin)
                    } else {
                        HStack(spacing: 8) {
                            Button { studio = true } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "pawprint.fill")
                                    Text("SL 工作室").lineLimit(1).minimumScaleFactor(0.75)
                                }
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 36)
                                .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                            .accessibilityIdentifier("studio-entry")

                            if let item = visibleResumeTool {
                                Button { launch(item) } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: "arrow.uturn.forward")
                                        Text("继续 · " + item.name).lineLimit(1).minimumScaleFactor(0.75)
                                        Image(systemName: "chevron.right").font(.caption2.bold())
                                    }
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 15)
                                    .frame(minHeight: 36)
                                    .slGlass(in: Capsule(), style: .homeThin, interactive: true)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                                }.buttonStyle(SoftPress(fade: false, nativeGlass: true)).accessibilityIdentifier("resume")
                            }
                        }
                    }
                }
                .frame(minHeight: 44)
                HStack(spacing: 12) {
                    if !editing {
                        Button {
                            if visibleSpaces.contains(where: { $0.id == "make" }) { switchSpace("make") }
                            else { page = .spaces }
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 20, weight: .medium))
                                .frame(width: 54, height: 54)
                                .contentShape(Circle())
                                .slGlass(in: Circle(), style: .homeThin, interactive: true)
                        }
                        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                        .accessibilityLabel("创作")
                        .accessibilityIdentifier("quick-make")
                    }
                    Button {
                        if editing { page = .primary }
                        else { launch(main) }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: editing ? "slider.horizontal.3" : main.icon)
                            Text(editing ? "更换主按钮" : main.name).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .font(.headline).frame(maxWidth: .infinity).frame(height: 54)
                        .foregroundStyle(primaryActionInk)
                        .background(primaryActionGradient, in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    LinearGradient(
                                        stops: [
                                            .init(color: .white.opacity(0.14), location: 0.0),
                                            .init(color: .clear, location: 0.32)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.5
                                )
                        }
                        .shadow(color: .black.opacity(scheme == .dark ? 0.24 : 0.14), radius: 14, y: 5)
                    }.buttonStyle(SoftPress()).accessibilityIdentifier("main-action")
                    Button { page = editing ? .add : .library } label: {
                        Image(systemName: editing ? "plus" : "square.grid.2x2")
                            .font(.system(size: 19, weight: .medium)).frame(width: 54, height: 54)
                            .slGlass(in: Circle(), style: .homeThin, interactive: true)
                    }.buttonStyle(SoftPress(fade: false, nativeGlass: true)).accessibilityLabel(editing ? "添加到桌面" : "资料库").accessibilityIdentifier("library")
                    .contextMenu { Button("最近打开", systemImage: "clock.arrow.circlepath") { page = .recent } }
                }
            }.frame(maxWidth: .infinity).padding(.top, 10)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func ensureVisibleSpace() {
        guard !showStudyModules, desk.data.active.id == "learn",
              let fallback = visibleSpaces.first else { return }
        desk.data.current = fallback.id
    }
    private func switchSpace(_ id: String) {
        guard showStudyModules || id != "learn" else { return }
        withAnimation(motion) { desk.data.current = id }
    }
    private func beginEdit() {
        layoutBeforeEdit = active
        withAnimation(motion) { editing = true }
    }
    private func finishEdit() {
        draggingPinID = nil
        withAnimation(motion) { editing = false }
    }
    private func closePanel() {
        withAnimation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            page = nil
        }
    }
    private func afterPanel() {
        if pendingStudio {
            pendingStudio = false
            studio = true
            return
        }
        if let item = pending { pending = nil; launch(item); return }
        consumeDeferredRemoteLinkIfIdle()
    }
    private func afterStudioDismiss() {
        if pendingRemoteAfterStudio {
            pendingRemoteAfterStudio = false
            if let item = desk.data.tool("remote") { launch(item) }
            else { remote = true }
            return
        }
        consumeDeferredRemoteLinkIfIdle()
    }
    private func routeRemoteLink(_ parsed: (slot: String?, pullClipboard: Bool)) {
        deferredRemoteLink = parsed
        consumeDeferredRemoteLinkIfIdle()
    }

    private func consumeDeferredRemoteLinkIfIdle() {
        guard editor == nil, !panelEditingTool, study == nil, let link = deferredRemoteLink else { return }
        deferredRemoteLink = nil
        openRemoteDeepLink(link)
    }
    private func openRemoteDeepLink(_ parsed: (slot: String?, pullClipboard: Bool)) {
        remoteTargetSlot = parsed.slot
        remotePullClipboard = parsed.pullClipboard
        remoteLinkNonce &+= 1
        if remote { return }
        page = nil
        graph = false
        studio = false
        remote = true
    }
    private func launch(_ item: Tool) {
        guard isToolVisible(item) else { return }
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
        case .remote:
            desk.data.touch(item.id)
            remote = true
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
    var fade: Bool = true
    var nativeGlass: Bool = false
    @Environment(\.accessibilityReduceMotion) var reduce
    private var usesNativeInteractiveGlass: Bool {
        nativeGlass && SLGlassStyle.usesNativeLiquidGlass
    }
    func makeBody(configuration: Configuration) -> some View {
        let shouldScale = !reduce && !usesNativeInteractiveGlass
        configuration.label
            .scaleEffect(configuration.isPressed && shouldScale ? (fade ? 0.954 : 0.97) : 1)
            .opacity(fade && configuration.isPressed && !usesNativeInteractiveGlass ? 0.78 : 1)
            .animation(shouldScale ? .snappy(duration: 0.2) : nil, value: configuration.isPressed)
    }
}

private struct EditingPinCard: View {
    let item: Tool
    let pin: Pin
    let width: CGFloat
    let height: CGFloat
    @GestureState private var translation = CGSize.zero
    private var dragging: Bool { translation != .zero }
    let active: Bool
    let reduce: Bool
    let onDragStateChanged: (Bool) -> Void
    let onDragEnded: (DragGesture.Value) -> Void
    let onRemove: () -> Void
    let onResize: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @State private var jiggleOn = false

    private var shouldJiggle: Bool { active && scenePhase == .active && !reduce && !dragging }
    private var baseAngle: Double { pin.id.hashValue % 2 == 0 ? 1.25 : -1.25 }
    private var badgeFill: Color {
        let base = scheme == .dark
            ? Color(red: 0.173, green: 0.208, blue: 0.259) // #2C3542
            : Color(red: 0.925, green: 0.937, blue: 0.957) // #ECEFF4
        return reduceTransparency ? base : base.opacity(0.92)
    }
    private var badgeInk: Color {
        scheme == .dark ? .white : Color(red: 0.078, green: 0.094, blue: 0.122)
    }

    var body: some View {
        PinFace(item: item, size: pin.size)
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("move-" + item.id)
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .updating($translation) { value, offset, _ in offset = value.translation }
                    .onEnded(onDragEnded)
            )
            .rotationEffect(.degrees(shouldJiggle ? (jiggleOn ? baseAngle : -baseAngle) : 0))
            .overlay(alignment: .topLeading) {
                Button(action: onRemove) {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(badgeInk)
                        .frame(width: 26, height: 26)
                        .background(badgeFill, in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(fade: false))
                .offset(x: -18, y: -16)
                .accessibilityLabel("移除" + item.name)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: onResize) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(badgeInk)
                        .frame(width: 26, height: 26)
                        .background(badgeFill, in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(fade: false))
                .offset(x: 15, y: 14)
                .accessibilityLabel("调整大小")
            }
            .scaleEffect(dragging && !reduce ? 1.04 : 1)
            .offset(translation)
            .onAppear { syncJiggle() }
            .onDisappear {
                jiggleOn = false
                onDragStateChanged(false)
            }
            .onChange(of: dragging) { _, active in
                onDragStateChanged(active)
                syncJiggle()
            }
            .onChange(of: reduce) { _, _ in syncJiggle() }
            .onChange(of: scenePhase) { _, _ in syncJiggle() }
            .onChange(of: active) { _, _ in syncJiggle() }
    }

    private func syncJiggle() {
        if shouldJiggle {
            jiggleOn = false
            withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) {
                jiggleOn = true
            }
        } else {
            withAnimation(.default) {
                jiggleOn = false
            }
        }
    }
}

private struct SLStudioStageHostView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var client: RemoteClient
    let onConnectRemote: () -> Void

    @State private var selectedAgent: StudioAgentID = .muse
    @State private var statusHint = "轻点小动物、电脑、白板或咖啡机互动"

    private var pageBg: Color {
        scheme == .dark ? SLPalette.charcoal : SLPalette.paper
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = geo.size.width > geo.size.height
            ZStack {
                if landscape { stage(landscape: true).ignoresSafeArea() }
                VStack(spacing: 12) {
                    controls(landscape: landscape)
                    Spacer(minLength: 0)
                    if !landscape {
                        stage(landscape: false)
                        Spacer(minLength: 0)
                    }
                    partners
                    if !landscape {
                        Text(statusHint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .background(pageBg.ignoresSafeArea())
    }

    private func controls(landscape: Bool) -> some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Label("返回", systemImage: "chevron.left")
                    .font(.body.weight(.medium))
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPress())

            Spacer()

            Text("SL 工作室")
                .font(.headline)
                .lineLimit(1)

            Spacer()

            Button {
                SLOrientationLocker.request(landscape: !landscape) { statusHint = $0 }
            } label: {
                Image(systemName: landscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPress())
            .accessibilityLabel(landscape ? "切换竖屏" : "切换横屏")
            .accessibilityIdentifier("studio-orientation-toggle")

            Button(action: onConnectRemote) {
                Label("连接电脑", systemImage: "display")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPress())
            .accessibilityIdentifier("studio-connect-remote")
        }
        .padding(.horizontal, 16)
        .background(pageBg.opacity(landscape ? 0.9 : 0), in: Capsule())
        .padding(.horizontal, 8)
    }

    private func stage(landscape: Bool) -> some View {
        SLStudioStageView(
            selectedAgent: $selectedAgent,
            agentStates: client.studioStatus == nil ? client.studioDemoAgentStates : client.agentStates,
            showDemo: !landscape && client.studioStatus == nil,
            fillsContainer: landscape,
            allowsZoom: !landscape
        ) { target in
            switch target {
            case .agent(let id):
                selectedAgent = id
                statusHint = "\(id.title) 已就位"
            case .computer(let id):
                selectedAgent = id
                statusHint = "正在查看 \(id.title) 工位"
            case .whiteboard:
                statusHint = "白板 · 连接电脑可同步 Muse 任务看板"
            case .coffeeMachine:
                statusHint = "全员咖啡回血完成"
            case .beanbag:
                statusHint = "懒人沙发 · 豆包的休息区"
            }
        }
    }

    private var partners: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StudioAgentID.allCases) { agent in
                    let active = selectedAgent == agent
                    Button {
                        selectedAgent = agent
                        statusHint = "已选中 \(agent.title)"
                    } label: {
                        Text(agent.title)
                            .font(.subheadline.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? Color(uiColor: .systemBackground) : .primary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(
                                active ? Color.primary : SLPalette.cardFill(for: scheme),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().strokeBorder(SLPalette.cardStroke(for: scheme), lineWidth: active ? 0 : 0.5)
                            )
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SoftPress())
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
