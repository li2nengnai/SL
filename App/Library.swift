import SwiftUI

enum Kind: String, Codable {
    case study, compose, memo, link, shortcut, clock, countdown, counter, space, graph, photo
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
    static let remoteDesktopID = "remote-desktop"
    static let remoteDesktop = Tool(id: remoteDesktopID, name: "远程电脑", icon: "display", kind: .link)
    static let builtins: [Tool] = [
        Tool(id: "new", name: "随手记", icon: "square.and.pencil", kind: .compose),
        Tool(id: "graph", name: "函数实验室", icon: "waveform.path.ecg", kind: .graph),
        remoteDesktop,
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

    var url: URL? {
        if id == Self.remoteDesktopID {
            guard let pair = try? SLBridgeLocalStore().load().pair.checked() else { return nil }
            return URL(string: "http://\(pair.host):18755/")
        }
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

    func frame(in area: CGSize) -> CGRect {
        let w = min(area.width, size == 0 ? 52 : size == 1 ? area.width * 0.46 : area.width * 0.92)
        let h = min(area.height, size == 2 ? 124.0 : 52.0)
        return CGRect(x: min(x * area.width, area.width - w),
                      y: min(y * area.height, area.height - h), width: w, height: h)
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
    var spaces: [Space] = [
        Space(id: "personal", name: "日常", icon: "sun.horizon", pins: [
            Pin(id: "learn", x: 0, y: 0), Pin(id: "make", x: 0.54, y: 0)
        ]),
        Space(id: "learn", name: "学习", icon: "book", primary: "/practice", pins: [
            Pin(id: "/flashcards", x: 0, y: 0), Pin(id: "/mock-exam", x: 0.54, y: 0),
            Pin(id: "/history", x: 0, y: 0.16), Pin(id: "/wrong-book", x: 0.54, y: 0.16)
        ]),
        Space(id: "make", name: "创作", icon: "scribble.variable", pins: [
            Pin(id: "graph", x: 0, y: 0), Pin(id: "/ai-tools", x: 0.54, y: 0)
        ])
    ]
    var current = "personal"
    var items = [Tool]()
    var motion = true
    var speed = 1.0
    var appearance = 0
    var spaceIndex: Int { spaces.firstIndex { $0.id == current } ?? 0 }
    var active: Space {
        get { spaces[spaceIndex] }
        set { spaces[spaceIndex] = newValue }
    }
    var catalog: [Tool] { items + Tool.builtins + spaces.map(\.link) }
    func tool(_ id: String) -> Tool? { catalog.first { $0.id == id } }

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

    mutating func addPin(_ item: Tool) {
        var pins = active.pins
        guard !pins.contains(where: { $0.id == item.id }), item.id != current else { return }
        let wide = [.memo,.photo,.clock,.countdown].contains(item.kind)
        let size = wide ? 2 : 1
        for row in 0...5 {
            for col in (wide ? [0.0] : [0.0, 0.54]) {
                let y = Double(row) * 0.16
                if pins.contains(where: { abs($0.y - y) < ($0.size == 2 || wide ? 0.28 : 0.14) &&
                    (wide || $0.size == 2 || abs($0.x - col) < 0.46) }) { continue }
                pins.append(Pin(id: item.id, x: col, y: y, size: size))
                active.pins = pins
                return
            }
        }
        active.pins.append(Pin(id: item.id, x: 0.25, y: 0.45, size: size))
    }

    /// This particular tool never falls back to the overlapping legacy position.
    func remotePinInFreeCell(in area: CGSize) -> Pin? {
        guard area.width.isFinite, area.height.isFinite, area.width >= 96, area.height >= 52,
              !active.pins.contains(where: { $0.id == Tool.remoteDesktopID }) else { return nil }
        let occupied = active.pins.map { $0.frame(in: area) }
        for row in 0...5 {
            for column in [0.0, 0.54] {
                let y = Double(row) * 0.16
                guard y * area.height + 52 <= area.height else { continue }
                let candidate = Pin(id: Tool.remoteDesktopID, x: column, y: y)
                let margin = candidate.frame(in: area).insetBy(dx: -4, dy: -4)
                if !occupied.contains(where: { margin.intersects($0) }) { return candidate }
            }
        }
        return nil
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
    static let directory: URL = {
        let support = URL.applicationSupportDirectory
        #if DEBUG && targetEnvironment(simulator)
        if let input = ProcessInfo.processInfo.environment["SL_EXPERIENCE_UI_FIXTURE"],
           let id = UUID(uuidString: input) {
            return support.appending(path: "SL-ExperienceUITests", directoryHint: .isDirectory)
                .appending(path: id.uuidString, directoryHint: .isDirectory)
        }
        #endif
        return support.appending(path: "SL", directoryHint: .isDirectory)
    }()
    static let file = directory.appending(path: "Spaces.json")
    static func photo(_ id: String) -> URL { directory.appending(path: id + ".jpg") }

    init() {
        do {
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: Self.file.path) {
                data = try JSONDecoder().decode(Library.self, from: Data(contentsOf: Self.file))
            } else { data = Library() }
        } catch {
            data = Library()
            problem = "无法读取空间。原文件将保留，新的布置暂时不能保存。"
            readOnly = true
        }
    }
    private var readOnly = false
    private func persist() {
        guard !readOnly else { return }
        do { try JSONEncoder().encode(data).write(to: Self.file, options: .atomic) }
        catch { problem = "空间保存失败，请检查设备存储空间。" }
    }
}
