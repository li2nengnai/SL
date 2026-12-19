import SwiftUI

struct Exams: View {
    @EnvironmentObject private var study: Learning
    @State private var subject = 0
    @State private var limit = 5
    @State private var standard = false
    @State private var minutes = 20
    @State private var endEarly = false
    @State private var confirm = false
    @State private var presentReport = false

    var body: some View {
        Group {
            if let paper = study.progress.exam, let q = study.question(paper.ids[paper.index]) {
                if paper.waiting {
                    let part = paper.sections[paper.currentPart]
                    VStack(spacing:20) {
                        Text("上一科已交卷").foregroundStyle(.secondary)
                        Text(study.seed.subject(part.subject)).font(.largeTitle.bold())
                        Text("\(part.count) 道题 · \(part.minutes) 分钟 · \(part.points) 分")
                        MainButton(title:"开始下一科",icon:"play.fill",action:study.startNextSection)
                        Button("提前结束整卷",role:.destructive) { endEarly = true }.frame(height:44)
                    }.padding(24).confirmationDialog("其余题目按未作答处理",isPresented:$endEarly,titleVisibility:.visible) {
                        Button("结束整卷",role:.destructive) { study.finishExam(); presentReport = study.progress.exam == nil }
                    }
                } else { exam(paper, q) }
            } else {
                List {
                    Section {
                        Picker("模式",selection:$standard) {
                            Text("自由组卷").tag(false)
                            Text("四科 · 500 分").tag(true)
                        }.pickerStyle(.segmented)
                        if !standard { HStack { Text("科目"); Spacer(); SubjectMenu(value:$subject,all:true) } }
                        Stepper("每科最多 \(limit) 题",value:$limit,in:1...100)
                        if !standard { Stepper("考试时长 \(minutes) 分钟",value:$minutes,in:5...300,step:5) }
                    } header: { Text("新建模拟卷") } footer: {
                        Text(standard ? "政治、英语各 60 分钟，高数、信息各 90 分钟。分科计时，交卷后锁定，四科按 100、100、150、150 分等权折算科内各题。" : "从当前题库随机抽题，按题目分值合计。主观题交卷后可对照答案自评。")
                    }
                    MainButton(title:"开始模考",icon:"timer",action:create)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                        .accessibilityIdentifier("begin-exam")
                    if !study.progress.exams.isEmpty {
                        Section("历次模考") {
                            ForEach(study.progress.exams) { p in
                                NavigationLink { Report(id:p.id) } label: {
                                    VStack(alignment:.leading,spacing:6) {
                                        Text(p.title).font(.headline)
                                        Text(p.summary).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }.scrollContentBackground(.hidden)
            }
        }.confirmationDialog(study.progress.exam?.more == true ? "提交本学科后将不能返回修改" : "交卷后可以查看答案和解析",isPresented:$confirm,titleVisibility:.visible) {
            Button("确认交卷") { finish() }
        }
        .navigationDestination(isPresented:$presentReport) {
            if let p = study.progress.exams.first { Report(id:p.id) }
        }
    }

    private func create() {
        if standard { study.startStandardExam(limit:limit); return }
        let ids = study.seed.subjects.filter { subject == 0 || $0.id == subject }.flatMap { part in
            study.questions.filter { $0.subject == part.id }.shuffled().prefix(limit).map(\.id)
        }
        guard !ids.isEmpty else { return }
        let title = subject == 0 ? "四科综合" : study.seed.subject(subject)
        study.progress.exam = Paper(title:title + " · " + Date().formatted(date:.abbreviated,time:.shortened), ids:ids, deadline:Date().addingTimeInterval(TimeInterval(minutes*60)))
    }

    private func finish() {
        study.submitSection()
        presentReport = study.progress.exam == nil
    }

    private func exam(_ paper: Paper, _ q: Question) -> some View {
        let selection = Binding<Response>(get:{ study.progress.exam?.answers[q.id] ?? Response() },
                                          set:{ study.progress.exam?.answers[q.id] = $0 })
        return ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {
                    Text(study.seed.subject(q.subject)).font(.headline)
                    Spacer()
                    Text(paper.deadline,style:.timer).monospacedDigit().fixedSize().foregroundStyle(Color.sea)
                    Button("交卷") { confirm = true }.frame(minHeight:44).padding(.leading)
                }
                ProgressView(value:Double(paper.range.filter { paper.answers[paper.ids[$0]]?.answered == true }.count), total:Double(paper.range.count)).tint(Color.sea)
                AnswerForm(question:q,answer:selection).id(q.id)
                Text("答题卡").font(.headline)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:42),spacing:8)],spacing:9) {
                    ForEach(paper.range,id:\.self) { i in
                        let done = paper.answers[paper.ids[i]]?.answered == true
                        Button { study.progress.exam?.index = i } label: {
                            Text("\(i+1-paper.range.lowerBound)").font(.subheadline.bold()).frame(maxWidth:.infinity,minHeight:44)
                                .background(done ? Color.sea.opacity(0.17) : Color.primary.opacity(0.05),in:RoundedRectangle(cornerRadius:12))
                                .overlay(RoundedRectangle(cornerRadius:12).stroke(i == paper.index ? Color.sea : .clear))
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(20)
        }.id(paper.index)
        .safeAreaInset(edge:.bottom) {
            HStack {
                Button("上一题") { study.progress.exam?.index -= 1 }.disabled(paper.index == paper.range.lowerBound)
                Spacer()
                Text("\(paper.index+1-paper.range.lowerBound) / \(paper.range.count)").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                if paper.index+1 == paper.range.upperBound { Button("交卷") { confirm = true } }
                else { Button("下一题") { study.progress.exam?.index += 1 } }
            }.font(.headline).padding(.horizontal,22).frame(height:58).background(.regularMaterial)
        }
        .task(id:paper.deadline) {
            let seconds = paper.deadline.timeIntervalSinceNow
            if seconds > 0 { try? await Task.sleep(for:.seconds(seconds)) }
            if !Task.isCancelled, study.progress.exam?.id == paper.id { finish() }
        }
    }
}

struct Report: View {
    @EnvironmentObject private var study: Learning
    let id: UUID
    var body: some View {
        if let paper = study.progress.exams.first(where: { $0.id == id }) {
            SLDetailLayout(key: "detail.exam." + id.uuidString, description: "先看总览，再逐题复盘。", icon: "chart.bar.xaxis") {
            List {
                Section {
                    Text(paper.title).foregroundStyle(.secondary)
                    Text(paper.summary).font(.title2.bold()).monospacedDigit()
                    ForEach(paper.sections,id:\.start) { section in
                        LabeledContent(study.seed.subject(section.subject),value:String(format:"%.1f / %d",paper.subtotal(section),section.points))
                    }
                }
                Section("逐题复盘") {
                    ForEach(paper.results) { result in
                        if let q = study.question(result.question) {
                            DisclosureGroup {
                                AnswerForm(question:q,answer:.constant(result.response),locked:true)
                                ReviewAnswer(q:q,result:result) { score in
                                    guard let i = study.progress.exams.firstIndex(where:{ $0.id == id }),
                                          let j = paper.results.firstIndex(where:{ $0.id == result.id }) else { return }
                                    var updated = result
                                    updated.score = score
                                    updated.status = score == updated.total ? "correct" : score == 0 ? "wrong" : "partial"
                                    study.progress.exams[i].results[j] = updated
                                }
                            } label: {
                                VStack(alignment:.leading,spacing:6) {
                                    Text(result.label).font(.caption.bold()).foregroundStyle(Color.sea)
                                    Text(q.text).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            }.navigationTitle("模考报告")
        }
    }
}

struct History: View {
    @EnvironmentObject private var study: Learning
    @State private var segment = 0
    var body: some View {
        List {
            Picker("记录类型",selection:$segment) {
                Text("答题 \(study.progress.practice.count)").tag(0)
                Text("背卡 \(study.progress.ratings.count)").tag(1)
                Text("模考 \(study.progress.exams.count)").tag(2)
            }.pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            switch segment {
            case 0:
                if study.progress.practice.isEmpty { empty("答题",route:"/practice") }
                ForEach(study.progress.practice) { r in
                    if let q = study.question(r.question) {
                        NavigationLink {
                            SLDetailLayout(key: "detail.answer." + String(q.id), description: "查看自己的答案和解析。", icon: "checklist") {
                            ScrollView {
                                VStack(spacing:18) {
                                    AnswerForm(question:q,answer:.constant(r.response),locked:true)
                                    ReviewAnswer(q:q,result:r) { score in
                                        if let i = study.progress.practice.firstIndex(where: { $0.id == r.id }) {
                                            var next = r
                                            next.score = score
                                            next.status = score == next.total ? "correct" : score == 0 ? "wrong" : "partial"
                                            study.progress.practice[i] = next
                                        }
                                    }
                                    NavigationLink("再做一次") { SLDetailLayout(key: "detail.repeat." + String(q.id), description: "重练这一道题。", icon: "arrow.clockwise") { Practice(fixed:[q.id]) } }
                                }.padding(20)
                            }
                            }.navigationTitle("答题详情")
                        } label: { row(q.text,r.label,r.date) }
                    }
                }
            case 1:
                if study.progress.ratings.isEmpty { empty("背卡",route:"/flashcards") }
                ForEach(study.progress.ratings.reversed()) { r in
                    let card = study.cards.first { $0.id == r.card }
                    DisclosureGroup {
                        StudyText(card?.back_md ?? "卡片已删除")
                        Text("下次复习 " + r.due.formatted()).font(.footnote)
                    } label: { row(card?.front_md ?? "复习记录",Rating.labels[r.rating-1],r.date) }
                }
            default:
                if study.progress.exams.isEmpty { empty("模考",route:"/mock-exam") }
                ForEach(study.progress.exams) { p in
                    NavigationLink { Report(id:p.id) } label: { row(p.title,p.summary,p.submitted ?? p.deadline) }
                }
            }
        }.scrollContentBackground(.hidden)
    }
    private func empty(_ name: String,route: String) -> some View {
        NavigationLink("还没有\(name)记录，去\(name)",value:route)
    }
    private func row(_ title: String,_ detail: String,_ date: Date) -> some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(detail).bold().foregroundStyle(Color.sea)
                Spacer()
                Text(date.formatted(date:.abbreviated,time:.shortened)).foregroundStyle(.secondary)
            }.font(.caption)
            Text(title).lineLimit(2)
        }.padding(.vertical,7)
    }
}
