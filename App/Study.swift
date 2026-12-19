import SwiftUI
import WebKit

struct StudyView: View {
    @EnvironmentObject private var learning: Learning
    @Environment(\.dismiss) private var dismiss
    let start: String
    @State private var composing = false
    var body: some View {
        NavigationStack {
            StudyPage(route: start, composing: $composing)
                .toolbar {
                    ToolbarItem(placement:.topBarLeading) {
                        Button { dismiss() } label: { Label("返回空间",systemImage:"chevron.down") }
                            .accessibilityIdentifier("close-study")
                    }
                    ToolbarItem(placement:.topBarTrailing) {
                        Menu {
                            ForEach(Tool.builtins.filter { $0.kind == .study && $0.id != start }) { item in
                                NavigationLink(value:item.id) { Label(item.name,systemImage:item.icon) }
                            }
                        } label: { Image(systemName:"square.grid.2x2") }.accessibilityLabel("学习工具")
                            .disabled(composing)
                    }
                }
                .navigationDestination(for: String.self) { route in StudyPage(route: route, composing: $composing) }
        }
        .alert("学习记录", isPresented: Binding(get: { learning.storageError != nil }, set: { if !$0 { learning.storageError = nil } })) {
            Button("好") {}
        } message: { Text(learning.storageError ?? "") }
    }
}

struct StudyPage: View {
    let route: String
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var learning: Learning
    @Binding var composing: Bool
    var body: some View {
        SLComposedPage(key: SLPageKey.study(route),
                       titles: [.context: "页眉", .main: route == "/plan" ? "专注计时" : "本页工具", .actions: route == "/plan" ? "今日进度" : "快捷去处"], composing: $composing) { part in
            switch part {
            case .context:
                SLRouteStrip(label: routeContext, icon: desk.data.tool(route)?.icon ?? "book")
            case .main:
                studyContent
            case .actions:
                if route == "/plan" { Focus(portion: .progress) } else {
                    SLBoardLink(title: route == "/" ? "继续学习" : "学习总览",
                                to: route == "/" ? landing : "/", icon: "arrow.up.right")
                }
            }
        }
        .navigationTitle(desk.data.tool(route)?.name ?? "学习")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.paper.ignoresSafeArea())
        .onAppear {
            desk.data.touch(route)
            if ["/practice","/flashcards","/mock-exam","/knowledge"].contains(route) && learning.progress.lastTask != route {
                learning.progress.lastTask = route
            }
        }
    }

    private var landing: String {
        let last = learning.progress.lastTask
        return last == "/" || desk.data.tool(last) == nil ? "/practice" : last
    }

    private var routeContext: String {
        switch route {
        case "/practice": return "按自己的节奏练习。"
        case "/flashcards": return "今天看见的，留给记忆一点时间。"
        case "/mock-exam": return "计时、答题、交卷都在这里。"
        case "/history": return "回看已经做过的练习和模考。"
        case "/wrong-book": return "把错过的知识再捡起来。"
        case "/knowledge": return "读笔记，翻章节，连回相关练习。"
        case "/plan": return "给这一段时间一个清晰的目标。"
        case "/policy": return "内置院校资料仅供参考。"
        case "/it-lab": return "亲手试一遍，比只看更直观。"
        case "/ai-tools": return "准备好问题，再带到你常用的 AI。"
        case "/import-export": return "先检查，再导入或恢复。"
        case "/settings": return "这里是你的学习偏好。"
        default: return "从一个工具开始。"
        }
    }

    @ViewBuilder private var studyContent: some View {
        switch route {
        case "/practice": Practice()
        case "/flashcards": ReviewCards()
        case "/mock-exam": Exams()
        case "/history": History()
        case "/wrong-book": Mistakes()
        case "/knowledge": Knowledge()
        case "/plan": Focus(portion: .timer)
        case "/policy": Schools()
        case "/it-lab": BinaryLab()
        case "/ai-tools": PromptLab()
        case "/import-export": Backup()
        case "/settings": StudySettings()
        default: StudyIndex()
        }
    }
}

extension Color {
    static let paper = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white:0.085,alpha:1) : UIColor(red:0.98,green:0.977,blue:0.965,alpha:1)
    })
    static let sea = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red:0.45,green:0.85,blue:0.74,alpha:1) : UIColor(red:0.08,green:0.37,blue:0.32,alpha:1)
    })
}
struct MainButton: View {
    var title: String
    var icon: String
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action:action) {
            Label(title, systemImage:icon).font(.headline)
                .foregroundStyle(Color(uiColor:.systemBackground))
                .frame(maxWidth:.infinity,minHeight:54)
                .background(Color.primary,in:Capsule())
                .opacity(enabled ? 1 : 0.38)
        }.buttonStyle(SoftPress())
    }
}

struct SubjectMenu: View {
    @EnvironmentObject private var study: Learning
    @Binding var value: Int
    var all = false
    var own = false
    var body: some View {
        Menu {
            Picker("科目", selection:$value) {
                if all { Text("全部科目").tag(0) }
                if own { Text("自建").tag(-1) }
                ForEach(study.seed.subjects) { s in Text(s.name).tag(s.id) }
            }
        } label: {
            HStack(spacing:6) {
                Text(value == 0 ? "全部科目" : study.seed.subject(value))
                Image(systemName:"chevron.down").font(.caption.bold())
            }.font(.subheadline.bold()).padding(.horizontal,14).frame(minHeight:44)
                .background(.primary.opacity(0.06),in:Capsule())
        }.accessibilityIdentifier("subject")
    }
}

struct StudyIndex: View {
    @EnvironmentObject private var study: Learning
    @EnvironmentObject private var desk: Desk
    var body: some View {
        List {
            if let item = desk.data.tool(study.progress.lastTask) {
                Section {
                    NavigationLink(value:item.id) {
                        Label("继续" + item.name,systemImage:item.icon).font(.title3.bold()).padding(.vertical,8)
                    }
                } header: { Text("上一次") }
            }
            Section("学习") {
                ForEach(Tool.builtins.filter { $0.kind == .study && $0.id != "/" }) { item in
                    NavigationLink(value:item.id) {
                        Label(item.name,systemImage:item.icon).padding(.vertical,5)
                    }
                }
            }
        }.scrollContentBackground(.hidden)
    }
}

struct StudyText: View {
    let text: String
    var heading = false
    init(_ text: String, heading: Bool = false) { self.text = text; self.heading = heading }
    @State private var height: CGFloat = 30
    var body: some View {
        if text.contains("$") || text.contains("\\(") || text.contains("\\[") {
            Formula(text:text, heading:heading, height:$height)
                .frame(minHeight:height,maxHeight:height)
        } else {
            Text((try? AttributedString(markdown: text, options: .init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(text))
                .font(heading ? .title3.weight(.medium) : .body).lineSpacing(5)
                .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                .textSelection(.enabled)
        }
    }
}

// Only expressions and their surrounding text use a local math typesetter.
private struct Formula: UIViewRepresentable {
    let text: String
    let heading: Bool
    @Binding var height: CGFloat

    func makeCoordinator() -> Measure { Measure(height:$height) }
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
        config.userContentController.add(context.coordinator,name:"height")
        let view = WKWebView(frame:.zero,configuration:config)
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
        let safe = text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
        let folder = Bundle.main.resourceURL!.appendingPathComponent("Math",isDirectory:true)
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
        """,baseURL:folder)
    }
}
