import SwiftUI

struct Exams: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.colorScheme) private var scheme
    @Binding var subject: Int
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
                    VStack(spacing: 20) {
                        SLStudyCard(cornerRadius: 26, padding: 24) {
                            VStack(spacing: 14) {
                                Text("上一科已交卷")
                                    .font(.subheadline)
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                SLSubjectGlyph(subjectCode: study.seed.subjectCode(part.subject), size: 48)
                                Text(study.seed.subject(part.subject))
                                    .font(.title.bold())
                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                Text("\(part.count) 道题 · \(part.minutes) 分钟 · \(part.points) 分")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        MainButton(title: "开始下一科", icon: "play.fill", action: study.startNextSection)
                        Button("提前结束整卷", role: .destructive) { endEarly = true }
                            .frame(height: 44)
                    }
                    .padding(24)
                    .confirmationDialog("其余题目按未作答处理", isPresented: $endEarly, titleVisibility: .visible) {
                        Button("结束整卷", role: .destructive) {
                            study.finishExam()
                            presentReport = study.progress.exam == nil
                        }
                    }
                } else {
                    exam(paper, q)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        SLStudyCard(cornerRadius: 24, padding: 18) {
                            VStack(alignment: .leading, spacing: 16) {
                                HStack {
                                    Text("新建模拟卷")
                                        .font(.headline)
                                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                    Spacer()
                                    SLCore500Glyph(size: 32, tint: SLStudyPalette.ink(for: scheme))
                                }

                                SLStudySegmented(
                                    options: [(false, "自由组卷"), (true, "四科 · 500 分")],
                                    selection: $standard
                                )

                                SLStudyInset(cornerRadius: 18, padding: 14) {
                                    VStack(spacing: 12) {
                                        if !standard {
                                            HStack {
                                                Text("科目")
                                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                                Spacer()
                                                SubjectMenu(value: $subject, all: true)
                                            }
                                            SLStudyDivider()
                                        }
                                        Stepper("每科最多 \(limit) 题", value: $limit, in: 1...100)
                                        if !standard {
                                            SLStudyDivider()
                                            Stepper("考试时长 \(minutes) 分钟", value: $minutes, in: 5...300, step: 5)
                                        }
                                    }
                                }

                                Text(standard
                                     ? "政治、英语各 60 分钟，高数、信息各 90 分钟。分科计时，交卷后锁定，四科按 100、100、150、150 分等权折算科内各题。"
                                     : "从当前题库随机抽题，按题目分值合计。主观题交卷后可对照答案自评。")
                                    .font(.caption)
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            }
                        }

                        MainButton(title: "开始模考", icon: "timer", action: create)
                            .accessibilityIdentifier("begin-exam")

                        if !study.progress.exams.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("历次模考")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                    .padding(.horizontal, 6)

                                SLStudyCard(cornerRadius: 22, padding: 0) {
                                    VStack(spacing: 0) {
                                        ForEach(Array(study.progress.exams.enumerated()), id: \.element.id) { idx, p in
                                            if idx > 0 { SLStudyDivider(horizontalInset: 16) }
                                            NavigationLink { Report(id: p.id) } label: {
                                                HStack {
                                                    VStack(alignment: .leading, spacing: 4) {
                                                        Text(p.title)
                                                            .font(.subheadline.weight(.semibold))
                                                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                                        Text(p.summary)
                                                            .font(.caption.monospacedDigit())
                                                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                                    }
                                                    Spacer()
                                                    Image(systemName: "chevron.right")
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(SLStudyPalette.tertiaryInk(for: scheme))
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
                    }
                    .padding(20)
                }
            }
        }
        .confirmationDialog(
            study.progress.exam?.more == true ? "提交本学科后将不能返回修改" : "交卷后可以查看答案和解析",
            isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("确认交卷") { finish() }
        }
        .navigationDestination(isPresented: $presentReport) {
            if let p = study.progress.exams.first { Report(id: p.id) }
        }
    }

    private func create() {
        if standard { study.startStandardExam(limit: limit); return }
        let ids = study.seed.subjects.filter { subject == 0 || $0.id == subject }.flatMap { part in
            study.questions.filter { $0.subject == part.id }.shuffled().prefix(limit).map(\.id)
        }
        guard !ids.isEmpty else { return }
        let title = subject == 0 ? "四科综合" : study.seed.subject(subject)
        study.progress.exam = Paper(
            title: title + " · " + Date().formatted(date: .abbreviated, time: .shortened),
            ids: ids,
            deadline: Date().addingTimeInterval(TimeInterval(minutes * 60))
        )
    }

    private func finish() {
        study.submitSection()
        presentReport = study.progress.exam == nil
    }

    private func exam(_ paper: Paper, _ q: Question) -> some View {
        let subjectTint = SLStudyPalette.subjectColor(id: q.subject)
        let selection = Binding<Response>(
            get: { study.progress.exam?.answers[q.id] ?? Response() },
            set: { study.progress.exam?.answers[q.id] = $0 }
        )
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    SLStudyPill {
                        HStack(spacing: 6) {
                            Circle().fill(subjectTint).frame(width: 7, height: 7)
                            Text(study.seed.subject(q.subject)).font(.subheadline.weight(.semibold))
                        }
                    }
                    Spacer()
                    Text(paper.deadline, style: .timer)
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                        .fixedSize()
                        .foregroundStyle(subjectTint)
                    Button { confirm = true } label: {
                        Text("交卷")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule())
                    }
                    .buttonStyle(SLObsidianPressStyle())
                }

                ProgressView(
                    value: Double(paper.range.filter { paper.answers[paper.ids[$0]]?.answered == true }.count),
                    total: Double(paper.range.count)
                )
                .tint(subjectTint)

                AnswerForm(question: q, answer: selection).id(q.id)

                SLStudyCard(cornerRadius: 22, padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("答题卡")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 8)], spacing: 9) {
                            ForEach(paper.range, id: \.self) { i in
                                let done = paper.answers[paper.ids[i]]?.answered == true
                                let current = i == paper.index
                                Button { study.progress.exam?.index = i } label: {
                                    Text("\(i + 1 - paper.range.lowerBound)")
                                        .font(.subheadline.monospacedDigit().bold())
                                        .foregroundStyle(current ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                                        .frame(maxWidth: .infinity, minHeight: 44)
                                        .background {
                                            let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            shape.fill(
                                                current
                                                    ? SLStudyPalette.primaryFill(for: scheme)
                                                    : (done ? subjectTint.opacity(scheme == .dark ? 0.28 : 0.18) : (scheme == .dark ? SLStudyPalette.darkInsetFill() : SLMistPalette.insetFill))
                                            )
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .id(paper.index)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            SLStudyActionBar {
                HStack {
                    Button { study.progress.exam?.index = paper.index - 1 } label: {
                        Text("上一题").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .disabled(paper.index == paper.range.lowerBound)
                    Spacer()
                    Text("\(paper.index + 1 - paper.range.lowerBound) / \(paper.range.count)")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    Spacer()
                    if paper.index + 1 == paper.range.upperBound {
                        Button { confirm = true } label: {
                            Text("交卷").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                    } else {
                        Button { study.progress.exam?.index = paper.index + 1 } label: {
                            Text("下一题").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }
                .font(.headline)
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                .padding(.horizontal, 14)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 6)
        }
        .task(id: paper.deadline) {
            let seconds = paper.deadline.timeIntervalSinceNow
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            if !Task.isCancelled, study.progress.exam?.id == paper.id { finish() }
        }
    }
}

struct Report: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.colorScheme) private var scheme
    let id: UUID

    var body: some View {
        if let paper = study.progress.exams.first(where: { $0.id == id }) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(paper.title)
                            .font(.subheadline)
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        Text(paper.summary)
                            .font(.title2.bold())
                            .monospacedDigit()
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    }
                    .padding(.vertical, 4)
                    .slStudyRowSurface()

                    ForEach(paper.sections, id: \.start) { section in
                        LabeledContent(
                            study.seed.subject(section.subject),
                            value: String(format: "%.1f / %d", paper.subtotal(section), section.points)
                        )
                        .slStudyRowSurface()
                    }
                }
                Section("逐题复盘") {
                    ForEach(paper.results) { result in
                        if let q = study.question(result.question) {
                            DisclosureGroup {
                                AnswerForm(question: q, answer: .constant(result.response), locked: true)
                                ReviewAnswer(q: q, result: result) { score in
                                    guard let i = study.progress.exams.firstIndex(where: { $0.id == id }),
                                          let j = paper.results.firstIndex(where: { $0.id == result.id }) else { return }
                                    var updated = result
                                    updated.score = score
                                    updated.status = score == updated.total ? "correct" : score == 0 ? "wrong" : "partial"
                                    study.progress.exams[i].results[j] = updated
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(result.label)
                                        .font(.caption.bold())
                                        .foregroundStyle(result.status == "wrong" ? SLStudyPalette.warning(for: scheme) : SLStudyPalette.accent(for: scheme))
                                    Text(q.text).lineLimit(2)
                                }
                            }
                            .slStudyRowSurface()
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .slStudyBackdrop(.studioPaper)
            .navigationTitle("模考报告")
        }
    }
}

struct History: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.colorScheme) private var scheme
    @State private var segment = 0

    var body: some View {
        List {
            SLStudySegmented(
                options: [
                    (0, "答题 \(study.progress.practice.count)"),
                    (1, "背卡 \(study.progress.ratings.count)"),
                    (2, "模考 \(study.progress.exams.count)")
                ],
                selection: $segment
            )
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
            .listRowBackground(Color.clear)

            switch segment {
            case 0:
                if study.progress.practice.isEmpty { empty("答题", route: "/practice") }
                ForEach(study.progress.practice) { r in
                    if let q = study.question(r.question) {
                        NavigationLink {
                            ScrollView {
                                VStack(spacing: 18) {
                                    AnswerForm(question: q, answer: .constant(r.response), locked: true)
                                    ReviewAnswer(q: q, result: r) { score in
                                        if let i = study.progress.practice.firstIndex(where: { $0.id == r.id }) {
                                            var next = r
                                            next.score = score
                                            next.status = score == next.total ? "correct" : score == 0 ? "wrong" : "partial"
                                            study.progress.practice[i] = next
                                        }
                                    }
                                    NavigationLink("再做一次") { Practice(fixed: [q.id]) }
                                }
                                .padding(20)
                            }
                            .slStudyBackdrop(.studioPaper)
                            .navigationTitle("答题详情")
                        } label: { row(q.text, r.label, r.date, tint: SLStudyPalette.subjectColor(id: q.subject)) }
                            .slStudyRowSurface()
                    }
                }
            case 1:
                if study.progress.ratings.isEmpty { empty("背卡", route: "/flashcards") }
                ForEach(study.progress.ratings.reversed()) { r in
                    let card = study.cards.first { $0.id == r.card }
                    DisclosureGroup {
                        StudyText(card?.back_md ?? "卡片已删除")
                        Text("下次复习 " + r.due.formatted()).font(.footnote)
                    } label: {
                        row(
                            card?.front_md ?? "复习记录",
                            Rating.labels[r.rating - 1],
                            r.date,
                            tint: SLStudyPalette.accent(for: scheme)
                        )
                    }
                    .slStudyRowSurface()
                }
            default:
                if study.progress.exams.isEmpty { empty("模考", route: "/mock-exam") }
                ForEach(study.progress.exams) { p in
                    NavigationLink { Report(id: p.id) } label: {
                        row(p.title, p.summary, p.submitted ?? p.deadline, tint: SLStudyPalette.accent(for: scheme))
                    }
                    .slStudyRowSurface()
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func empty(_ name: String, route: String) -> some View {
        NavigationLink("还没有\(name)记录，去\(name)", value: route)
            .slStudyRowSurface()
    }

    private func row(_ title: String, _ detail: String, _ date: Date, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(detail).bold().foregroundStyle(tint)
                Spacer()
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            }
            .font(.caption)
            Text(title).lineLimit(2)
        }
        .padding(.vertical, 7)
    }
}
