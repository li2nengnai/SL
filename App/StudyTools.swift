import SwiftUI
import UniformTypeIdentifiers

struct Knowledge: View {
    @EnvironmentObject private var model: Learning
    @State private var subject = 0
    @State private var search = ""
    @State private var tab = 0
    @State private var editor: Article?
    var body: some View {
        List {
            HStack {
                SubjectMenu(value:$subject,all:true,own:true)
                Spacer()
                Button("新建笔记",systemImage:"plus") {
                    let id = (model.progress.notes.map(\.id).min() ?? 0)-1
                    editor = Article(id:id,subject_id:subject == 0 ? -1 : subject,title:"",raw_text_md:"")
                }
            }.listRowBackground(Color.clear)
            Picker("内容",selection:$tab) {
                Text("知识笔记").tag(0)
                Text("章节").tag(1)
            }.pickerStyle(.segmented).listRowBackground(Color.clear)
            if tab == 0 {
                ForEach(model.articles.filter { entry in
                    (subject == 0 || entry.subject_id == subject) && (search.isEmpty || (entry.title+entry.raw_text_md).localizedCaseInsensitiveContains(search))
                }) { entry in
                    NavigationLink {
                        SLDetailLayout(key: "detail.knowledge." + String(entry.id), description: "阅读原笔记，也可以练习关联题目。", icon: "note.text") {
                        ScrollView {
                            VStack(alignment:.leading,spacing:20) {
                                Text(entry.title).font(.title.bold())
                                StudyText(entry.raw_text_md.replacingOccurrences(of:"## ",with:"").replacingOccurrences(of:"# ",with:""))
                                if let node = entry.node_id { linked(node) }
                                if entry.id < 0 { Button("编辑笔记") { editor = entry } }
                            }.padding(20)
                        }
                        }.navigationTitle(model.seed.subject(entry.subject_id))
                    } label: {
                        VStack(alignment:.leading,spacing:6) {
                            Text(model.seed.subject(entry.subject_id)).font(.caption).foregroundStyle(Color.sea)
                            Text(entry.title).font(.headline)
                        }.padding(.vertical,6)
                    }
                }
            } else {
                ForEach(model.seed.knowledge_nodes.filter { topic in
                    (subject == 0 || topic.subject_id == subject) && (search.isEmpty || topic.title.localizedCaseInsensitiveContains(search))
                }) { topic in
                    DisclosureGroup {
                        StudyText(topic.summary_md).padding(.vertical,8)
                        linked(topic.id)
                    } label: {
                        Text(topic.title).font(topic.parent_id == nil ? .headline : .body)
                            .padding(.leading,topic.parent_id == nil ? 0 : 12)
                    }
                }
            }
        }.searchable(text:$search,prompt:"搜索知识点").scrollContentBackground(.hidden)
            .sheet(item:$editor) { ArticleEditor(note:$0) }
    }
    @ViewBuilder private func linked(_ id: Int) -> some View {
        let pool = model.questions.filter { $0.node == id }.map(\.id)
        if !pool.isEmpty {
            NavigationLink { SLDetailLayout(key: "detail.knowledge-practice." + String(id), description: "只练习这组相关题。", icon: "pencil.line") { Practice(fixed:pool) } } label: { Label("练习相关题目 · \(pool.count)",systemImage:"pencil") }
        }
    }
}

struct ArticleEditor: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.dismiss) private var dismiss
    @State var note: Article
    @State private var composing = false
    var body: some View {
        NavigationStack {
            SLDetailLayout(key: "detail.article-editor", description: "在保存之前，可以继续编辑笔记。", icon: "square.and.pencil", composing: $composing) {
            VStack(alignment:.leading) {
                SubjectMenu(value:$note.subject_id,own:true)
                TextField("标题",text:$note.title).font(.title.bold())
                TextEditor(text:$note.raw_text_md)
            }.padding(20)
            }.navigationTitle("知识笔记").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("保存") {
                            guard !composing else { return }
                            if let i = study.progress.notes.firstIndex(where:{ $0.id == note.id }) {
                                study.progress.notes[i] = note
                            } else { study.progress.notes.insert(note,at:0) }
                            dismiss()
                        }.disabled(composing || note.title.isEmpty || note.raw_text_md.isEmpty).accessibilityIdentifier("save-article")
                    }
                }
        }
    }
}

struct Focus: View {
    enum Portion { case timer, progress }
    var portion: Portion
    @EnvironmentObject private var model: Learning
    @EnvironmentObject private var live: SLFocusActivities
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var minutes = 25

    var body: some View {
        switch portion {
        case .timer:
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    focusCard
                    if model.progress.focusEnd != nil && live.display == .unavailable {
                        Label("灵动岛不可用。SL 里的计时照常。", systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 12)
            }
        case .progress:
            progressPanel
        }
    }

    private var progressPanel: some View {
        let today = model.progress.practice.filter { Calendar.current.isDateInToday($0.date) }.count
        let reviews = model.progress.ratings.filter { Calendar.current.isDateInToday($0.date) }.count
        let completed = model.progress.focusLog.filter { Calendar.current.isDateInToday($0) }.count
        return VStack(alignment: .leading, spacing: 9) {
            Label("今日进度", systemImage: "chart.bar.xaxis").font(.subheadline.weight(.semibold))
            ProgressView(value: Double(min(today,model.progress.goal)), total: Double(model.progress.goal)) {
                Text("刷题 \(today) / \(model.progress.goal)")
            }.tint(Color.sea)
            Stepper("每日目标 \(model.progress.goal) 题", value: $model.progress.goal, in: 1...500)
                .frame(minHeight: 44)
            Text("背卡 \(reviews) 次 · 完成专注 \(completed) 次")
                .font(.footnote).foregroundStyle(.secondary)
            NavigationLink(value: "/practice") {
                Label("去刷题", systemImage: "arrow.up.right").frame(minHeight: 44)
                    .font(.subheadline.weight(.medium))
            }
        }
        .padding(14).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 19))
        .padding(.horizontal, 18).padding(.bottom, 8)
    }

    private var focusCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("专注", systemImage: "timer").font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.sea)
            if let end = model.progress.focusEnd {
                VStack(alignment: .leading, spacing: 6) {
                    Text("把注意力留在这里").font(.headline)
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let seconds = SLFocusPolicy.secondsLeft(ending: end, at: tick.date)
                        let display = String(format: "%02d:%02d", seconds / 60, seconds % 60)
                        Text(display).font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                            .monospacedDigit().contentTransition(reduced ? .identity : .numericText(countsDown: true))
                            .accessibilityLabel("剩余 \(seconds / 60) 分 \(seconds % 60) 秒")
                            .accessibilityIdentifier("focus-countdown")
                    }
                }
                Button(role: .destructive) {
                    model.endFocus()
                    live.synchronize(model, foreground: phase == .active)
                } label: { Label("结束本次专注", systemImage: "stop.circle") }
                    .frame(minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("focus-stop")
            } else {
                Text("一次，只做一件事。").font(.title2.weight(.semibold))
                Stepper("\(minutes) 分钟", value: $minutes, in: 1...120)
                    .frame(minHeight: 44).accessibilityIdentifier("focus-duration")
                MainButton(title: "开始专注", icon: "play.fill") {
                    model.startFocus(minutes: minutes)
                    live.synchronize(model, foreground: phase == .active)
                }
                    .accessibilityIdentifier("focus-start")
            }
        }
        .padding(19).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.sea.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
    }
}


struct Schools: View {
    @EnvironmentObject private var study: Learning
    @State private var filter = ""
    @State private var targets = false
    var body: some View {
        List {
            Section {
                Toggle("仅看收藏",isOn:$targets)
            } footer: {
                Text("内置院校、学费与分数线为参考样本。报考请以当年官方公告为准。")
            }
            ForEach(study.seed.schools.filter { school in
                (!targets || study.progress.targets.contains(school.id)) &&
                (filter.isEmpty || (school.name+school.city+school.majors_json.joined()).localizedCaseInsensitiveContains(filter))
            }) { school in
                NavigationLink {
                    SLDetailLayout(key: "detail.school." + String(school.id), description: "此页数据仅为参考样本。", icon: "graduationcap") {
                    List {
                        Section("参考样本") {
                            Text(school.city + " · " + school.tuition_note)
                            if let url = URL(string:school.official_url) { Link("查看官网",destination:url) }
                            let saved = study.progress.targets.contains(school.id)
                            Button(saved ? "取消收藏" : "收藏院校") {
                                if saved { study.progress.targets.remove(school.id) }
                                else { study.progress.targets.insert(school.id) }
                            }
                        }
                        Section("专业") { ForEach(school.majors_json,id:\.self) { Text($0) } }
                        Section("历年样本") {
                            ForEach(study.seed.score_lines.filter { $0.school_id == school.id }) { line in
                                LabeledContent("\(String(line.year)) · \(line.undergrad_major)",value:"\(Int(line.score)) / \(Int(line.max_score))")
                            }
                        }
                    }
                    }.navigationTitle(school.name)
                } label: { Text(school.name).padding(.vertical,6) }
            }
        }.searchable(text:$filter,prompt:"搜索院校、城市、专业").scrollContentBackground(.hidden)
    }
}

struct BinaryLab: View {
    @State private var value = 42
    var body: some View {
        VStack(alignment:.leading,spacing:22) {
            Text("一个字节").font(.largeTitle.bold())
            Text("轻点任意一位，在 0 和 1 之间切换。").foregroundStyle(.secondary)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:4)) {
                ForEach((0..<8).reversed(),id:\.self) { i in
                    let on = value & (1 << i) != 0
                    Button { value ^= (1 << i) } label: {
                        VStack {
                            Text(on ? "1":"0").font(.largeTitle.bold())
                            Text("\(1 << i)").font(.caption.monospacedDigit())
                        }.frame(maxWidth:.infinity,minHeight:82)
                            .foregroundStyle(on ? Color.paper : Color.primary)
                            .background(on ? Color.sea : .primary.opacity(0.06),in:RoundedRectangle(cornerRadius:20))
                    }.buttonStyle(SoftPress())
                }
            }
            LabeledContent("十进制",value:String(value))
            LabeledContent("十六进制",value:String(format:"%02X",value))
            LabeledContent("有符号补码",value:String(Int8(bitPattern:UInt8(value))))
            Slider(value:Binding(get:{ Double(value) }, set:{ value = Int($0) }),in:0...255,step:1).tint(Color.sea)
            Spacer()
        }.padding(20)
    }
}

struct PromptLab: View {
    @AppStorage("SL.prompt") private var text = ""
    @EnvironmentObject private var editGate: SLPageEditGate
    @FocusState private var inputFocused: Bool
    @State private var style = "讲解"
    @State private var copied = false
    private var prompt: String {
        let commands = ["讲解":"请用直观例子解释下列知识点，再给出一题让我验证理解。","制卡":"请把以下内容整理成问答卡，一张卡只考一个概念。","项目":"请先分析目标，列出关键取舍，再实现可运行的最小版本并说明验证结果。"]
        return (commands[style] ?? "") + "\n\n" + text
    }
    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            Text("准备一条指令").font(.title.bold())
            Picker("指令",selection:$style) {
                ForEach(["讲解","制卡","项目"],id:\.self) { Text($0) }
            }.pickerStyle(.segmented)
            Text(prompt.components(separatedBy:"\n").first ?? "").font(.callout).foregroundStyle(.secondary)
            TextEditor(text: Binding(get: { text }, set: { if !editGate.blocksWrites { text = $0 } }))
                .focused($inputFocused).padding(10)
                .background(.background,in:RoundedRectangle(cornerRadius:18)).clipShape(RoundedRectangle(cornerRadius:18))
            Text("草稿仅保存在本机。用分享菜单交给你选择的应用。").font(.footnote).foregroundStyle(.secondary)
            HStack {
                Button(copied ? "已复制" : "复制指令") { UIPasteboard.general.string = prompt; copied = true }.frame(height:44)
                Spacer()
                ShareLink(item:prompt) { Label("分享",systemImage:"square.and.arrow.up") }
            }.disabled(text.isEmpty)
        }.padding(20).onChange(of:text) { _,_ in copied = false }.onChange(of:style) { _,_ in copied = false }
            .onChange(of: editGate.blocksWrites) { _, editing in if editing { inputFocused = false } }
    }
}

struct Backup: View {
    @EnvironmentObject private var study: Learning
    @EnvironmentObject private var editGate: SLPageEditGate
    @State private var importing = false
    @State private var incoming: Data?
    @State private var package: ContentImport?
    @State private var readingPackage = false
    @State private var message = ""
    var body: some View {
        List {
            Section {
                ShareLink(item:Learning.file) { Label("导出学习备份",systemImage:"square.and.arrow.up") }
                Button("从 SL 备份恢复",systemImage:"folder") { readingPackage = false; importing = true }
                if !message.isEmpty { Text(message) }
            } footer: { Text("备份包含 SL 的答题、模考、背卡、错题、知识笔记和学习偏好。只恢复本应用生成的学习备份。") }
            Section {
                Button("导入 ZSB 题库包", systemImage:"tray.and.arrow.down") { readingPackage = true; importing = true }
            } footer: { Text("选择 ZSB 导出的 .zsb.json 文件。按唯一标识合并四科题目、卡片和知识笔记，跳过重复、待审核和不支持的条目。原文件保持不变。") }
        }.scrollContentBackground(.hidden)
            .onAppear { if !FileManager.default.fileExists(atPath:Learning.file.path) { study.progress.version = 1 } }
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let bytes = try Data(contentsOf:url)
                    if readingPackage { package = try study.importedContent(bytes) }
                    else { incoming = bytes }
                } catch { message = "读取失败，请检查文件。" }
            }
            .alert("导入 ZSB 题库包",isPresented:Binding(get:{ package != nil },set:{ if !$0 { package = nil } }),presenting:package) { content in
                Button("取消",role:.cancel) {}
                Button("合并") {
                    guard !editGate.blocksWrites else { return }
                    study.add(content); message = "已导入 " + content.summary
                }
            } message: { Text($0.summary) }
            .confirmationDialog("将用备份替换当前学习进度。",isPresented:Binding(get:{ incoming != nil },set:{ if !$0 { incoming = nil } }),titleVisibility:.visible,presenting:incoming) { data in
                Button("确认恢复",role:.destructive) {
                    guard !editGate.blocksWrites else { return }
                    do { try study.restore(data); message = "已恢复学习进度。" }
                    catch { message = "不是有效的 SL 学习备份，当前进度保留。" }
                }
            }
    }
}

struct StudySettings: View {
    @EnvironmentObject private var study: Learning
    var body: some View {
        Form {
            Section("默认刷题科目") { SubjectMenu(value:$study.progress.subject) }
            Section("背卡范围") { SubjectMenu(value:$study.progress.cardSubject,all:true,own:true) }
            Section {
                Stepper("每日目标 \(study.progress.goal) 题",value:$study.progress.goal,in:1...500)
                NavigationLink("学习备份",value:"/import-export")
            } footer: {
                Text("题库 \(study.questions.count) 道 · 知识卡 \(study.cards.count) 张 · 笔记 \(study.articles.count) 篇")
            }
        }.scrollContentBackground(.hidden)
    }
}
