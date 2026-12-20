import SwiftUI

enum Kind: String, Codable {
    case study, compose, memo, link, shortcut, clock, countdown, counter, space, photo
}

enum LibraryFolder: String, CaseIterable {
    case personal = "个人与创作"
    case study = "学习"
    case spaces = "空间"

    var icon: String {
        switch self {
        case .personal: return "scribble.variable"
        case .study: return "book"
        case .spaces: return "square.grid.2x2"
        }
    }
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

    var folder: LibraryFolder? {
        if id == Self.remoteDesktopID || kind == .compose { return nil }
        if kind == .space { return .spaces }
        if kind == .study && id != "/ai-tools" { return .study }
        return .personal
    }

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

    func canPlace(_ pin: Pin, in area: CGSize) -> Bool {
        let frame = pin.frame(in: area)
        guard frame.width >= 44, frame.height >= (pin.size == 2 ? 124 : 52) else { return false }
        let margin = frame.insetBy(dx: -4, dy: -4)
        return !pins.contains { $0.id != pin.id && margin.intersects($0.frame(in: area)) }
    }
}

struct Library: Codable {
    var spaces: [Space] = [
        Space(id: "personal", name: "日常", icon: "sun.horizon", pins: [
            Pin(id: "learn", x: 0, y: 0), Pin(id: "make", x: 0.54, y: 0),
            Pin(id: Tool.remoteDesktopID, x: 0, y: 0.16)
        ]),
        Space(id: "learn", name: "学习", icon: "book", primary: "/practice", pins: [
            Pin(id: "/flashcards", x: 0, y: 0), Pin(id: "/mock-exam", x: 0.54, y: 0),
            Pin(id: "/history", x: 0, y: 0.16), Pin(id: "/wrong-book", x: 0.54, y: 0.16)
        ]),
        Space(id: "make", name: "创作", icon: "scribble.variable", pins: [
            Pin(id: "/ai-tools", x: 0, y: 0)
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
    func tool(_ id: String) -> Tool? {
        items.first { $0.id == id } ?? Tool.builtins.first { $0.id == id } ?? spaces.first { $0.id == id }?.link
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

    mutating func addPin(_ item: Tool, in area: CGSize) -> Bool {
        guard area.width.isFinite, area.height.isFinite, area.width >= 96, area.height >= 52,
              item.id != current, !active.pins.contains(where: { $0.id == item.id }) else { return false }
        let wide = [Kind.memo, .photo, .clock, .countdown].contains(item.kind)
        for row in 0...5 {
            let y = Double(row) * 0.16
            guard y * area.height + (wide ? 124 : 52) <= area.height else { break }
            for column in (wide ? [0.0] : [0.0, 0.54]) {
                let pin = Pin(id: item.id, x: column, y: y, size: wide ? 2 : 1)
                guard active.canPlace(pin, in: area) else { continue }
                active.pins.append(pin)
                return true
            }
        }
        return false
    }

    static func restored(from bytes: Data) throws -> Library {
        var library = try JSONDecoder().decode(Library.self, from: bytes)
        // Built-in tools are stored as IDs in pins, recents and primary actions.
        library.remove("graph")
        return library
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
                data = try Library.restored(from: Data(contentsOf: Self.file))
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
