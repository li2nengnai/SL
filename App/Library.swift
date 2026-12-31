import SwiftUI

enum Kind: String, Codable {
    case study, compose, memo, link, shortcut, clock, countdown, counter, space, graph, photo, remote
}

struct Tool: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name: String
    var icon: String
    var kind: Kind
    var value = ""
    var date = Date()

    static func study(_ path: String, _ title: String, _ glyph: String) -> Tool {
        Tool(id: path, name: title, icon: glyph, kind: .study, value: path)
    }
    static let builtins: [Tool] = [
        Tool(id: "new", name: "随手记", icon: "square.and.pencil", kind: .compose),
        Tool(id: "graph", name: "函数实验室", icon: "waveform.path.ecg", kind: .graph),
        Tool(id: "remote", name: "远程电脑", icon: "display", kind: .remote),
        .study("/practice", "刷题", "pencil.line"),
        .study("/flashcards", "背卡", "rectangle.stack"),
        .study("/mock-exam", "模考", "timer"),
        .study("/history", "学习记录", "clock.arrow.circlepath"),
        .study("/wrong-book", "错题本", "book.closed"),
        .study("/knowledge", "知识库", "point.3.connected.trianglepath.dotted"),
        .study("/plan", "计划与专注", "target"),
        .study("/it-lab", "信息演练", "desktopcomputer"),
        .study("/ai-tools", "AI 工坊", "sparkles"),
        .study("/import-export", "导入与导出", "tray.and.arrow.down"),
        .study("/policy", "院校参考", "graduationcap"),
        .study("/", "学习总览", "globe.asia.australia"),
        .study("/settings", "学习偏好", "gearshape"),
    ]

    func isVisible(showStudyModules: Bool = true, showMathLab: Bool = true) -> Bool {
        if kind == .study || (kind == .space && id == "learn") { return showStudyModules }
        if kind == .graph { return showMathLab }
        return true
    }

    var url: URL? {
        if kind == .shortcut {
            var parts = URLComponents(string: "shortcuts://run-shortcut")
            parts?.queryItems = [URLQueryItem(name: "name", value: value)]
            return parts?.url
        }
        guard let result = URL(string: value), let scheme = result.scheme?.lowercased(),
              ["https", "http"].contains(scheme), result.host != nil else { return nil }
        return result
    }
}

struct Pin: Codable, Identifiable, Equatable {
    var id: String
    var x: Double
    var y: Double
    var size = 1

    func frame(in canvas: CGSize) -> CGRect {
        let width = min(canvas.width, size == 0 ? 52 : canvas.width * (size == 1 ? 0.46 : 0.92))
        let height = min(canvas.height, size == 2 ? 124 : 52)
        return CGRect(x: min(x * canvas.width, canvas.width - width),
                      y: min(y * canvas.height, canvas.height - height), width: width, height: height)
    }
}

struct Space: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var name: String
    var icon = "circle.grid.2x2"
    var primary = "new"
    var customPrimary: Bool? = nil
    var pins = [Pin]()
    var recent = [String]()
    var resume = true

    var link: Tool { Tool(id: id, name: name, icon: icon, kind: .space, value: id) }

    static func defaultPrimaryID(for spaceID: String) -> String {
        spaceID == "learn" ? "/practice" : "new"
    }

    var hasExplicitPrimary: Bool {
        if let customPrimary { return customPrimary }
        return primary != Self.defaultPrimaryID(for: id)
    }

    mutating func setExplicitPrimary(_ toolID: String) {
        primary = toolID
        customPrimary = true
    }

    mutating func resetPrimaryToDefault() {
        primary = Self.defaultPrimaryID(for: id)
        customPrimary = nil
    }
}

struct Library: Codable {
    static let currentLayoutVersion = 2
    var spaces: [Space] = [
        Space(id: "personal", name: "日常", icon: "sun.horizon", pins: [
            Pin(id: "make", x: 0.54, y: 0)
        ]),
        Space(id: "learn", name: "专升本", icon: "book", primary: "/practice", pins: [
            Pin(id: "/flashcards", x: 0, y: 0), Pin(id: "/mock-exam", x: 0.54, y: 0),
            Pin(id: "/history", x: 0, y: 0.16), Pin(id: "/wrong-book", x: 0.54, y: 0.16)
        ]),
        Space(id: "make", name: "创作", icon: "scribble.variable", pins: [
            Pin(id: "/ai-tools", x: 0.54, y: 0)
        ])
    ]
    var current = "personal"
    var items = [Tool]()
    var motion = true
    var speed = 1.0
    var appearance = 0
    var layoutVersion: Int? = Library.currentLayoutVersion
    var spaceIndex: Int { spaces.firstIndex { $0.id == current } ?? 0 }
    var active: Space {
        get { spaces[spaceIndex] }
        set { spaces[spaceIndex] = newValue }
    }
    private var allTools: [Tool] { items + Tool.builtins + spaces.map(\.link) }
    func tool(_ id: String) -> Tool? { allTools.first { $0.id == id } }

    func catalog(showStudyModules: Bool = true, showMathLab: Bool = true) -> [Tool] {
        allTools.filter { $0.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab) }
    }

    func visibleSpaces(showStudyModules: Bool = true) -> [Space] {
        spaces.filter { showStudyModules || $0.id != "learn" }
    }

    @discardableResult
    mutating func migrateLegacyDesktopIfNeeded() -> Bool {
        guard (layoutVersion ?? 1) < Self.currentLayoutVersion else { return false }
        if let personalIndex = spaces.firstIndex(where: { $0.id == "personal" }) {
            spaces[personalIndex].pins.removeAll { pin in
                pin.id == "learn" && pin.x == 0 && pin.y == 0 && pin.size == 1
            }
        }
        if let learnIndex = spaces.firstIndex(where: { $0.id == "learn" }),
           spaces[learnIndex].name == "学习" {
            spaces[learnIndex].name = "专升本"
        }
        layoutVersion = Self.currentLayoutVersion
        return true
    }

    mutating func touch(_ id: String) {
        guard active.recent.first != id else { return }
        let ordered = [id] + active.recent.filter { $0 != id }
        active.recent = Array(ordered.prefix(24))
    }

    mutating func save(_ item: Tool) {
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
        } else {
            items.insert(item, at: 0)
        }
    }

    func canPlace(_ pin: Pin, in canvas: CGSize) -> Bool {
        let rect = pin.frame(in: canvas)
        return !active.pins.contains {
            $0.id != pin.id && tool($0.id) != nil && rect.intersects($0.frame(in: canvas))
        }
    }

    mutating func addPin(_ item: Tool, in canvas: CGSize) -> Bool {
        guard item.id != current, !active.pins.contains(where: { $0.id == item.id }) else { return false }
        let wide = [.memo,.photo,.clock,.countdown].contains(item.kind)
        for row in 0...5 {
            for col in (wide ? [0.0] : [0.0, 0.54]) {
                let pin = Pin(id: item.id, x: col, y: Double(row) * 0.16, size: wide ? 2 : 1)
                if canPlace(pin, in: canvas) {
                    active.pins.append(pin)
                    return true
                }
            }
        }
        return false
    }

    mutating func remove(_ id: String) {
        if spaces.count > 1 { spaces.removeAll { $0.id == id } }
        items.removeAll { $0.id == id }
        if current == id { current = spaces[0].id }
        for i in spaces.indices {
            spaces[i].pins.removeAll { $0.id == id }
            spaces[i].recent.removeAll { $0 == id }
            if spaces[i].primary == id { spaces[i].resetPrimaryToDefault() }
        }
    }
}

enum SLCoreActionTarget: Equatable, Identifiable {
    case tool(Tool)
    case studio

    var id: String {
        switch self {
        case .tool(let item): return "tool:" + item.id
        case .studio: return "studio"
        }
    }
}

struct SLCoreActionSpec: Equatable, Identifiable {
    let id: String
    let title: String
    let icon: String
    let target: SLCoreActionTarget
}

struct SLResolvedMainAction: Equatable {
    enum Source: Equatable {
        case explicitPrimary
        case unfinishedResume
        case spaceDefault
        case fallback
    }

    let title: String
    let icon: String
    let targetTool: Tool
    let source: Source
}

@MainActor
enum SLMainActionResolver {
    static let fallbackCompose = Tool(id: "new", name: "随手记", icon: "square.and.pencil", kind: .compose)
    static let makeDefaultCompose = Tool(id: "new", name: "新建草稿", icon: "square.and.pencil", kind: .compose)

    static func resolve(
        space: Space,
        library: Library,
        learning: Learning,
        remoteStage: RemoteStage = .disconnected,
        now: Date = .now,
        showStudyModules: Bool = true,
        showMathLab: Bool = true
    ) -> SLResolvedMainAction {
        func visibleNonSpace(_ tool: Tool?) -> Tool? {
            guard let tool, tool.kind != .space,
                  tool.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab) else {
                return nil
            }
            return tool
        }

        // ① 用户明确设置的有效 primary 工具
        if space.hasExplicitPrimary, let explicit = visibleNonSpace(library.tool(space.primary)) {
            return SLResolvedMainAction(
                title: explicit.name,
                icon: explicit.icon,
                targetTool: explicit,
                source: .explicitPrimary
            )
        }

        // ② 开启 resume 且存在真实未完成上下文的可恢复任务（严禁把历史访问 lastTask 伪造为“继续”）
        if space.resume,
           let resumed = resolveUnfinishedResume(
               space: space,
               library: library,
               learning: learning,
               remoteStage: remoteStage,
               now: now,
               showStudyModules: showStudyModules,
               showMathLab: showMathLab
           ) {
            return resumed
        }

        // ③ 当前空间默认动作
        switch space.id {
        case "personal":
            let base = visibleNonSpace(library.tool("new")) ?? fallbackCompose
            return SLResolvedMainAction(
                title: "随手记",
                icon: "square.and.pencil",
                targetTool: base,
                source: .spaceDefault
            )
        case "learn":
            if let practice = visibleNonSpace(library.tool("/practice")) {
                return SLResolvedMainAction(
                    title: "刷题",
                    icon: practice.icon,
                    targetTool: practice,
                    source: .spaceDefault
                )
            }
        case "make":
            return SLResolvedMainAction(
                title: "新建草稿",
                icon: "square.and.pencil",
                targetTool: makeDefaultCompose,
                source: .spaceDefault
            )
        default:
            if let configured = visibleNonSpace(library.tool(space.primary)) {
                return SLResolvedMainAction(
                    title: configured.name,
                    icon: configured.icon,
                    targetTool: configured,
                    source: .spaceDefault
                )
            }
        }

        // ④ 失效兜底回退至 随手记
        let fallback = visibleNonSpace(library.tool("new")) ?? fallbackCompose
        return SLResolvedMainAction(
            title: "随手记",
            icon: "square.and.pencil",
            targetTool: fallback,
            source: .fallback
        )
    }

    private static func resolveUnfinishedResume(
        space: Space,
        library: Library,
        learning: Learning,
        remoteStage: RemoteStage,
        now: Date,
        showStudyModules: Bool,
        showMathLab: Bool
    ) -> SLResolvedMainAction? {
        func visibleTool(_ id: String) -> Tool? {
            guard let item = library.tool(id), item.kind != .space,
                  item.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab) else {
                return nil
            }
            return item
        }

        let hasActiveExam: Bool = {
            guard let paper = learning.progress.exam else { return false }
            return paper.submitted == nil
        }()

        let hasActiveFocus: Bool = {
            guard let end = learning.progress.focusEnd else { return false }
            return end > now
        }()

        let hasActivePracticeDraft = hasUnfinishedPracticeDraft(learning)

        if space.id == "learn" {
            if hasActiveExam, let examTool = visibleTool("/mock-exam") {
                return SLResolvedMainAction(title: "继续模考", icon: examTool.icon, targetTool: examTool, source: .unfinishedResume)
            }
            if hasActiveFocus, let planTool = visibleTool("/plan") {
                return SLResolvedMainAction(title: "继续专注", icon: planTool.icon, targetTool: planTool, source: .unfinishedResume)
            }
            if hasActivePracticeDraft, let practiceTool = visibleTool("/practice") {
                return SLResolvedMainAction(title: "继续刷题", icon: practiceTool.icon, targetTool: practiceTool, source: .unfinishedResume)
            }
            return nil
        }

        guard let latestID = space.recent.first else { return nil }
        switch latestID {
        case "/mock-exam" where hasActiveExam:
            guard let examTool = visibleTool("/mock-exam") else { return nil }
            return SLResolvedMainAction(title: "继续模考", icon: examTool.icon, targetTool: examTool, source: .unfinishedResume)
        case "/plan" where hasActiveFocus:
            guard let planTool = visibleTool("/plan") else { return nil }
            return SLResolvedMainAction(title: "继续专注", icon: planTool.icon, targetTool: planTool, source: .unfinishedResume)
        case "/practice" where hasActivePracticeDraft:
            guard let practiceTool = visibleTool("/practice") else { return nil }
            return SLResolvedMainAction(title: "继续刷题", icon: practiceTool.icon, targetTool: practiceTool, source: .unfinishedResume)
        case "remote" where isLiveRemoteSession(remoteStage):
            guard let remoteTool = visibleTool("remote") else { return nil }
            return SLResolvedMainAction(title: "继续远程电脑", icon: remoteTool.icon, targetTool: remoteTool, source: .unfinishedResume)
        default:
            return nil
        }
    }

    static func hasUnfinishedPracticeDraft(_ learning: Learning) -> Bool {
        let subject = learning.progress.subject
        let pool = learning.questions.filter { $0.subject == subject }
        guard !pool.isEmpty else { return false }
        let idx = min(pool.count - 1, max(0, learning.progress.positions[subject] ?? 0))
        let currentQuestion = pool[idx]
        guard let draft = learning.progress.drafts[currentQuestion.id], draft.answered else { return false }
        return learning.progress.practice.first?.question != currentQuestion.id
    }

    private static func isLiveRemoteSession(_ stage: RemoteStage) -> Bool {
        switch stage {
        case .hostStatus, .viewOnly, .requestingControl, .controllable:
            return true
        default:
            return false
        }
    }

    static func coreActions(
        for space: Space,
        library: Library,
        learning: Learning,
        remoteStage: RemoteStage = .disconnected,
        showStudyModules: Bool = true,
        showMathLab: Bool = true
    ) -> [SLCoreActionSpec] {
        var actions: [SLCoreActionSpec] = []
        var seen = Set<String>()

        func appendTool(_ id: String, customTitle: String? = nil, customIcon: String? = nil, overrideTool: Tool? = nil) {
            guard actions.count < 4 else { return }
            let item = overrideTool ?? library.tool(id)
            guard let item, item.kind != .space,
                  item.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab) else {
                return
            }
            let key = "tool:" + item.id
            guard seen.insert(key).inserted else { return }
            actions.append(
                SLCoreActionSpec(
                    id: key,
                    title: customTitle ?? item.name,
                    icon: customIcon ?? item.icon,
                    target: .tool(item)
                )
            )
        }

        func appendStudio() {
            guard actions.count < 4, seen.insert("studio").inserted else { return }
            actions.append(
                SLCoreActionSpec(
                    id: "studio",
                    title: "SL 工作室",
                    icon: "pawprint.fill",
                    target: .studio
                )
            )
        }

        let resolved = resolve(
            space: space,
            library: library,
            learning: learning,
            remoteStage: remoteStage,
            showStudyModules: showStudyModules,
            showMathLab: showMathLab
        )
        appendTool(
            resolved.targetTool.id,
            customTitle: resolved.title,
            customIcon: resolved.icon,
            overrideTool: resolved.targetTool
        )

        if space.id == "learn" {
            for route in ["/practice", "/flashcards", "/mock-exam", "/wrong-book", "/knowledge", "graph"] {
                appendTool(route)
            }
        } else {
            for pin in space.pins.prefix(3) {
                appendTool(pin.id)
            }
            switch space.id {
            case "personal":
                appendTool("remote")
                appendStudio()
                appendTool("graph")
                appendTool("/practice")
            case "make":
                appendTool("/ai-tools")
                appendStudio()
                appendTool("remote")
                appendTool("graph")
            default:
                for recentID in space.recent.prefix(3) {
                    appendTool(recentID)
                }
                appendTool("new")
                appendTool("remote")
                appendStudio()
                appendTool("graph")
            }
        }

        return actions
    }
}

@MainActor final class Desk: ObservableObject {
    @Published var data: Library { didSet { persist() } }
    @Published var problem: String?
    var canvasSize = CGSize.zero

    func addPin(_ item: Tool) {
        if !data.addPin(item, in: canvasSize) {
            problem = "桌面没有足够空位，内容已保留在资料库。"
        }
    }

    static let directory = URL.applicationSupportDirectory.appending(path: "SL", directoryHint: .isDirectory)
    static let file = directory.appending(path: "Spaces.json")
    static func photo(_ id: String) -> URL { directory.appending(path: id + ".jpg") }

    init() {
        var migrated = false
        do {
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: Self.file.path) {
                var loaded = try JSONDecoder().decode(Library.self, from: Data(contentsOf: Self.file))
                migrated = loaded.migrateLegacyDesktopIfNeeded()
                data = loaded
            } else { data = Library() }
        } catch {
            data = Library()
            problem = "无法读取空间。原文件将保留，新的布置暂时不能保存。"
            readOnly = true
        }
        if migrated { persist() }
    }
    private var readOnly = false
    private func persist() {
        guard !readOnly else { return }
        do { try JSONEncoder().encode(data).write(to: Self.file, options: .atomic) }
        catch { problem = "空间保存失败，请检查设备存储空间。" }
    }
}
