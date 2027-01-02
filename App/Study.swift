import SwiftUI
import WebKit

struct SLStudyScope {
    var subject = 0 {
        didSet {
            if expandedSubject != nil { expandedSubject = subject > 0 ? subject : nil }
        }
    }
    var kind = 0
    var expandedSubject: Int?
    var gallerySource: String?

    func zoomSource(for route: String, path: [String], module: String?) -> String? {
        if route == SLStudyHall.subjectsRoute { return module }
        return path.contains(SLStudyHall.subjectsRoute) ? gallerySource : nil
    }

    static func pocket(_ subject: Int) -> String { "pocket-\(subject)" }
}

enum SLStudyMotion {
    static let settle = Animation.spring(response: 0.34, dampingFraction: 0.88)
}

extension View {
    func slStudyDepth(covered: Bool) -> some View {
        modifier(SLStudyDepth(covered: covered))
    }
}

private struct SLStudyDepth: ViewModifier {
    let covered: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay { Color.black.opacity(covered ? 0.24 : 0).ignoresSafeArea().allowsHitTesting(false) }
            .scaleEffect(covered && !reduceMotion ? 0.96 : 1)
            .animation(reduceMotion ? nil : SLStudyMotion.settle, value: covered)
    }
}

struct StudyView: View {
    @EnvironmentObject private var learning: Learning
    @Environment(\.dismiss) private var dismiss
    let start: String

    @Namespace private var archiveZoomNamespace
    @State private var path: [String] = []
    @State private var hallCache = SLStudyHallCache()
    @State private var hallFocusedIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    @State private var hallScope = SLStudyScope()

    var body: some View {
        NavigationStack(path: $path) {
            StudyPage(
                route: start,
                onNavigate: { route in
                    path.append(route)
                },
                hallCache: hallCache,
                hallFocusedIndex: $hallFocusedIndex,
                hallScope: $hallScope,
                zoomNamespace: archiveZoomNamespace,
                isHallActive: path.isEmpty
            )
            .toolbar(start == "/" ? .hidden : .visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Label("返回空间", systemImage: "chevron.down") }
                        .accessibilityIdentifier("close-study")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(Tool.builtins.filter { $0.kind == .study && $0.id != start }) { item in
                            NavigationLink(value: item.id) { Label(item.name, systemImage: item.icon) }
                        }
                        NavigationLink(value: "/math") {
                            Label("函数实验室", systemImage: "waveform.path.ecg")
                        }
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .accessibilityLabel("学习工具")
                    .accessibilityIdentifier("study-more")
                }
            }
            .navigationDestination(for: String.self) { route in
                StudyPage(
                    route: route,
                    onNavigate: { next in
                        path.append(next)
                    },
                    hallCache: hallCache,
                    hallFocusedIndex: $hallFocusedIndex,
                    hallScope: $hallScope,
                    zoomNamespace: archiveZoomNamespace,
                    isHallActive: path.last == route
                )
                .toolbar(route == "/" ? .hidden : .visible, for: .navigationBar)
                .modifier(
                    SLStudyZoomDestinationModifier(
                        source: hallScope.zoomSource(for: route, path: path, module: hallCache.current?.items[hallFocusedIndex].route),
                        namespace: archiveZoomNamespace
                    )
                )
            }
        }
        .alert("学习记录", isPresented: Binding(get: { learning.storageError != nil }, set: { if !$0 { learning.storageError = nil } })) {
            Button("好") {}
        } message: { Text(learning.storageError ?? "") }
    }
}

struct SLStudyZoomDestinationModifier: ViewModifier {
    let source: String?
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), !reduceMotion, let source {
            content.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else {
            content
        }
    }
}

struct StudyPage: View {
    let route: String
    let onNavigate: (String) -> Void
    let hallCache: SLStudyHallCache
    @Binding var hallFocusedIndex: Int
    @Binding var hallScope: SLStudyScope
    @State private var labSubject = 0
    @State private var expandedLabSubject: Int?
    let zoomNamespace: Namespace.ID
    var isHallActive = true
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var learning: Learning

    private var title: String {
        switch route {
        case "/": return "学习模块"
        case SLStudyHall.subjectsRoute: return "学科档案"
        case "/knowledge/notes", "/knowledge/topics": return "知识库"
        case "/knowledge/map": return "知识图谱"
        case "/math", "graph": return "函数实验室"
        case "/index": return "全部学习工具"
        default: return desk.data.tool(route)?.name ?? "学习"
        }
    }

    var body: some View {
        Group {
            switch route {
            case SLStudyHall.subjectsRoute:
                let snapshot = hallCache.snapshot(from: learning, active: isHallActive)
                let item = snapshot.items[hallFocusedIndex]
                SLHallPocketGallery(
                    snapshot: snapshot,
                    focusedItem: item,
                    subject: item.fixedSubjectID == nil ? $hallScope.subject : $labSubject,
                    kind: $hallScope.kind,
                    expanded: item.fixedSubjectID == nil ? $hallScope.expandedSubject : $expandedLabSubject,
                    zoomNamespace: zoomNamespace,
                    onOpenSubjectModule: { route, sid, source in
                        hallScope.gallerySource = source
                        applySubjectScope(route: route, subjectID: sid)
                        onNavigate(route)
                    }
                )
                .slStudyDepth(covered: !isHallActive)
            case "/practice":
                Practice()
                    .onChange(of: learning.progress.subject) { _, value in hallScope.subject = value }
            case "/flashcards":
                ReviewCards()
                    .onChange(of: learning.progress.cardSubject) { _, value in hallScope.subject = max(0, value) }
            case "/mock-exam": Exams(subject: $hallScope.subject)
            case "/history": History()
            case "/wrong-book": Mistakes(subjectFilter: $hallScope.subject)
            case "/knowledge": Knowledge(initialTab: 0, scope: $hallScope)
            case "/knowledge/notes", "/knowledge/topics":
                Knowledge(initialTab: route == "/knowledge/topics" ? 1 : 0,
                          scope: $hallScope, showsList: true)
            case "/knowledge/map": Knowledge(initialTab: 2, scope: $hallScope)
            case "/plan": Focus()
            case "/policy": Schools()
            case "/it-lab": BinaryLab()
            case "/ai-tools": PromptLab()
            case "/import-export": Backup()
            case "/settings": StudySettings()
            case "/math", "graph": GraphLab(embedded: true)
            case "/index": StudyIndex()
            default:
                SLStudyHall(
                    snapshot: hallCache.snapshot(from: learning, active: isHallActive),
                    focusedIndex: $hallFocusedIndex,
                    onNavigate: onNavigate,
                    zoomNamespace: zoomNamespace,
                    isRenderingActive: isHallActive
                )
                .slStudyDepth(covered: !isHallActive)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .slStudyBackdrop(.studioPaper)
        .onAppear {
            let canonicalRoute = route.hasPrefix("/knowledge/") ? "/knowledge" : route
            let targetID = canonicalRoute == "/math" ? "graph" : canonicalRoute
            if desk.data.active.recent.first != targetID, desk.data.tool(targetID) != nil {
                desk.data.touch(targetID)
            }
            if ["/practice", "/flashcards", "/mock-exam", "/knowledge"].contains(canonicalRoute) && learning.progress.lastTask != canonicalRoute {
                learning.progress.lastTask = canonicalRoute
            }
        }
    }

    private func applySubjectScope(route: String, subjectID: Int) {
        switch route {
        case "/practice" where subjectID > 0:
            if learning.progress.subject != subjectID { learning.progress.subject = subjectID }
        case "/flashcards":
            if learning.progress.cardSubject != subjectID { learning.progress.cardSubject = subjectID }
        case "/knowledge/notes", "/knowledge/topics":
            hallScope.subject = subjectID
        default:
            break
        }
    }
}

struct MainButton: View {
    var title: String
    var icon: String
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(
                    Capsule()
                        .fill(SLStudyPalette.primaryFill(for: scheme))
                        .shadow(color: SLMistPalette.obsidian.opacity(scheme == .dark ? 0.35 : 0.16), radius: 12, y: 6)
                )
                .opacity(enabled ? 1 : 0.38)
                .contentShape(Capsule())
        }
        .buttonStyle(SLObsidianPressStyle())
    }
}

struct SubjectMenu: View {
    @EnvironmentObject private var study: Learning
    @Binding var value: Int
    var all = false
    var own = false

    var body: some View {
        Menu {
            Picker("科目", selection: $value) {
                if all { Text("全部科目").tag(0) }
                if own { Text("自建").tag(-1) }
                ForEach(study.seed.subjects) { s in Text(s.name).tag(s.id) }
            }
        } label: {
            SLStudyPill {
                HStack(spacing: 6) {
                    if value > 0 {
                        Circle()
                            .fill(SLStudyPalette.subjectColor(id: value))
                            .frame(width: 7, height: 7)
                    }
                    Text(value == 0 ? "全部科目" : study.seed.subject(value))
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                }
            }
        }
        .accessibilityLabel(value == 0 ? "全部科目" : study.seed.subject(value))
        .accessibilityHint("切换科目")
        .accessibilityIdentifier("subject")
    }
}

struct StudyIndex: View {
    @EnvironmentObject private var study: Learning
    @EnvironmentObject private var desk: Desk

    var body: some View {
        List {
            if let item = desk.data.tool(study.progress.lastTask) {
                Section {
                    NavigationLink(value: item.id) {
                        Label("继续" + item.name, systemImage: item.icon)
                            .font(.title3.bold())
                            .padding(.vertical, 8)
                    }
                    .slStudyRowSurface()
                } header: { Text("上一次") }
            }
            Section("学习") {
                ForEach(Tool.builtins.filter { $0.kind == .study && $0.id != "/" }) { item in
                    NavigationLink(value: item.id) {
                        Label(item.name, systemImage: item.icon).padding(.vertical, 5)
                    }
                    .slStudyRowSurface()
                }
                NavigationLink(value: "/math") {
                    Label("函数实验室", systemImage: "waveform.path.ecg").padding(.vertical, 5)
                }
                .slStudyRowSurface()
            }
        }
        .scrollContentBackground(.hidden)
    }
}

struct StudyText: View {
    let text: String
    var heading = false
    init(_ text: String, heading: Bool = false) { self.text = text; self.heading = heading }
    @State private var height: CGFloat = 30
    var body: some View {
        if text.contains("$") || text.contains("\\(") || text.contains("\\[") {
            Formula(text: text, heading: heading, height: $height)
                .frame(minHeight: height, maxHeight: height)
        } else {
            Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
                .font(heading ? .title3.weight(.medium) : .body).lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

// Only expressions and their surrounding text use a local math typesetter.
private struct Formula: UIViewRepresentable {
    let text: String
    let heading: Bool
    @Binding var height: CGFloat

    func makeCoordinator() -> Measure { Measure(height: $height) }
    final class Measure: NSObject, WKScriptMessageHandler {
        @Binding var height: CGFloat
        var previous = ""
        init(height: Binding<CGFloat>) { self._height = height }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if let value = message.body as? Double { height = ceil(value) + 3 }
        }
    }
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "height")
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {
        let size = UIFont.preferredFont(forTextStyle: heading ? .title3 : .body).pointSize
        let cacheKey = "\(size):" + text
        if context.coordinator.previous == cacheKey { return }
        context.coordinator.previous = cacheKey
        let safe = text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        let folder = Bundle.main.resourceURL!.appendingPathComponent("Math", isDirectory: true)
        view.loadHTMLString("""
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
        <link rel="stylesheet" href="katex.min.css"><style>
        :root{color-scheme:light dark}body{margin:0;font:\(size)px/1.6 -apple-system;overflow-wrap:anywhere;white-space:pre-wrap}
        .katex{font-size:1em;white-space:normal}.katex-display{overflow-x:auto}
        </style><script src="katex.min.js"></script><script src="auto-render.min.js"></script><body>\(safe)<script>
        new ResizeObserver(()=>webkit.messageHandlers.height.postMessage(document.body.offsetHeight)).observe(document.body);
        renderMathInElement(document.body,{throwOnError:false,trust:false,delimiters:[
        {left:"$$",right:"$$",display:true},{left:"$",right:"$",display:false},
        {left:"\\\\(",right:"\\\\)",display:false},{left:"\\\\[",right:"\\\\]",display:true}]})
        </script></body>
        """, baseURL: folder)
    }
}
