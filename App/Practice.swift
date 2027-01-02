import SwiftUI

struct AnswerForm: View {
    let question: Question
    @Binding var answer: Response
    var locked = false
    @Environment(\.colorScheme) private var scheme

    private var subjectColor: Color {
        SLStudyPalette.subjectColor(id: question.subject)
    }

    var body: some View {
        SLStudyCard(cornerRadius: 24, padding: 18) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    Text(question.typeTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(subjectColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(subjectColor.opacity(scheme == .dark ? 0.18 : 0.12), in: Capsule())
                    if let tag = question.tags.first {
                        Text(tag)
                            .lineLimit(1)
                            .font(.caption)
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    }
                    Spacer()
                }

                StudyText(question.text, heading: true)

                if question.choices.isEmpty {
                    ForEach(0..<question.blanks, id: \.self) { index in
                        SLStudyInset(cornerRadius: 16, padding: 12) {
                            TextField(question.subjective ? "写下解题步骤或答案" : "填写第 \(index + 1) 空", text: word(index), axis: .vertical)
                                .lineLimit(question.subjective ? 5...16 : 1...5)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .disabled(locked)
                                .accessibilityIdentifier("input-\(index)")
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(question.choices.keys.sorted(), id: \.self) { key in
                            let selected = answer.choices.contains(key)
                            Button {
                                if question.type == "multiple" {
                                    if selected { answer.choices.removeAll { $0 == key } }
                                    else { answer.choices.append(key) }
                                } else {
                                    answer.choices = [key]
                                }
                            } label: {
                                HStack(alignment: .center, spacing: 14) {
                                    Text(key)
                                        .font(.subheadline.weight(.semibold))
                                        .frame(width: 30, height: 30)
                                        .foregroundStyle(selected ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                                        .background(
                                            selected
                                                ? SLStudyPalette.primaryFill(for: scheme)
                                                : (scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey),
                                            in: Circle()
                                        )
                                    StudyText(question.choices[key] ?? "")
                                        .allowsHitTesting(false)
                                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background {
                                    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    shape
                                        .fill(
                                            selected
                                                ? (scheme == .dark ? Color.white.opacity(0.14) : SLMistPalette.obsidian.opacity(0.08))
                                                : (scheme == .dark ? SLStudyPalette.darkInsetFill() : SLMistPalette.insetFill)
                                        )
                                        .overlay {
                                            shape.strokeBorder(
                                                selected
                                                    ? SLStudyPalette.primaryFill(for: scheme).opacity(0.75)
                                                    : (scheme == .dark ? SLStudyPalette.darkStroke() : SLMistPalette.insetDivider),
                                                lineWidth: selected ? 1.25 : 0.75
                                            )
                                        }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(SLObsidianPressStyle())
                            .disabled(locked)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("answer-" + key)
                        }
                    }
                }
            }
        }
    }

    private func word(_ i: Int) -> Binding<String> {
        Binding(get: { answer.words.indices.contains(i) ? answer.words[i] : "" }, set: { text in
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SLStudyCard(cornerRadius: 22, padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(result.label)
                        .font(.headline)
                        .foregroundStyle(result.status == "wrong" ? SLStudyPalette.warning(for: scheme) : SLStudyPalette.accent(for: scheme))
                    Spacer()
                    if result.status != "pending_review" {
                        Text(String(format: "%.1f / %.1f 分", result.score, result.total))
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    }
                }
                SLStudyDivider()
                Text("参考答案")
                    .font(.subheadline.bold())
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                StudyText(q.solution)
                if !q.why.isEmpty {
                    SLStudyInset(cornerRadius: 16, padding: 12) {
                        StudyText(q.why)
                    }
                }
                ForEach(q.rubric.indices, id: \.self) { i in
                    let point = q.rubric[i]
                    Text("\(point.keyword) · \(Int(point.score)) 分\n" + point.description)
                        .font(.callout)
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }
                if q.subjective, result.status != "unanswered", let mark {
                    Menu {
                        ForEach(0...Int(result.total), id: \.self) { n in Button("\(n) 分") { mark(Double(n)) } }
                    } label: {
                        SLStudyPill {
                            Label("按参考答案自评", systemImage: "pencil.and.list.clipboard")
                        }
                    }
                }
            }
        }
    }
}

struct Practice: View {
    @EnvironmentObject private var model: Learning
    var fixed: [Int]? = nil
    @State private var localIndex = 0

    var body: some View {
        let subject = model.progress.subject
        let questions = fixed?.compactMap { model.question($0) } ?? model.questions.filter { $0.subject == subject }
        let position = fixed == nil ? (model.progress.positions[subject] ?? 0) : localIndex
        let index = min(questions.count - 1, max(0, position))
        if questions.indices.contains(index) {
            let q = questions[index]
            PracticeQuestion(q: q, index: index, count: questions.count, fixed: fixed != nil,
                             answer: model.progress.drafts[q.id] ?? Response()) { destination in
                if fixed == nil { model.progress.positions[subject] = destination }
                else { localIndex = destination }
            }
            .id(q.id)
        } else {
            ContentUnavailableView("暂无题目", systemImage: "book")
        }
    }
}

private struct PracticeQuestion: View {
    @EnvironmentObject private var model: Learning
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    let q: Question
    let index: Int
    let count: Int
    let fixed: Bool
    @State var answer: Response
    let move: (Int) -> Void
    @State private var graded: ResultItem?
    @State private var added = false

    var body: some View {
        let subjectTint = SLStudyPalette.subjectColor(id: q.subject)
        let marked = model.progress.bookmarked.contains(q.id)
        let last = index + 1 == count
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        if !fixed {
                            SubjectMenu(value: $model.progress.subject)
                        } else {
                            SLStudyPill {
                                HStack(spacing: 6) {
                                    Circle().fill(subjectTint).frame(width: 7, height: 7)
                                    Text(model.seed.subject(q.subject)).font(.subheadline.weight(.semibold))
                                }
                            }
                        }
                        Spacer()
                        Text("\(index + 1) / \(count)")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        Button {
                            if marked { model.progress.bookmarked.remove(q.id) }
                            else { model.progress.bookmarked.insert(q.id) }
                        } label: {
                            Image(systemName: marked ? "bookmark.fill" : "bookmark")
                                .foregroundStyle(marked ? subjectTint : SLStudyPalette.ink(for: scheme))
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(marked ? "取消错题标记" : "标记到错题本")
                        .accessibilityAddTraits(marked ? .isSelected : [])
                    }

                    ProgressView(value: Double(index + 1), total: Double(count))
                        .tint(subjectTint)

                    AnswerForm(question: q, answer: $answer, locked: graded != nil)

                    if let result = graded {
                        ReviewAnswer(q: q, result: result) { score in
                            if let i = model.progress.practice.firstIndex(where: { $0.id == result.id }) {
                                var next = result
                                next.score = score
                                next.status = score == next.total ? "correct" : score == 0 ? "wrong" : "partial"
                                model.progress.practice[i] = next
                                graded = next
                            }
                        }
                        .id("review")

                        Button {
                            model.progress.cards.insert(
                                Card(
                                    id: (model.progress.cards.map(\.id).min() ?? 0) - 1,
                                    subject_id: q.subject,
                                    front_md: q.text,
                                    back_md: q.solution + "\n" + q.why,
                                    mnemonic_hint: ""
                                ),
                                at: 0
                            )
                            added = true
                        } label: {
                            SLStudyPill {
                                Label(added ? "已加入背卡" : "制成背卡", systemImage: added ? "checkmark" : "rectangle.stack.badge.plus")
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(added)
                    }
                }
                .padding(20)
                .id("question")
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: answer.choices) { _, _ in saveDraft() }
            .task(id: answer.words) {
                guard q.choices.isEmpty else { return }
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { saveDraft() }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active { saveDraft() }
            }
            .onDisappear { saveDraft() }
            .onChange(of: graded?.id) { _, _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    proxy.scrollTo(graded == nil ? "question" : "review", anchor: .top)
                }
            }
            .safeAreaInset(edge: .bottom) {
                SLStudyActionBar {
                    HStack(spacing: 10) {
                        Button { move(index - 1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                .frame(width: 44, height: 44)
                                .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                        }
                        .buttonStyle(SLObsidianPressStyle())
                        .disabled(index == 0)
                        .opacity(index == 0 ? 0.35 : 1)
                        .accessibilityLabel("上一题")

                        if graded == nil {
                            MainButton(title: "提交作答", icon: "checkmark") {
                                guard let result = model.grade(q, answer) else { return }
                                graded = result
                                var progress = model.progress
                                progress.drafts.removeValue(forKey: q.id)
                                progress.practice.insert(result, at: 0)
                                model.progress = progress
                            }
                            .disabled(!answer.answered)
                            .accessibilityIdentifier("submit")
                            Button { move(index + 1) } label: {
                                Image(systemName: "chevron.right")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                    .frame(width: 44, height: 44)
                                    .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                            }
                            .buttonStyle(SLObsidianPressStyle())
                            .disabled(last)
                            .opacity(last ? 0.35 : 1)
                            .accessibilityLabel("下一题")
                        } else if last && fixed {
                            MainButton(title: "完成练习", icon: "checkmark") { dismiss() }
                        } else {
                            MainButton(title: last ? "从头练习" : "下一题", icon: "arrow.right") {
                                if count == 1 {
                                    graded = nil
                                    answer = Response()
                                } else {
                                    move(last ? 0 : index + 1)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
            }
        }
    }

    // Learning saves the entire progress file on mutation. Coalesce typing, but flush on exit.
    private func saveDraft() {
        guard graded == nil else { return }
        let saved = model.progress.drafts[q.id] ?? Response()
        if answer.words != saved.words || answer.choices != saved.choices {
            model.progress.drafts[q.id] = answer.answered ? answer : nil
        }
    }
}

struct Mistakes: View {
    @EnvironmentObject private var model: Learning
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""
    @Binding var subjectFilter: Int
    @State private var retry: [Int]?

    var body: some View {
        let allErrors = model.errors
        let scopedErrors = subjectFilter == 0 ? allErrors : allErrors.filter { $0.subject == subjectFilter }
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let items = keyword.isEmpty ? scopedErrors : scopedErrors.filter { $0.text.localizedCaseInsensitiveContains(keyword) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SubjectMenu(value: $subjectFilter, all: true)
                    Spacer()
                    Text("\(items.count) 道错题")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }
                if items.isEmpty {
                    ContentUnavailableView(
                        scopedErrors.isEmpty ? "还没有错题" : "没有匹配的错题",
                        systemImage: "bookmark",
                        description: Text(scopedErrors.isEmpty ? "错答和手动标记的题目会保存在这里。" : "试试换一个关键词重新搜索。")
                    )
                    .padding(.top, 40)
                } else {
                    Button { retry = items.map(\.id) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.clockwise")
                                .font(.headline)
                            Text("重新练习这 \(items.count) 道错题")
                                .font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                        }
                        .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule())
                    }
                    .buttonStyle(SLObsidianPressStyle())

                    SLStudyCard(cornerRadius: 24, padding: 0) {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { idx, q in
                                if idx > 0 { SLStudyDivider(horizontalInset: 16) }
                                Button { retry = [q.id] } label: {
                                    HStack(alignment: .top, spacing: 12) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(SLStudyPalette.subjectColor(id: q.subject))
                                            .frame(width: 3, height: 34)
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(model.seed.subject(q.subject) + " · " + q.typeTitle)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(SLStudyPalette.subjectColor(id: q.subject))
                                            Text(q.text)
                                                .font(.subheadline)
                                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                                .lineLimit(3)
                                                .multilineTextAlignment(.leading)
                                        }
                                        Spacer(minLength: 8)
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(SLStudyPalette.tertiaryInk(for: scheme))
                                            .padding(.top, 4)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .slStudyBackdrop(.studioPaper)
        .accessibilityIdentifier("mistakes-view")
        .searchable(text: $query, prompt: "搜索错题")
        .navigationDestination(item: $retry) { ids in
            Practice(fixed: ids).navigationTitle("错题练习")
        }
    }
}
