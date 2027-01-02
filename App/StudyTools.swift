import SwiftUI
import UniformTypeIdentifiers

// MARK: - Knowledge (Notes / Chapters / Interactive 2D Map)

struct Knowledge: View {
    @Binding var scope: SLStudyScope
    @EnvironmentObject private var model: Learning
    @Environment(\.colorScheme) private var scheme
    @State private var subject: Int
    @State private var search = ""
    @State private var tab: Int
    @State private var editor: Article?
    @State private var expandedPocketSubjectID: Int? = nil
    @State private var selectedArticleID: Int? = nil
    @Namespace private var pocketNamespace
    @State private var showsList = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(initialTab: Int, scope: Binding<SLStudyScope>, showsList: Bool = false) {
        _scope = scope
        _tab = State(initialValue: initialTab)
        _showsList = State(initialValue: showsList)
        _subject = State(initialValue: scope.wrappedValue.subject)
    }

    private var trimmedSearch: String {
        search.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredNotes: [Article] {
        let keyword = trimmedSearch
        return model.articles.filter { entry in
            (subject == 0 || entry.subject_id == subject) &&
            (keyword.isEmpty || entry.title.localizedCaseInsensitiveContains(keyword) ||
             entry.raw_text_md.localizedCaseInsensitiveContains(keyword))
        }
    }

    private var filteredTopics: [Topic] {
        let keyword = trimmedSearch
        return model.seed.knowledge_nodes.filter { topic in
            (subject == 0 || topic.subject_id == subject) &&
            (keyword.isEmpty || topic.title.localizedCaseInsensitiveContains(keyword) ||
             topic.summary_md.localizedCaseInsensitiveContains(keyword))
        }
    }

    // Topic previews are read-only. Their IDs belong to the knowledge graph, not the note store.
    private var pocketEntries: [Article] {
        guard tab == 1 else { return filteredNotes }
        return filteredTopics.map(\.pocketArticle)
    }

    private var pocketGroups: [SLNotePocketGroup] {
        guard tab != 2, trimmedSearch.isEmpty, !showsList else { return [] }
        return SLNotePocketGroup.grouped(pocketEntries, seed: model.seed, isTopic: tab == 1)
    }

    var body: some View {
        let groups = pocketGroups
        VStack(spacing: 6) {
            knowledgeToolbar
            if tab == 2 {
                SLKnowledgeMap(subject: $subject, query: trimmedSearch,
                               layout: SLKnowledgeLayout(seed: model.seed, subjectID: max(0, subject)))
                    .padding(.horizontal, 16)
            } else {
                ScrollView {
                    if !groups.isEmpty {
                        SLNotePocketShelfView(
                            groups: groups,
                            expandedSubjectID: $expandedPocketSubjectID,
                            zoomNamespace: pocketNamespace,
                            onOpenArticle: { selectedArticleID = $0.id }
                        )
                        .padding(.vertical, 18)
                    } else if tab == 0 {
                        notesList.padding(.horizontal, 18)
                    } else {
                        chaptersList.padding(.horizontal, 18)
                    }
                }
                .id(tab)
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .padding(.vertical, 8)
        .background {
            if !groups.isEmpty {
                Canvas { context, size in
                    var dots = Path()
                    for x in stride(from: CGFloat(6), to: size.width, by: 12) {
                        for y in stride(from: CGFloat(6), to: size.height, by: 12) {
                            dots.addEllipse(in: CGRect(x: x, y: y, width: 1, height: 1))
                        }
                    }
                    context.fill(dots, with: .color(.primary.opacity(0.085)))
                }
                .background(scheme == .dark ? Color(white: 0.065) : Color(red: 0.966, green: 0.957, blue: 0.95))
                .ignoresSafeArea()
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: Text(tab == 0 ? "搜索笔记标题或正文" : "搜索专题或内容"))
        .slStudyDepth(covered: selectedArticleID != nil)
        .navigationDestination(item: $selectedArticleID) { articleID in
            SLArticleReader(id: articleID, isTopic: tab == 1)
                .modifier(SLStudyZoomDestinationModifier(source: groups.zoomSource(for: articleID), namespace: pocketNamespace))
        }
        .onChange(of: subject) { _, next in
            expandedPocketSubjectID = nil
            scope.subject = max(0, next)
        }
        .onChange(of: search) { _, _ in expandedPocketSubjectID = nil }
        .onChange(of: tab) { _, next in
            expandedPocketSubjectID = nil
            if next != 0 && subject < 0 { subject = 0 }
            if next != 2 { scope.kind = next }
        }
        .sheet(item: $editor) { ArticleEditor(note: $0) }
    }

    private var knowledgeToolbar: some View {
        let tabs = ["笔记", "专题", "图谱"]
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            HStack(spacing: 0) {
                ForEach(tabs.indices, id: \.self) { index in
                    Button {
                        tab = index
                    } label: {
                        Text(tabs[index])
                            .font(.subheadline.weight(tab == index ? .semibold : .regular))
                            .foregroundStyle(Color.primary.opacity(tab == index ? 1 : 0.52))
                            .frame(minWidth: 44, minHeight: 44)
                            .overlay(alignment: .bottom) {
                                if tab == index { Capsule().frame(width: 15, height: 2) }
                            }
                    }
                    .accessibilityAddTraits(tab == index ? .isSelected : [])
                }
            }
            if tab != 2 {
                HStack(spacing: 0) {
                    Spacer(minLength: 4)
                    Menu {
                        Picker("科目", selection: $subject) {
                            Text("全部科目").tag(0)
                            if tab == 0 { Text("自建").tag(-1) }
                            ForEach(model.seed.subjects) { entry in
                                Text(entry.name).tag(entry.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(subject == 0 ? "全部" : SLStudyHallSnapshot.shortSubjectName(for: subject))
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .font(.caption.weight(.medium))
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("subject")
                    if trimmedSearch.isEmpty {
                        Button {
                            expandedPocketSubjectID = nil
                            showsList.toggle()
                        } label: {
                            Image(systemName: showsList ? "square.grid.2x2" : "list.bullet")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(showsList ? "显示档案袋" : "显示完整列表")
                        .accessibilityIdentifier("knowledge-layout")
                    }
                    if tab == 0 {
                        Button {
                            let id = (model.progress.notes.map(\.id).min() ?? 0) - 1
                            let defaultSubject = expandedPocketSubjectID ?? (subject == 0 ? 1 : subject)
                            editor = Article(id: id, subject_id: defaultSubject,
                                             title: "", raw_text_md: "")
                        } label: {
                            Image(systemName: "plus").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("新建笔记")
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12)
    }


    private var notesList: some View {
        let items = filteredNotes
        return Group {
            if items.isEmpty {
                ContentUnavailableView("没有匹配的笔记", systemImage: "doc.text")
                    .padding(.top, 36)
            } else {
                SLStudyCard(cornerRadius: 24, padding: 0) {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 { SLStudyDivider(horizontalInset: 16) }
                            Button {
                                selectedArticleID = entry.id
                            } label: {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(SLStudyPalette.subjectColor(id: entry.subject_id))
                                        .frame(width: 3, height: 32)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(model.seed.subject(entry.subject_id))
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(SLStudyPalette.subjectColor(id: entry.subject_id))
                                        Text(entry.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(SLStudyPalette.tertiaryInk(for: scheme))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var chaptersList: some View {
        let topics = filteredTopics
        return SLStudyCard(cornerRadius: 24, padding: 0) {
            LazyVStack(spacing: 0) {
                if topics.isEmpty {
                    ContentUnavailableView("没有匹配的专题", systemImage: "text.magnifyingglass")
                }
                ForEach(Array(topics.enumerated()), id: \.element.id) { idx, topic in
                    if idx > 0 { SLStudyDivider(horizontalInset: 16) }
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 10) {
                            StudyText(topic.summary_md)
                            SLRelatedPractice(id: topic.id)
                        }
                        .padding(.top, 8)
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(SLStudyPalette.subjectColor(id: topic.subject_id))
                                .frame(width: topic.parent_id == nil ? 8 : 5, height: topic.parent_id == nil ? 8 : 5)
                            Text(topic.title)
                                .font(topic.parent_id == nil ? .subheadline.weight(.semibold) : .subheadline)
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                .padding(.leading, topic.parent_id == nil ? 0 : 8)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                }
            }
        }
    }
}

private struct SLRelatedPractice: View {
    let id: Int
    @EnvironmentObject private var model: Learning

    var body: some View {
        let pool = model.questions.filter { $0.node == id }.map(\.id)
        if !pool.isEmpty {
            NavigationLink { Practice(fixed: pool) } label: {
                SLStudyPill {
                    Label("练习相关题目 · \(pool.count)", systemImage: "pencil")
                }
            }
            .buttonStyle(.plain)
        }
    }
}

struct SLArticleReader: View {
    let id: Int
    let isTopic: Bool
    @EnvironmentObject private var model: Learning
    @Environment(\.colorScheme) private var scheme
    @State private var editor: Article?

    var body: some View {
        if let entry = isTopic ? model.seed.knowledge_nodes.first(where: { $0.id == id })?.pocketArticle
                               : model.articles.first(where: { $0.id == id }) {
            reader(entry)
        } else {
            ContentUnavailableView("内容已移除", systemImage: "doc")
        }
    }

    private func reader(_ entry: Article) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(entry.title)
                    .font(.title2.bold())
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                SLStudyCard(cornerRadius: 22, padding: 18) {
                    StudyText(entry.raw_text_md.replacingOccurrences(of: "## ", with: "").replacingOccurrences(of: "# ", with: ""))
                }
                if let node = entry.node_id { SLRelatedPractice(id: node) }
                if !isTopic && entry.id < 0 {
                    Button { editor = entry } label: {
                        SLStudyPill { Label("编辑笔记", systemImage: "pencil") }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .slStudyBackdrop(.studioPaper)
        .navigationTitle(model.seed.subject(entry.subject_id))
        .accessibilityIdentifier("article-detail-view")
        .sheet(item: $editor) { ArticleEditor(note: $0) }
    }
}

extension Topic {
    var pocketArticle: Article {
        Article(id: id, subject_id: subject_id, title: title, raw_text_md: summary_md, node_id: id)
    }
}

private extension Array where Element == SLNotePocketGroup {
    func zoomSource(for articleID: Int) -> String? {
        first { group in group.previewArticles.contains { $0.id == articleID } }
            .map { SLStudyScope.pocket($0.subjectID) }
    }
}

struct SLHallPocketGallery: View {
    let snapshot: SLStudyHallSnapshot
    let focusedItem: SLGlassArchiveItem
    @Binding var subject: Int
    @Binding var kind: Int
    @Binding var expanded: Int?
    let zoomNamespace: Namespace.ID
    let onOpenSubjectModule: (String, Int, String) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var learning: Learning
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Int?

    private var topics: Bool { kind == 1 }
    private var listRoute: String { topics ? "/knowledge/topics" : "/knowledge/notes" }
    private var listTitle: String {
        let scope = subject == 0 ? "全部学科" : SLStudyHallSnapshot.shortSubjectName(for: subject)
        return scope + (topics ? "专题" : "笔记")
    }
    private var groups: [SLNotePocketGroup] { topics ? snapshot.topicPocketGroups : snapshot.notePocketGroups }
    private var accent: Color { SLArchiveOpticalPalette.lightColor(.practice) }

    var body: some View {
        GeometryReader { geo in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    galleryHeader.zIndex(2)
                    subjectLens.zIndex(2)
                    Spacer(minLength: 0)
                    SLNotePocketShelfView(
                        groups: groups,
                        expandedSubjectID: $expanded,
                        appearance: .archiveHall,
                        moduleMetrics: snapshot.subjectMetricsByModule[focusedItem.kind] ?? [:],
                        highlightedSubjectID: subject == 0 ? focusedItem.fixedSubjectID : subject,
                        hasActiveSpotlightScope: subject > 0 || focusedItem.fixedSubjectID != nil,
                        zoomNamespace: zoomNamespace
                    ) { article in
                        selection = article.id
                    }
                    .id(kind)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            moduleAction
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background {
                    let tone = SLArchiveOpticalPalette.voidBottom
                    LinearGradient(colors: [.clear, tone, tone], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                }
        }
        .background {
            SLHallBackdrop()
            let lightX = subject == 0 ? 0.5 : CGFloat(2 * subject + 1) / 10
            RadialGradient(colors: [accent.opacity(0.15), .clear],
                           center: UnitPoint(x: lightX, y: 0.12), startRadius: 0, endRadius: 280)
                .animation(reduceMotion ? nil : SLStudyMotion.settle, value: subject)
        }
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(SLArchiveOpticalPalette.voidTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hall-pocket-gallery")
        .onChange(of: kind) { _, _ in expanded = nil }
        .onChange(of: expanded) { _, value in
            if let value, value > 0 { subject = value }
        }
        .slStudyDepth(covered: selection != nil)
        .navigationDestination(item: $selection) { id in
            SLArticleReader(id: id, isTopic: topics)
                .modifier(SLStudyZoomDestinationModifier(source: groups.zoomSource(for: id), namespace: zoomNamespace))
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var galleryHeader: some View {
        HStack(spacing: 8) {
            Text(focusedItem.code)
                .font(.subheadline.monospacedDigit().weight(.medium))
                .foregroundStyle(accent)
            Text(focusedItem.title)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityIdentifier("hall-module-title")
            Spacer(minLength: 0)
            SLHallLens(titles: ["笔记", "专题"], selection: $kind)
                .frame(width: 124)
                .accessibilityIdentifier("hall-pocket-kind")
            if focusedItem.kind != .notes {
                Button { onOpenSubjectModule(listRoute, subject, "hall-list") } label: {
                    Image(systemName: "list.bullet")
                        .frame(width: 44, height: 44)
                        .slGlass(in: Circle(), style: .clear, interactive: true)
                }
                .slArchiveZoomSource(id: "hall-list", in: zoomNamespace)
                .accessibilityLabel(listTitle)
                .accessibilityIdentifier("hall-knowledge-list")
            }
        }
        .padding(.horizontal, 4)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private var selectedSubject: Binding<Int> {
        Binding(get: { subject }, set: { next in
            let wasOpen = expanded == next
            subject = next
            expanded = next == 0 || wasOpen ? nil : next
        })
    }

    @ViewBuilder
    private var subjectLens: some View {
        let options = SLStudyHallSnapshot.subjectFilterOptions
        if dynamicTypeSize.isAccessibilitySize {
            Menu {
                Picker("学科", selection: selectedSubject) {
                    ForEach(options) { option in Text(option.title).tag(option.id) }
                }
            } label: {
                Label(SLStudyHallSnapshot.shortSubjectName(for: subject), systemImage: "chevron.down")
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .slGlass(in: Capsule(), style: .clear)
            }
            .accessibilityIdentifier("hall-subject-filter")
        } else {
            SLHallLens(titles: options.map { $0.id == 0 ? "全部" : $0.title }, selection: selectedSubject)
                .padding(.horizontal, 4)
                .accessibilityIdentifier("hall-subject-filter")
        }
    }

    private var listCount: String {
        if let group = groups.first(where: { $0.subjectID == subject }) { return group.countLabel }
        return topics ? "\(snapshot.nodeCount) 个专题" : "\(snapshot.noteCount) 篇笔记"
    }

    private var moduleAction: some View {
        let defaultSubject = focusedItem.kind == .practice ? learning.progress.subject : (focusedItem.fixedSubjectID ?? 0)
        let scope = subject == 0 ? defaultSubject : subject
        let metric = snapshot.subjectMetric(for: focusedItem.kind, subjectID: scope)
        let target = metric?.targetRoute ?? focusedItem.route
        let opensList = target == "/knowledge"
        let resumeExam = focusedItem.kind == .mockExam && snapshot.hasUnfinishedExam
        let title = opensList ? "查看\(listTitle)" : (metric?.quickActionTitle ?? focusedItem.ctaTitle)
        let summary = opensList ? listCount : (metric?.moduleBadge ?? focusedItem.metricSummary)
        let actionTitle = resumeExam ? "继续未交卷模考" : title
        let actionSummary = resumeExam ? focusedItem.metricSummary : summary
        return Button {
            let source = subject == 0 ? "hall-action" : SLStudyScope.pocket(subject)
            onOpenSubjectModule(opensList ? listRoute : target, scope, source)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(actionTitle)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .contentTransition(.interpolate)
                    Text(actionSummary)
                        .contentTransition(.numericText())
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(SLHallSmokedPocketPalette.secondaryInk)
                        .lineLimit(2)
                }
                .animation(reduceMotion ? nil : SLStudyMotion.settle, value: actionTitle)
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.headline)
                    .foregroundStyle(accent)
                    .frame(width: 40, height: 40)
                    .background(accent.opacity(0.12), in: Circle())
                    .overlay { Circle().strokeBorder(accent.opacity(0.4), lineWidth: 0.7) }
            }
            .padding(.leading, 20)
            .padding(.trailing, 10)
            .padding(.vertical, 10)
            .frame(minHeight: 62)
            .background(.white.opacity(0.06), in: Capsule())
            .slGlass(in: Capsule(), style: .clear, interactive: true)
            .contentShape(Capsule())
        }
        .slArchiveZoomSource(id: "hall-action", in: zoomNamespace)
        .accessibilityLabel(actionTitle)
        .accessibilityValue(actionSummary)
        .accessibilityIdentifier("hall-subject-module-open")
    }
}

struct SLHallLens: View {
    let titles: [String]
    @Binding var selection: Int
    @Namespace private var lens
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let accent = SLArchiveOpticalPalette.lightColor(.practice)
        HStack(spacing: 0) {
            ForEach(titles.indices, id: \.self) { index in
                let selected = selection == index
                Button {
                    if !selected { SLStudyHaptics.triggerSelection() }
                    selection = index
                } label: {
                    Text(titles[index])
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.white : SLHallSmokedPocketPalette.secondaryInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(LinearGradient(colors: [.white.opacity(0.23), accent.opacity(0.10),
                                                                  accent.opacity(0.24)],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .overlay {
                                        Capsule().strokeBorder(
                                            LinearGradient(colors: [.white.opacity(0.75), accent.opacity(0.24), accent],
                                                           startPoint: .topLeading, endPoint: .bottomTrailing),
                                            lineWidth: 0.85
                                        )
                                    }
                                    .shadow(color: accent.opacity(0.18), radius: 6, y: 2)
                                    .padding(.vertical, 3)
                                    .matchedGeometryEffect(id: "selection", in: lens)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .background(.white.opacity(0.055), in: Capsule())
        .slGlass(in: Capsule(), style: .clear)
        .animation(reduceMotion ? nil : SLStudyMotion.settle, value: selection)
        .accessibilityElement(children: .contain)
    }
}

struct ArticleEditor: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.dismiss) private var dismiss
    @State var note: Article

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                SubjectMenu(value: $note.subject_id, own: true)
                TextField("标题", text: $note.title).font(.title2.bold())
                SLStudyInset(cornerRadius: 18, padding: 10) {
                    TextEditor(text: $note.raw_text_md)
                        .scrollContentBackground(.hidden)
                }
            }
            .padding(20)
            .slStudyBackdrop(.studioPaper)
            .navigationTitle("知识笔记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let i = study.progress.notes.firstIndex(where: { $0.id == note.id }) {
                            study.progress.notes[i] = note
                        } else {
                            study.progress.notes.insert(note, at: 0)
                        }
                        dismiss()
                    }
                    .disabled(note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                              note.raw_text_md.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

// MARK: - Low-Frequency Pages (Unified Alabaster Backdrop & Surface)

struct Focus: View {
    @EnvironmentObject private var model: Learning
    @Environment(\.colorScheme) private var scheme
    @State private var minutes = 25

    var body: some View {
        let today = model.progress.practice.filter { Calendar.current.isDateInToday($0.date) }.count
        List {
            Section("今日") {
                ProgressView(value: Double(min(today, model.progress.goal)), total: Double(model.progress.goal)) {
                    Text("刷题 \(today) / \(model.progress.goal)")
                }
                .tint(SLStudyPalette.accent(for: scheme))
                .slStudyRowSurface()
                Stepper("每日目标 \(model.progress.goal) 题", value: $model.progress.goal, in: 1...500)
                    .slStudyRowSurface()
                LabeledContent("背卡", value: "\(model.progress.ratings.filter { Calendar.current.isDateInToday($0.date) }.count) 次")
                    .slStudyRowSurface()
                LabeledContent("完成专注", value: "\(model.progress.focusLog.filter { Calendar.current.isDateInToday($0) }.count) 次")
                    .slStudyRowSurface()
                NavigationLink("去刷题", value: "/practice")
                    .slStudyRowSurface()
            }
            Section("专注") {
                if let end = model.progress.focusEnd {
                    Text(end, style: .timer).monospacedDigit().font(.largeTitle.bold())
                        .slStudyRowSurface()
                    Button("结束本次专注", role: .destructive) { model.progress.focusEnd = nil }
                        .slStudyRowSurface()
                } else {
                    Stepper("\(minutes) 分钟", value: $minutes, in: 1...120)
                        .slStudyRowSurface()
                    Button("开始专注") { model.progress.focusEnd = Date().addingTimeInterval(Double(minutes * 60)) }
                        .slStudyRowSurface()
                }
            }
        }
        .scrollContentBackground(.hidden)
        .task(id: model.progress.focusEnd) {
            guard let end = model.progress.focusEnd else { return }
            if end > .now { try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow)) }
            if !Task.isCancelled && model.progress.focusEnd == end {
                model.progress.focusLog.append(end)
                model.progress.focusEnd = nil
            }
        }
    }
}

struct Schools: View {
    @EnvironmentObject private var study: Learning
    @Environment(\.colorScheme) private var scheme
    @State private var filter = ""
    @State private var targets = false

    var body: some View {
        List {
            Section {
                Toggle("仅看收藏", isOn: $targets)
                    .tint(SLStudyPalette.accent(for: scheme))
                    .slStudyRowSurface()
            } footer: {
                Text("内置院校、学费与分数线为参考样本。报考请以当年官方公告为准。")
            }
            ForEach(study.seed.schools.filter { school in
                (!targets || study.progress.targets.contains(school.id)) &&
                (filter.isEmpty || (school.name + school.city + school.majors_json.joined()).localizedCaseInsensitiveContains(filter))
            }) { school in
                NavigationLink {
                    List {
                        Section("参考样本") {
                            Text(school.city + " · " + school.tuition_note).slStudyRowSurface()
                            if let url = URL(string: school.official_url) {
                                Link("查看官网", destination: url).slStudyRowSurface()
                            }
                            let saved = study.progress.targets.contains(school.id)
                            Button(saved ? "取消收藏" : "收藏院校") {
                                if saved { study.progress.targets.remove(school.id) }
                                else { study.progress.targets.insert(school.id) }
                            }
                            .slStudyRowSurface()
                        }
                        Section("专业") {
                            ForEach(school.majors_json, id: \.self) { Text($0).slStudyRowSurface() }
                        }
                        Section("历年样本") {
                            ForEach(study.seed.score_lines.filter { $0.school_id == school.id }) { line in
                                LabeledContent("\(String(line.year)) · \(line.undergrad_major)", value: "\(Int(line.score)) / \(Int(line.max_score))")
                                    .slStudyRowSurface()
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .slStudyBackdrop(.studioPaper)
                    .navigationTitle(school.name)
                } label: { Text(school.name).padding(.vertical, 6) }
                    .slStudyRowSurface()
            }
        }
        .searchable(text: $filter, prompt: "搜索院校、城市、专业")
        .scrollContentBackground(.hidden)
    }
}

// MARK: - M4: 8-bit Information Encoding & Bit-Weight Model

struct SLByteEncoding: Equatable {
    let rawByte: UInt8

    init(unsigned: UInt8) {
        self.rawByte = unsigned
    }

    init(signed: Int8) {
        self.rawByte = UInt8(bitPattern: signed)
    }

    var unsignedValue: Int { Int(rawByte) }
    var signedValue: Int { Int(Int8(bitPattern: rawByte)) }
    var isMinInt8: Bool { rawByte == 0x80 }

    var binaryGrouped: String { Self.format8(rawByte) }
    var octalString: String { String(format: "%03o", rawByte) }
    var hexString: String { String(format: "0x%02X", rawByte) }

    /// 8-bit sign-magnitude representation (原码). `-128` (`0x80`) cannot be represented in 8-bit sign-magnitude.
    var signMagnitude: String {
        if isMinInt8 { return "不可表示" }
        if signedValue >= 0 { return Self.format8(rawByte) }
        let mag = UInt8(-signedValue)
        return Self.format8(0x80 | mag)
    }

    /// 8-bit ones' complement representation (反码). `-128` (`0x80`) cannot be represented in 8-bit ones' complement.
    var onesComplement: String {
        if isMinInt8 { return "不可表示" }
        if signedValue >= 0 { return Self.format8(rawByte) }
        let mag = UInt8(-signedValue)
        return Self.format8(0x80 | ((~mag) & 0x7F))
    }

    /// 8-bit two's complement representation (补码), identical to raw bit pattern.
    var twosComplement: String {
        Self.format8(rawByte)
    }

    var boundaryNote: String {
        switch signedValue {
        case -128:
            return "-128 (1000 0000) 是 8 位补码独有最小值：原码与反码仅覆盖 -127 ~ +127，无法表示 -128。"
        case 127:
            return "+127 (0111 1111) 是 8 位有符号最大值；再加 1 将溢出翻转至 -128 (1000 0000)。"
        case -1:
            return "-1 在 8 位补码中全为 1 (1111 1111)，反码为 1111 1110，原码为 1000 0001。"
        case 0:
            return "0 在补码中只有唯一编码 0000 0000（原码/反码存在 +0 与 -0 两种形式）。"
        case 1:
            return "正数 1 的原码、反码、补码完全一致，均为 0000 0001。"
        default:
            return "8 位无符号范围 0 ~ 255；有符号补码范围 -128 ~ +127（最高位权值 -128）。"
        }
    }

    static func format8(_ value: UInt8) -> String {
        let bits = (0..<8).reversed().map { (value & (1 << $0)) != 0 ? "1" : "0" }
        return bits[0..<4].joined() + " " + bits[4..<8].joined()
    }
}

struct BinaryLab: View {
    @Environment(\.colorScheme) private var scheme
    @State private var value: Int = 42
    @State private var showWeights = true
    @State private var signedWeights = false

    private var encoding: SLByteEncoding {
        SLByteEncoding(unsigned: UInt8(clamping: value))
    }

    private let presets: [(String, Int)] = [
        ("0", 0),
        ("1", 1),
        ("-1", 255),
        ("127", 127),
        ("-128", 128),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SLStudyCard(cornerRadius: 24, padding: 18) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            SLITGlyph(size: 40, tint: SLStudyPalette.itIntro)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("8 位二进制与编码模型")
                                    .font(.headline)
                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                Text("轻点任意位翻转 0 / 1，实时同步四进制与三码")
                                    .font(.caption)
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            }
                            Spacer()
                        }

                        // 8 interactive bit tiles
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                            ForEach((0..<8).reversed(), id: \.self) { i in
                                let on = (value & (1 << i)) != 0
                                let weightLabel = (i == 7 && signedWeights) ? "-128" : "\(1 << i)"
                                Button { value ^= (1 << i) } label: {
                                    VStack(spacing: 4) {
                                        Text(on ? "1" : "0")
                                            .font(.title2.monospacedDigit().bold())
                                        if showWeights {
                                            Text(weightLabel)
                                                .font(.caption2.monospacedDigit())
                                                .opacity(0.78)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 68)
                                    .foregroundStyle(on ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                                    .background(
                                        on ? SLStudyPalette.primaryFill(for: scheme) : (scheme == .dark ? SLStudyPalette.darkInsetFill() : SLMistPalette.insetFill),
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(
                                                i == 7 ? SLStudyPalette.itIntro.opacity(0.55) : .clear,
                                                lineWidth: 1
                                            )
                                    )
                                }
                                .buttonStyle(SLObsidianPressStyle())
                                .accessibilityLabel("第 \(i) 位，当前 \(on ? "1" : "0")，位权 \(weightLabel)")
                            }
                        }

                        Slider(value: Binding(get: { Double(value) }, set: { value = Int($0) }), in: 0...255, step: 1)
                            .tint(SLStudyPalette.itIntro)

                        // Boundary presets: 0 / 1 / -1 / 127 / -128
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(presets, id: \.0) { label, raw in
                                    let active = value == raw
                                    Button {
                                        value = raw
                                    } label: {
                                        Text(label)
                                            .font(.caption.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(active ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                                            .padding(.horizontal, 12)
                                            .frame(minHeight: 34)
                                            .background(
                                                active ? SLStudyPalette.primaryFill(for: scheme) : (scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey),
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("binary-preset-" + label)
                                }
                            }
                        }

                        HStack(spacing: 16) {
                            Toggle("位权标记", isOn: $showWeights)
                                .font(.caption)
                                .tint(SLStudyPalette.itIntro)
                            Toggle("符号位权 -128", isOn: $signedWeights)
                                .font(.caption)
                                .tint(SLStudyPalette.itIntro)
                                .disabled(!showWeights)
                        }
                    }
                }

                // Multi-base synchronized readout
                SLStudyCard(cornerRadius: 22, padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("进制同步")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        SLStudyInset(cornerRadius: 16, padding: 12) {
                            VStack(spacing: 8) {
                                readoutRow("二进制 (BIN)", encoding.binaryGrouped)
                                SLStudyDivider()
                                readoutRow("八进制 (OCT)", encoding.octalString)
                                SLStudyDivider()
                                readoutRow("十进制 (DEC)", "无符号 \(encoding.unsignedValue)  /  有符号 \(encoding.signedValue)")
                                SLStudyDivider()
                                readoutRow("十六进制 (HEX)", encoding.hexString)
                            }
                        }
                    }
                }

                // Three-code 8-bit representation (原码 / 反码 / 补码)
                SLStudyCard(cornerRadius: 22, padding: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("8 位机器码（按有符号数 \(encoding.signedValue)）")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        SLStudyInset(cornerRadius: 16, padding: 12) {
                            VStack(spacing: 8) {
                                readoutRow("原码", encoding.signMagnitude, warn: encoding.isMinInt8)
                                SLStudyDivider()
                                readoutRow("反码", encoding.onesComplement, warn: encoding.isMinInt8)
                                SLStudyDivider()
                                readoutRow("补码", encoding.twosComplement)
                            }
                        }
                        Text(encoding.boundaryNote)
                            .font(.caption)
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    }
                }
            }
            .padding(20)
        }
        .accessibilityIdentifier("binary-lab")
    }

    private func readoutRow(_ label: String, _ val: String, warn: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            Spacer()
            Text(val)
                .font(.subheadline.monospacedDigit().weight(.semibold))
                .foregroundStyle(warn ? SLStudyPalette.warning(for: scheme) : SLStudyPalette.ink(for: scheme))
        }
    }
}

struct PromptLab: View {
    @AppStorage("SL.prompt") private var text = ""
    @Environment(\.colorScheme) private var scheme
    @State private var style = "讲解"
    @State private var copied = false

    private var prompt: String {
        let commands = [
            "讲解": "请用直观例子解释下列知识点，再给出一题让我验证理解。",
            "制卡": "请把以下内容整理成问答卡，一张卡只考一个概念。",
            "项目": "请先分析目标，列出关键取舍，再实现可运行的最小版本并说明验证结果。"
        ]
        return (commands[style] ?? "") + "\n\n" + text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("准备一条指令")
                .font(.title2.bold())
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
            SLStudySegmented(
                options: [("讲解", "讲解"), ("制卡", "制卡"), ("项目", "项目")],
                selection: $style
            )
            Text(prompt.components(separatedBy: "\n").first ?? "")
                .font(.callout)
                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            SLStudyCard(cornerRadius: 20, padding: 12) {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
            }
            Text("草稿仅保存在本机。用分享菜单交给你选择的应用。")
                .font(.footnote)
                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            HStack {
                Button {
                    UIPasteboard.general.string = prompt
                    copied = true
                } label: {
                    SLStudyPill { Text(copied ? "已复制" : "复制指令") }
                }
                .buttonStyle(.plain)
                Spacer()
                ShareLink(item: prompt) {
                    SLStudyPill { Label("分享", systemImage: "square.and.arrow.up") }
                }
            }
            .disabled(text.isEmpty)
        }
        .padding(20)
        .onChange(of: text) { _, _ in copied = false }
        .onChange(of: style) { _, _ in copied = false }
    }
}

struct Backup: View {
    @EnvironmentObject private var study: Learning
    @State private var importing = false
    @State private var incoming: Data?
    @State private var package: ContentImport?
    @State private var readingPackage = false
    @State private var message = ""

    var body: some View {
        List {
            Section {
                ShareLink(item: Learning.file) { Label("导出学习备份", systemImage: "square.and.arrow.up") }
                    .slStudyRowSurface()
                Button("从 SL 备份恢复", systemImage: "folder") { readingPackage = false; importing = true }
                    .slStudyRowSurface()
                if !message.isEmpty { Text(message).slStudyRowSurface() }
            } footer: { Text("备份包含 SL 的答题、模考、背卡、错题、知识笔记和学习偏好。只恢复本应用生成的学习备份。") }
            Section {
                Button("导入 ZSB 题库包", systemImage: "tray.and.arrow.down") { readingPackage = true; importing = true }
                    .slStudyRowSurface()
            } footer: { Text("选择 ZSB 导出的 .zsb.json 文件。按唯一标识合并四科题目、卡片和知识笔记，跳过重复、待审核和不支持的条目。原文件保持不变。") }
        }
        .scrollContentBackground(.hidden)
        .onAppear { if !FileManager.default.fileExists(atPath: Learning.file.path) { study.progress.version = 1 } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let bytes = try Data(contentsOf: url)
                if readingPackage { package = try study.importedContent(bytes) }
                else { incoming = bytes }
            } catch { message = "读取失败，请检查文件。" }
        }
        .alert("导入 ZSB 题库包", isPresented: Binding(get: { package != nil }, set: { if !$0 { package = nil } }), presenting: package) { content in
            Button("取消", role: .cancel) {}
            Button("合并") { study.add(content); message = "已导入 " + content.summary }
        } message: { Text($0.summary) }
        .confirmationDialog("将用备份替换当前学习进度。", isPresented: Binding(get: { incoming != nil }, set: { if !$0 { incoming = nil } }), titleVisibility: .visible, presenting: incoming) { data in
            Button("确认恢复", role: .destructive) {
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
            Section("默认刷题科目") { SubjectMenu(value: $study.progress.subject).slStudyRowSurface() }
            Section("背卡范围") { SubjectMenu(value: $study.progress.cardSubject, all: true, own: true).slStudyRowSurface() }
            Section {
                Stepper("每日目标 \(study.progress.goal) 题", value: $study.progress.goal, in: 1...500)
                    .slStudyRowSurface()
                NavigationLink("学习备份", value: "/import-export")
                    .slStudyRowSurface()
            } footer: {
                Text("题库 \(study.questions.count) 道 · 知识卡 \(study.cards.count) 张 · 笔记 \(study.articles.count) 篇")
            }
        }
        .scrollContentBackground(.hidden)
    }
}
