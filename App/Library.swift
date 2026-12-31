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
    var pins = [Pin]()
    var recent = [String]()
    var resume = true

    var link: Tool { Tool(id: id, name: name, icon: icon, kind: .space, value: id) }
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
            if spaces[i].primary == id { spaces[i].primary = "new" }
        }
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
