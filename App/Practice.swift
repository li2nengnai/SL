import SwiftUI

struct AnswerForm: View {
    let question: Question
    @Binding var answer: Response
    var locked = false

    var body: some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text(question.typeTitle).font(.caption.bold()).foregroundStyle(Color.sea)
                if let tag = question.tags.first { Text(tag).lineLimit(1).font(.caption).foregroundStyle(.secondary) }
                Spacer()
            }
            StudyText(question.text,heading:true)
            if question.choices.isEmpty {
                ForEach(0..<question.blanks,id:\.self) { index in
                    TextField(question.subjective ? "写下解题步骤或答案" : "填写第 \(index+1) 空", text:word(index),axis:.vertical)
                        .lineLimit(question.subjective ? 5...16 : 1...5)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(16).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:18))
                        .overlay(RoundedRectangle(cornerRadius:18).stroke(.primary.opacity(0.12)))
                        .disabled(locked).accessibilityIdentifier("input-\(index)")
                }
            } else {
                ForEach(question.choices.keys.sorted(),id:\.self) { key in
                    let selected = answer.choices.contains(key)
                    Button {
                        if question.type == "multiple" {
                            if selected { answer.choices.removeAll { $0 == key } }
                            else { answer.choices.append(key) }
                        } else { answer.choices = [key] }
                    } label: {
                        HStack(alignment:.center,spacing:14) {
                            Text(key).font(.subheadline.bold()).frame(width:30,height:30)
                                .foregroundStyle(selected ? Color.paper : Color.primary)
                                .background(selected ? Color.sea : Color.primary.opacity(0.055),in:Circle())
                            StudyText(question.choices[key] ?? "").allowsHitTesting(false)
                            Spacer(minLength:0)
                            if selected { Image(systemName:"checkmark").foregroundStyle(Color.sea) }
                        }
                        .padding(.horizontal,15).padding(.vertical,14).frame(maxWidth:.infinity,alignment:.leading)
                        .background(selected ? Color.sea.opacity(0.1) : Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:20))
                        .overlay(RoundedRectangle(cornerRadius:20).strokeBorder(selected ? Color.sea : Color.primary.opacity(0.06)))
                        .contentShape(Rectangle())
                    }.buttonStyle(SoftPress()).disabled(locked).accessibilityIdentifier("answer-" + key)
                }
            }
        }
    }
    private func word(_ i: Int) -> Binding<String> {
        Binding(get:{ answer.words.indices.contains(i) ? answer.words[i] : "" },set:{ text in
            var words = answer.words
            while words.count <= i { words.append("") }
            words[i] = text
            answer.words = words
        })
    }
}

struct ReviewAnswer: View {
    let q: Question
    let result: ResultItem
    var mark: ((Double) -> Void)?
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Divider()
            HStack {
                Text(result.label).font(.headline).foregroundStyle(result.status == "wrong" ? Color.orange : Color.sea)
                Spacer()
                if result.status != "pending_review" { Text(String(format:"%.1f / %.1f 分",result.score,result.total)).monospacedDigit() }
            }
            Text("参考答案").font(.subheadline.bold()).foregroundStyle(.secondary)
            StudyText(q.solution)
            if !q.why.isEmpty { StudyText(q.why) }
            ForEach(q.rubric.indices, id:\.self) { i in
                let point = q.rubric[i]
                Text("\(point.keyword) · \(Int(point.score)) 分\n" + point.description).font(.callout)
            }
            if q.subjective, result.status != "unanswered", let mark {
                Menu {
                    ForEach(0...Int(result.total),id:\.self) { n in Button("\(n) 分") { mark(Double(n)) } }
                } label: { Label("按参考答案自评",systemImage:"pencil.and.list.clipboard").frame(minHeight:44) }
            }
        }.padding(.vertical,8)
    }
}

struct Practice: View {
    @EnvironmentObject private var model: Learning
    var fixed: [Int]? = nil
    @State private var localIndex = 0
    @State private var graded: ResultItem?
    @State private var added = false
    private var subject: Int { model.progress.subject }
    private var questions: [Question] {
        if let fixed { return fixed.compactMap { model.question($0) } }
        return model.questions.filter { $0.subject == subject }
    }
    private var index: Int { min(questions.count-1,max(0,fixed == nil ? model.progress.positions[subject] ?? 0 : localIndex)) }

    var body: some View {
        if questions.indices.contains(index) {
            let q = questions[index]
            let answer = Binding(get: { model.progress.drafts[q.id] ?? Response() }, set: { model.progress.drafts[q.id] = $0 })
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment:.leading, spacing:22) {
                        HStack {
                            if fixed == nil {
                                SubjectMenu(value:$model.progress.subject)
                            } else { Text(model.seed.subject(q.subject)).font(.headline) }
                            Spacer()
                            Text("\(index+1) / \(questions.count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            Button {
                                if model.progress.bookmarked.contains(q.id) { model.progress.bookmarked.remove(q.id) }
                                else { model.progress.bookmarked.insert(q.id) }
                            } label: {
                                Image(systemName: model.progress.bookmarked.contains(q.id) ? "bookmark.fill" : "bookmark")
                                    .frame(width:44,height:44)
                            }.accessibilityLabel("标记到错题本")
                        }.id("top")
                        ProgressView(value: Double(index+1),total:Double(questions.count)).tint(Color.sea)
                        AnswerForm(question:q,answer:answer,locked:graded != nil).id(q.id)
                        if let result = graded, result.question == q.id {
                            ReviewAnswer(q:q,result:result) { score in
                                if let i = model.progress.practice.firstIndex(where: { $0.id == result.id }) {
                                    var next = result
                                    next.score = score
                                    next.status = score == next.total ? "correct" : score == 0 ? "wrong" : "partial"
                                    model.progress.practice[i] = next
                                    graded = next
                                }
                            }.id("review")
                            Button {
                                model.progress.cards.insert(Card(id: (model.progress.cards.map(\.id).min() ?? 0)-1,subject_id:q.subject,front_md:q.text,back_md:q.solution+"\n"+q.why,mnemonic_hint:""),at:0)
                                added = true
                            } label: { Label(added ? "已加入背卡" : "制成背卡",systemImage:added ? "checkmark":"rectangle.stack.badge.plus").frame(height:44) }.disabled(added)
                        }
                    }.padding(20)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of:q.id) { _,_ in graded = nil; added = false; proxy.scrollTo("top",anchor:.top) }
                .safeAreaInset(edge:.bottom) {
                    SLGlassGroup(spacing: 10) {
                        HStack(spacing: 10) {
                            Button { move(-1) } label: {
                                Image(systemName:"chevron.left").frame(width:48,height:48)
                                    .slGlass(in: Circle(), style: .home, interactive: true)
                            }.buttonStyle(SoftPress(fade: false)).disabled(index == 0).accessibilityLabel("上一题")
                            if graded == nil {
                                MainButton(title:"提交作答",icon:"checkmark") {
                                    guard let result = model.grade(q,answer.wrappedValue) else { return }
                                    model.progress.practice.insert(result,at:0)
                                    graded = result
                                    DispatchQueue.main.async { withAnimation { proxy.scrollTo("review",anchor:.center) } }
                                }.disabled(!answer.wrappedValue.answered).accessibilityIdentifier("submit")
                            } else {
                                MainButton(title:index+1 == questions.count ? "从头练习" : "下一题",icon:"arrow.right") { move(index+1 == questions.count ? -index : 1) }
                            }
                            Button { move(1) } label: {
                                Image(systemName:"chevron.right").frame(width:48,height:48)
                                    .slGlass(in: Circle(), style: .home, interactive: true)
                            }.buttonStyle(SoftPress(fade: false)).disabled(index+1 == questions.count).accessibilityLabel("下一题")
                        }
                    }
                    .padding(.horizontal,16).padding(.bottom,6)
                }
            }
        } else { ContentUnavailableView("暂无题目",systemImage:"book") }
    }

    private func move(_ offset: Int) {
        let destination = index + offset
        if let graded { model.progress.drafts.removeValue(forKey:graded.question) }
        graded = nil
        added = false
        if fixed == nil { model.progress.positions[subject] = destination }
        else { localIndex = destination }
    }
}

struct Mistakes: View {
    @EnvironmentObject private var model: Learning
    @State private var query = ""
    var body: some View {
        let items = model.errors.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
        List {
            if !items.isEmpty {
                NavigationLink { Practice(fixed:items.map(\.id)) } label: {
                    Label("重新练习这 \(items.count) 道题",systemImage:"arrow.clockwise").font(.headline)
                }
                ForEach(items) { q in
                    NavigationLink { Practice(fixed:[q.id]) } label: {
                        VStack(alignment:.leading,spacing:8) {
                            Text(model.seed.subject(q.subject) + " · " + q.typeTitle).font(.caption).foregroundStyle(.secondary)
                            Text(q.text).lineLimit(3)
                        }.padding(.vertical,6)
                    }
                }
            }
        }.searchable(text:$query,prompt:"搜索错题")
            .overlay { if items.isEmpty { ContentUnavailableView("没有匹配的错题",systemImage:"bookmark",description:Text("错答和手动标记的题目会保存在这里。")) } }
            .scrollContentBackground(.hidden)
    }
}
