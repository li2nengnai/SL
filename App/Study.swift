import SwiftUI
import WebKit

struct StudyView: View {
    @EnvironmentObject private var learning: Learning
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let start: String
    var initialSubjectFilter: Int = 0

    @Namespace private var archiveZoomNamespace
    @State private var path: [String] = []
    @State private var hallFocusedIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    @State private var hallSubjectFilter: Int = 0
    @State private var didSeedSubjectFilter = false

    var body: some View {
        NavigationStack(path: $path) {
            StudyPage(
                route: start,
                onNavigate: { route in
                    path.append(route)
                },
                hallFocusedIndex: $hallFocusedIndex,
                hallSubjectFilter: $hallSubjectFilter,
                zoomNamespace: archiveZoomNamespace
            )
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Label("返回空间", systemImage: "chevron.down") }
                        .accessibilityIdentifier("close-study")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if start == "/" {
                            ForEach(SLStudyHall.overflowRoutes) { entry in
                                NavigationLink(value: entry.route) {
                                    Label(entry.name, systemImage: entry.icon)
                                }
                            }
                        } else {
                            ForEach(Tool.builtins.filter { $0.kind == .study && $0.id != start }) { item in
                                NavigationLink(value: item.id) { Label(item.name, systemImage: item.icon) }
                            }
                            NavigationLink(value: "/math") {
                                Label("函数实验室", systemImage: "waveform.path.ecg")
                            }
                        }
                    } label: {
                        Image(systemName: start == "/" ? "ellipsis.circle" : "square.grid.2x2")
                    }
                    .accessibilityLabel(start == "/" ? "更多学习工具" : "学习工具")
                    .accessibilityIdentifier("study-more")
                }
            }
            .navigationDestination(for: String.self) { route in
                StudyPage(
                    route: route,
                    onNavigate: { next in
                        path.append(next)
                    },
                    hallFocusedIndex: $hallFocusedIndex,
                    hallSubjectFilter: $hallSubjectFilter,
                    zoomNamespace: archiveZoomNamespace
                )
                .modifier(
                    SLStudyZoomDestinationModifier(
                        route: route,
                        namespace: archiveZoomNamespace,
                        enabled: start == "/" && !reduceMotion && SLStudyHallSnapshot.isArchiveRoute(route)
                    )
                )
            }
        }
        .onAppear {
            if !didSeedSubjectFilter {
                didSeedSubjectFilter = true
                if (0...4).contains(initialSubjectFilter) {
                    hallSubjectFilter = initialSubjectFilter
                }
            }
        }
        .alert("学习记录", isPresented: Binding(get: { learning.storageError != nil }, set: { if !$0 { learning.storageError = nil } })) {
            Button("好") {}
        } message: { Text(learning.storageError ?? "") }
    }
}

struct SLStudyZoomDestinationModifier: ViewModifier {
    let route: String
    let namespace: Namespace.ID
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), enabled {
            content.navigationTransition(.zoom(sourceID: route, in: namespace))
        } else {
            content
        }
    }
}

struct StudyPage: View {
    let route: String
    var onNavigate: (String) -> Void = { _ in }
    var hallFocusedIndex: Binding<Int>? = nil
    var hallSubjectFilter: Binding<Int>? = nil
    var zoomNamespace: Namespace.ID? = nil
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var learning: Learning

    private var activeSubjectFilter: Int {
        hallSubjectFilter?.wrappedValue ?? 0
    }

    private var title: String {
        switch route {
        case "/": return "专升本"
        case "/knowledge/map": return "知识图谱"
        case "/math", "graph": return "函数实验室"
        case "/index": return "全部学习工具"
        default: return desk.data.tool(route)?.name ?? "学习"
        }
    }

    var body: some View {
        Group {
            switch route {
            case "/":
                SLStudyHall(
                    onNavigate: onNavigate,
                    onNavigateSubjectModule: { route, sid in
                        applySubjectScope(route: route, subjectID: sid)
                        onNavigate(route)
                    },
                    externalFocusedIndex: hallFocusedIndex,
                    externalSubjectFilter: hallSubjectFilter,
                    hostMode: .standalone,
                    zoomNamespace: zoomNamespace
                )
            case "/practice": Practice()
            case "/flashcards": ReviewCards()
            case "/mock-exam": Exams(initialSubject: activeSubjectFilter)
            case "/history": History()
            case "/wrong-book": Mistakes(initialSubject: activeSubjectFilter)
            case "/knowledge": Knowledge(initialTab: 0, initialSubject: activeSubjectFilter)
            case "/knowledge/map": Knowledge(initialTab: 2, initialSubject: activeSubjectFilter)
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
                    onNavigate: onNavigate,
                    onNavigateSubjectModule: { route, sid in
                        applySubjectScope(route: route, subjectID: sid)
                        onNavigate(route)
                    },
                    externalFocusedIndex: hallFocusedIndex,
                    externalSubjectFilter: hallSubjectFilter,
                    hostMode: .standalone,
                    zoomNamespace: zoomNamespace
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .slStudyBackdrop(.studioPaper)
        .onAppear {
            let canonicalRoute = route == "/knowledge/map" ? "/knowledge" : route
            let targetID = canonicalRoute == "/math" ? "graph" : canonicalRoute
            if desk.data.tool(targetID) != nil {
                desk.data.touch(targetID)
            }
            if ["/practice", "/flashcards", "/mock-exam", "/knowledge"].contains(canonicalRoute) && learning.progress.lastTask != canonicalRoute {
                learning.progress.lastTask = canonicalRoute
            }
        }
    }

    private func applySubjectScope(route: String, subjectID: Int) {
        guard (1...4).contains(subjectID) else { return }
        switch route {
        case "/practice":
            if learning.progress.subject != subjectID { learning.progress.subject = subjectID }
        case "/flashcards":
            if learning.progress.cardSubject != subjectID { learning.progress.cardSubject = subjectID }
        case "/knowledge", "/knowledge/map", "/wrong-book", "/mock-exam":
            hallSubjectFilter?.wrappedValue = subjectID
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
