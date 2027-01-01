import QuartzCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// MARK: - 1. Eight-Module Archive Descriptor & Read-Only Precomputed Hall Snapshot

struct SLSubjectSliceMetric: Identifiable, Equatable {
    let id: Int
    let shortName: String
    let value: Int
    let secondaryValue: Int
}

struct SLNotePreviewRow: Identifiable, Equatable {
    let id: Int
    let subjectID: Int
    let subjectName: String
    let title: String
}

enum SLArchiveDetailPayload: Equatable {
    case notes(recent: [SLNotePreviewRow], bySubject: [SLSubjectSliceMetric])
    case knowledgeMap(nodesBySubject: [SLSubjectSliceMetric], sampleTopics: [String], edgeCount: Int)
    case flashcards(dueToday: Int, reviewedToday: Int, totalCards: Int, dueBySubject: [SLSubjectSliceMetric])
    case practice(accuracyText: String, answeredTotal: Int, bySubject: [SLSubjectSliceMetric])
    case mistakes(wrongCount: Int, bookmarkedCount: Int, latestStem: String?)
    case mockExam(
        unfinishedTitle: String?,
        sectionLabel: String?,
        answeredCount: Int,
        totalCount: Int,
        completedExams: Int,
        latestSummary: String?,
        profilePoints: [SLSubjectSliceMetric]
    )
    case mathLab
    case itLab
}

struct SLGlassArchiveItem: Identifiable, Equatable {
    let kind: SLStudyModuleKind
    let index: Int
    let code: String
    let title: String
    let route: String
    let accessibilityID: String
    let icon: String
    let shortBadge: String
    let heroNumber: String
    let heroUnit: String
    let floatingCaption: String
    let metricSummary: String
    let detailLine: String
    let progressFraction: Double
    let inspectHighlights: [String]
    let detailPayload: SLArchiveDetailPayload
    let ctaTitle: String

    var id: Int { index }

    static let fallbackPlaceholder = SLGlassArchiveItem(
        kind: .practice,
        index: 3,
        code: "04",
        title: "刷题",
        route: "/practice",
        accessibilityID: "archive-practice",
        icon: "pencil.line",
        shortBadge: "今日 0/10",
        heroNumber: "0/10",
        heroUnit: "今日目标",
        floatingCaption: "正确率 暂无",
        metricSummary: "今日 0/10 题 · 正确率 暂无",
        detailLine: "保留各科刷题游标，支持错题归档与一键制卡",
        progressFraction: 0.0,
        inspectHighlights: ["正确率 暂无", "今日已练 0 题"],
        detailPayload: .practice(accuracyText: "暂无", answeredTotal: 0, bySubject: []),
        ctaTitle: "开始刷题"
    )
}

/// Read-only snapshot precomputed once on Hall appear, subject-filter switch, return from subpage, or data mutation.
/// Zero `Learning` array filtering or sorting runs during 120Hz archive scrolling.
struct SLStudyHallSnapshot: Equatable {
    struct SubjectFilterOption: Identifiable, Equatable {
        let id: Int
        let title: String
    }

    static let defaultFocusIndex: Int = 3 // 04 刷题

    static let subjectFilterOptions: [SubjectFilterOption] = [
        SubjectFilterOption(id: 0, title: "全部科目"),
        SubjectFilterOption(id: 1, title: "政治"),
        SubjectFilterOption(id: 2, title: "英语"),
        SubjectFilterOption(id: 3, title: "高数一"),
        SubjectFilterOption(id: 4, title: "信息"),
    ]

    static let archiveRoutes: Set<String> = [
        "/knowledge",
        "/knowledge/map",
        "/flashcards",
        "/practice",
        "/wrong-book",
        "/mock-exam",
        "/math",
        "/it-lab",
    ]

    static func isArchiveRoute(_ route: String) -> Bool {
        archiveRoutes.contains(route)
    }

    static func shortSubjectName(for id: Int, fallback: String? = nil) -> String {
        switch id {
        case 0: return "全部科目"
        case 1: return "政治"
        case 2: return "英语"
        case 3: return "高数一"
        case 4: return "信息"
        default: return fallback ?? "自建"
        }
    }

    let subjectFilter: Int
    let subjectFilterTitle: String
    let todayPracticeCount: Int
    let dailyGoal: Int
    let totalQuestionCount: Int
    let dueCardCount: Int
    let totalCardCount: Int
    let errorCount: Int
    let noteCount: Int
    let nodeCount: Int
    let edgeCount: Int
    let examRecordCount: Int
    let hasUnfinishedExam: Bool
    let latestExamSummary: String?
    let accuracyText: String
    let answeredRecordCount: Int
    let items: [SLGlassArchiveItem]

    @MainActor
    static func capture(from study: Learning, subjectFilter: Int = 0, now: Date = .now) -> SLStudyHallSnapshot {
        let filter = (0...4).contains(subjectFilter) ? subjectFilter : 0
        let filterTitle = shortSubjectName(for: filter)

        let allQuestions = study.questions
        let allCards = study.cards
        let allArticles = study.articles
        let allErrors = study.errors
        let allNodes = study.seed.knowledge_nodes
        let allEdges = study.seed.knowledge_edges

        let questionSubjectMap: [Int: Int] = Dictionary(
            uniqueKeysWithValues: allQuestions.map { ($0.id, $0.subject) }
        )

        func matchesSubject(_ subjectID: Int) -> Bool {
            filter == 0 || subjectID == filter
        }

        let scopedQuestions = filter == 0 ? allQuestions : allQuestions.filter { $0.subject == filter }
        let scopedCards = filter == 0 ? allCards : allCards.filter { $0.subject_id == filter }
        let scopedDueCards = study.dueCards(subject: filter, at: now)
        let scopedArticles = filter == 0 ? allArticles : allArticles.filter { $0.subject_id == filter }
        let scopedErrors = filter == 0 ? allErrors : allErrors.filter { $0.subject == filter }
        let scopedNodes = filter == 0 ? allNodes : allNodes.filter { $0.subject_id == filter }
        let scopedEdges = filter == 0 ? allEdges : allEdges.filter { $0.subject_id == filter }

        let todayScopedPractice = study.progress.practice.filter { item in
            guard Calendar.current.isDateInToday(item.date) else { return false }
            guard filter != 0 else { return true }
            return questionSubjectMap[item.question] == filter
        }
        let todayCount = todayScopedPractice.count
        let goal = max(1, study.progress.goal)

        // Real accuracy computation: strictly "暂无" whenever answered count == 0 (never misleading "0%")
        let allSubmittedResults = study.progress.practice + study.progress.exams.flatMap(\.results)
        let scopedAnsweredResults = allSubmittedResults.filter { item in
            guard item.status != "unanswered", item.status != "pending_review" else { return false }
            guard filter != 0 else { return true }
            return questionSubjectMap[item.question] == filter
        }
        let answeredCount = scopedAnsweredResults.count
        let accuracyText: String = {
            guard answeredCount > 0 else { return "暂无" }
            let totalEarned = scopedAnsweredResults.reduce(0.0) { acc, r in
                acc + (r.total > 0 ? (r.score / r.total) : (r.status == "correct" ? 1.0 : 0.0))
            }
            let pct = Int(((totalEarned / Double(answeredCount)) * 100.0).rounded())
            return "\(min(100, max(0, pct)))%"
        }()

        // Reviewed cards today
        let cardSubjectMap = Dictionary(uniqueKeysWithValues: allCards.map { ($0.id, $0.subject_id) })
        let todayReviewedCards = study.progress.ratings.filter { rating in
            guard Calendar.current.isDateInToday(rating.date) else { return false }
            guard filter != 0 else { return true }
            return cardSubjectMap[rating.card] == filter
        }.count

        // Four-subject distributions for detail cards
        let subjectIDs = [1, 2, 3, 4]
        let notesBySubject: [SLSubjectSliceMetric] = subjectIDs.map { sid in
            let c = allArticles.filter { $0.subject_id == sid }.count
            return SLSubjectSliceMetric(id: sid, shortName: shortSubjectName(for: sid), value: c, secondaryValue: 0)
        }
        let nodesBySubject: [SLSubjectSliceMetric] = subjectIDs.map { sid in
            let nCount = allNodes.filter { $0.subject_id == sid }.count
            let eCount = allEdges.filter { $0.subject_id == sid }.count
            return SLSubjectSliceMetric(id: sid, shortName: shortSubjectName(for: sid), value: nCount, secondaryValue: eCount)
        }
        let dueBySubject: [SLSubjectSliceMetric] = subjectIDs.map { sid in
            let dCount = study.dueCards(subject: sid, at: now).count
            let tCount = allCards.filter { $0.subject_id == sid }.count
            return SLSubjectSliceMetric(id: sid, shortName: shortSubjectName(for: sid), value: dCount, secondaryValue: tCount)
        }
        let answeredQuestionIDs = Set(allSubmittedResults.filter { $0.status != "unanswered" }.map(\.question))
        let practiceBySubject: [SLSubjectSliceMetric] = subjectIDs.map { sid in
            let qs = allQuestions.filter { $0.subject == sid }
            let done = qs.filter { answeredQuestionIDs.contains($0.id) }.count
            return SLSubjectSliceMetric(id: sid, shortName: shortSubjectName(for: sid), value: qs.count, secondaryValue: done)
        }

        // Default 500-point exam profile weights
        let defaultProfile = study.seed.exam_profiles.first(where: \.is_default)
        let codeToID = Dictionary(uniqueKeysWithValues: study.seed.subjects.map { ($0.code, $0.id) })
        let examProfilePoints: [SLSubjectSliceMetric] = {
            if let configs = defaultProfile?.subject_configs_json, !configs.isEmpty {
                return configs.compactMap { cfg in
                    guard let sid = codeToID[cfg.subject_code] else { return nil }
                    return SLSubjectSliceMetric(
                        id: sid,
                        shortName: shortSubjectName(for: sid),
                        value: cfg.full_score,
                        secondaryValue: cfg.duration_min
                    )
                }
            }
            return [
                SLSubjectSliceMetric(id: 1, shortName: "政治", value: 100, secondaryValue: 60),
                SLSubjectSliceMetric(id: 2, shortName: "英语", value: 100, secondaryValue: 60),
                SLSubjectSliceMetric(id: 3, shortName: "高数一", value: 150, secondaryValue: 90),
                SLSubjectSliceMetric(id: 4, shortName: "信息", value: 150, secondaryValue: 90),
            ]
        }()

        let recentNotes: [SLNotePreviewRow] = scopedArticles.prefix(2).map { art in
            SLNotePreviewRow(
                id: art.id,
                subjectID: art.subject_id,
                subjectName: shortSubjectName(for: art.subject_id, fallback: study.seed.subject(art.subject_id)),
                title: art.title
            )
        }

        let sampleTopics: [String] = scopedNodes
            .filter { $0.parent_id == nil }
            .prefix(3)
            .map(\.title)

        let bookmarkedScoped = scopedQuestions.filter { study.progress.bookmarked.contains($0.id) }.count
        let wrongOnlyScoped = max(0, scopedErrors.count - bookmarkedScoped)
        let latestMistakeStem: String? = scopedErrors.first.map { q in
            q.text
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let examCount = study.progress.exams.count
        let paper = (study.progress.exam?.submitted == nil) ? study.progress.exam : nil
        let activeExam = paper != nil
        let latestExam = study.progress.exams.first?.summary
        let unfinishedSectionLabel: String? = paper.map { p in
            if p.sections.indices.contains(p.currentPart) {
                let sec = p.sections[p.currentPart]
                return "第 \(p.currentPart + 1)/\(p.sections.count) 节 · \(shortSubjectName(for: sec.subject))"
            }
            return "已答 \(p.answers.count)/\(p.ids.count) 题"
        }

        let notesCount = scopedArticles.count
        let nodesCount = scopedNodes.count
        let edgesCount = scopedEdges.count
        let dueCount = scopedDueCards.count
        let cardsTotal = scopedCards.count
        let qTotal = scopedQuestions.count
        let errCount = scopedErrors.count

        let scopePrefix = filter == 0 ? "" : "\(filterTitle) · "

        let examHero: String = {
            if let p = paper {
                return "\(p.answers.count)/\(max(1, p.ids.count))"
            }
            return examCount == 0 ? "500" : "\(examCount)"
        }()
        let examUnit: String = paper != nil ? "已作答" : (examCount == 0 ? "满分标准卷" : "场已完成")
        let examShort: String = {
            if activeExam { return "未交卷 · 500 分" }
            if examCount == 0 { return "0 次记录" }
            return "\(examCount) 次模考"
        }()
        let examDetail: String = {
            if let label = unfinishedSectionLabel { return "未完成试卷 · \(label)" }
            if let latestExam { return "最近成绩 \(latestExam)" }
            return "暂无模考记录 · 四科 500 分制标准卷"
        }()
        let examProgress: Double = {
            if let p = paper, !p.ids.isEmpty {
                return min(1.0, max(0.06, Double(p.answers.count) / Double(p.ids.count)))
            }
            return examCount > 0 ? 1.0 : 0.12
        }()

        let practiceRatio = min(1.0, Double(todayCount) / Double(goal))
        let cardsClearedRatio = cardsTotal > 0
            ? min(1.0, max(0.0, Double(cardsTotal - dueCount) / Double(cardsTotal)))
            : 0.0
        let notesRatio = allArticles.isEmpty ? 0.0 : min(1.0, Double(notesCount) / Double(max(1, allArticles.count)))
        let mapRatio = allNodes.isEmpty ? 0.0 : min(1.0, Double(nodesCount) / Double(max(1, allNodes.count)))
        let mistakesRatio = qTotal > 0
            ? min(1.0, Double(errCount) / Double(max(10, min(qTotal, 40))))
            : 0.0

        let archiveItems: [SLGlassArchiveItem] = [
            SLGlassArchiveItem(
                kind: .notes,
                index: 0,
                code: "01",
                title: "笔记",
                route: "/knowledge",
                accessibilityID: "archive-notes",
                icon: "doc.text",
                shortBadge: "\(notesCount) 篇笔记",
                heroNumber: "\(notesCount)",
                heroUnit: "篇笔记",
                floatingCaption: "\(scopePrefix)考纲与自建整理",
                metricSummary: "\(scopePrefix)\(notesCount) 篇考纲与自建笔记",
                detailLine: notesCount == 0 ? "暂无笔记 · 可新建归档重点" : "支持 Markdown 公式混排与关联考点跳转",
                progressFraction: max(notesCount > 0 ? 0.18 : 0.0, notesRatio),
                inspectHighlights: [
                    "\(scopePrefix)共 \(notesCount) 篇笔记",
                    recentNotes.first.map { "最近：\($0.title)" } ?? "支持自建 Markdown 与公式排版"
                ],
                detailPayload: .notes(recent: recentNotes, bySubject: notesBySubject),
                ctaTitle: "打开笔记"
            ),
            SLGlassArchiveItem(
                kind: .knowledgeMap,
                index: 1,
                code: "02",
                title: "知识图谱",
                route: "/knowledge/map",
                accessibilityID: "archive-map",
                icon: "point.3.connected.trianglepath.dotted",
                shortBadge: "\(nodesCount) 节点",
                heroNumber: "\(nodesCount)",
                heroUnit: "考点节点",
                floatingCaption: "\(scopePrefix)\(edgesCount) 条前后置关联",
                metricSummary: "\(scopePrefix)\(nodesCount) 考点节点 · \(edgesCount) 条关联",
                detailLine: filter == 0
                    ? "双指缩放与拖拽浏览四科前置后继脉络"
                    : "当前仅展示\(filterTitle)学科知识图谱子集",
                progressFraction: max(nodesCount > 0 ? 0.22 : 0.0, mapRatio),
                inspectHighlights: [
                    "\(scopePrefix)\(nodesCount) 节点 · \(edgesCount) 关联",
                    sampleTopics.first.map { "核心主干：\($0)" } ?? "前置后继拓扑直连对应习题"
                ],
                detailPayload: .knowledgeMap(
                    nodesBySubject: nodesBySubject,
                    sampleTopics: sampleTopics,
                    edgeCount: edgesCount
                ),
                ctaTitle: "展开知识图谱"
            ),
            SLGlassArchiveItem(
                kind: .flashcards,
                index: 2,
                code: "03",
                title: "背卡",
                route: "/flashcards",
                accessibilityID: "archive-cards",
                icon: "rectangle.stack",
                shortBadge: "待背 \(dueCount)",
                heroNumber: "\(dueCount)",
                heroUnit: "张待背",
                floatingCaption: "\(scopePrefix)今日已背 \(todayReviewedCards) · 共 \(cardsTotal) 张",
                metricSummary: "\(scopePrefix)今日待背 \(dueCount) 张 · 共 \(cardsTotal) 张",
                detailLine: dueCount == 0 ? "当前到期卡片已清空 · 可自由抽背" : "FSRS 间隔记忆算法按遗忘曲线动态排期",
                progressFraction: cardsClearedRatio,
                inspectHighlights: [
                    "\(scopePrefix)待背 \(dueCount) 张 / 总计 \(cardsTotal) 张",
                    "今日已完成复习 \(todayReviewedCards) 次"
                ],
                detailPayload: .flashcards(
                    dueToday: dueCount,
                    reviewedToday: todayReviewedCards,
                    totalCards: cardsTotal,
                    dueBySubject: dueBySubject
                ),
                ctaTitle: "开始背卡"
            ),
            SLGlassArchiveItem(
                kind: .practice,
                index: 3,
                code: "04",
                title: "刷题",
                route: "/practice",
                accessibilityID: "archive-practice",
                icon: "pencil.line",
                shortBadge: "今日 \(todayCount)/\(goal)",
                heroNumber: "\(todayCount)/\(goal)",
                heroUnit: "今日目标",
                floatingCaption: "\(scopePrefix)正确率 \(accuracyText) · 共 \(qTotal) 题",
                metricSummary: "\(scopePrefix)今日 \(todayCount)/\(goal) 题 · 正确率 \(accuracyText)",
                detailLine: "保留各科刷题游标，支持错题归档与一键制卡",
                progressFraction: practiceRatio,
                inspectHighlights: [
                    "\(scopePrefix)题库 \(qTotal) 题 · 正确率 \(accuracyText)",
                    "今日已练 \(todayCount) 题（目标 \(goal) 题）"
                ],
                detailPayload: .practice(
                    accuracyText: accuracyText,
                    answeredTotal: answeredCount,
                    bySubject: practiceBySubject
                ),
                ctaTitle: "开始刷题"
            ),
            SLGlassArchiveItem(
                kind: .mistakes,
                index: 4,
                code: "05",
                title: "错题本",
                route: "/wrong-book",
                accessibilityID: "archive-mistakes",
                icon: "book.closed",
                shortBadge: errCount == 0 ? "0 待清" : "\(errCount) 待清",
                heroNumber: "\(errCount)",
                heroUnit: "道待复盘",
                floatingCaption: errCount == 0 ? "\(scopePrefix)当前无待清错题" : "\(scopePrefix)错答 \(wrongOnlyScoped) · 标记 \(bookmarkedScoped)",
                metricSummary: errCount == 0 ? "\(scopePrefix)0 道错题 · 暂无待清项" : "\(scopePrefix)\(errCount) 道错题与标记待复盘",
                detailLine: errCount == 0 ? "错答与主动标记的题目会自动归入此处" : "支持关键词全文检索与错题专场重练",
                progressFraction: mistakesRatio,
                inspectHighlights: [
                    errCount == 0 ? "\(scopePrefix)暂无错题与标记" : "\(scopePrefix)错答 \(wrongOnlyScoped) 道 · 收藏 \(bookmarkedScoped) 道",
                    "支持按题干检索与整组错题重练"
                ],
                detailPayload: .mistakes(
                    wrongCount: wrongOnlyScoped,
                    bookmarkedCount: bookmarkedScoped,
                    latestStem: latestMistakeStem
                ),
                ctaTitle: "查看错题本"
            ),
            SLGlassArchiveItem(
                kind: .mockExam,
                index: 5,
                code: "06",
                title: "模考",
                route: "/mock-exam",
                accessibilityID: "archive-exam",
                icon: "timer",
                shortBadge: examShort,
                heroNumber: examHero,
                heroUnit: examUnit,
                floatingCaption: activeExam ? "进行中 · 点击可无缝续做" : "已完成 \(examCount) 场 · 500 分制",
                metricSummary: activeExam ? "进行中 · 四科 500 分标准卷" : "已完成 \(examCount) 场 · 500 分制",
                detailLine: examDetail,
                progressFraction: examProgress,
                inspectHighlights: [
                    activeExam ? (unfinishedSectionLabel ?? "未交卷模考进行中") : "四科联考 · 满分 500 分",
                    latestExam.map { "最近成绩：\($0)" } ?? "政治 100 · 英语 100 · 高数 150 · 信息 150"
                ],
                detailPayload: .mockExam(
                    unfinishedTitle: paper?.title,
                    sectionLabel: unfinishedSectionLabel,
                    answeredCount: paper?.answers.count ?? 0,
                    totalCount: paper?.ids.count ?? 0,
                    completedExams: examCount,
                    latestSummary: latestExam,
                    profilePoints: examProfilePoints
                ),
                ctaTitle: activeExam ? "继续模考" : "进入模考"
            ),
            SLGlassArchiveItem(
                kind: .mathLab,
                index: 6,
                code: "07",
                title: "函数实验室",
                route: "/math",
                accessibilityID: "archive-math",
                icon: "waveform.path.ecg",
                shortBadge: "导数切线",
                heroNumber: "3",
                heroUnit: "组导数模型",
                floatingCaption: "½x² · x² · sin x 实时切线",
                metricSummary: "3 类典型函数 · 实时导数切线推演",
                detailLine: "拖动自变量 x₀ 直观检验函数值与切线斜率变化",
                progressFraction: 1.0,
                inspectHighlights: [
                    "内置 ½x²、x²、sin x 三类高数核心曲线",
                    "实时联动 f(x₀) 与导数切线斜率 f'(x₀)"
                ],
                detailPayload: .mathLab,
                ctaTitle: "进入函数实验室"
            ),
            SLGlassArchiveItem(
                kind: .itLab,
                index: 7,
                code: "08",
                title: "信息演练",
                route: "/it-lab",
                accessibilityID: "archive-it",
                icon: "desktopcomputer",
                shortBadge: "8 位编码",
                heroNumber: "8",
                heroUnit: "位补码寄存器",
                floatingCaption: "原码 · 反码 · 补码边界验证",
                metricSummary: "8 位有符号整数 · 原码反码补码对照",
                detailLine: "直观验证 0、-1、127 与 -128 补码边界机制",
                progressFraction: 1.0,
                inspectHighlights: [
                    "覆盖 -128 ... +127 完整 8 位有符号区间",
                    "对比 -128 补码 1000 0000 与原码/反码不可表示边界"
                ],
                detailPayload: .itLab,
                ctaTitle: "进入信息演练"
            )
        ]

        return SLStudyHallSnapshot(
            subjectFilter: filter,
            subjectFilterTitle: filterTitle,
            todayPracticeCount: todayCount,
            dailyGoal: goal,
            totalQuestionCount: qTotal,
            dueCardCount: dueCount,
            totalCardCount: cardsTotal,
            errorCount: errCount,
            noteCount: notesCount,
            nodeCount: nodesCount,
            edgeCount: edgesCount,
            examRecordCount: examCount,
            hasUnfinishedExam: activeExam,
            latestExamSummary: latestExam,
            accuracyText: accuracyText,
            answeredRecordCount: answeredCount,
            items: archiveItems
        )
    }
}

// MARK: - 2. Reference A 3D Curved Glass Spatial Coordinates, Inner Pages & Projected-Polygon HitTest (Spec 5.2 & 5.5)

enum SLGlassArchiveProjection {
    static let referenceStageWidth: CGFloat = 393.0
    static let referenceStageHeight: CGFloat = 252.0
    static let stageHeight: CGFloat = 272.0
    // All modules move through one emerald light in the archive.
    static let lightSource = SLStudyModuleKind.practice
    static let sliceBaseWidth: CGFloat = 152.0
    static let sliceBaseHeight: CGFloat = 178.0
    static let sliceCornerRadius: CGFloat = 12.0
    static let focalLengthBase: CGFloat = 620.0
    static let maxInspectZoom: CGFloat = 1.34
    static let perspective: CGFloat = 0.34

    struct SlicePose: Equatable {
        let index: Int
        let signedDistance: Double      // d = i - q
        let absDistance: Double
        let scaleA: CGFloat             // a = W / 393
        let scaleB: CGFloat             // b = min(a, H / 252)
        let focusWeight: CGFloat
        let centerX: CGFloat            // X = a * (102 + 27q + 35d + 19*tanh(d))
        let centerY: CGFloat            // Y = H/2 + b * (5 + 8*(1 - exp(-0.30*d^2)))
        let centerZ: CGFloat            // Z = -b * 20 * ln(1 + d^2)
        let phiDegrees: Double          // (18 + 16*h) * tanh((1.6 - d) / 0.80)
        let yawDegrees: Double          // -90 + phi + 16*k*h
        let pitchDegrees: Double        // -6 + 2*k
        let focalLength: CGFloat        // f = 620 * b
        let zIndex: Double
    }

    struct InspectFit: Equatable {
        let zoomScale: CGFloat          // 1.0 ... 1.34
        let pivot: CGPoint
        let shift: CGSize
        static let identity = InspectFit(zoomScale: 1.0, pivot: .zero, shift: .zero)
    }

    struct InnerPageSpec: Equatable {
        let tier: Int                   // 2 = back (132x157), 1 = mid (135x159), 0 = front (138x161)
        let width: CGFloat
        let height: CGFloat
        let exposePt: CGFloat
        let shiftXPt: CGFloat
        let localYawDegrees: Double
        let rollDegrees: Double
        let localZOffsetPt: CGFloat
        let tipBendPt: CGFloat
    }

    /// Exact Spec 5.2 camera & slice pose formula.
    static func pose(
        index: Int,
        q: Double,
        stageWidth: CGFloat,
        stageHeight: CGFloat = referenceStageHeight,
        inspectProgress: Double = 0.0
    ) -> SlicePose {
        let w = max(240.0, Double(stageWidth))
        let hStage = max(180.0, Double(stageHeight))
        let a = w / Double(referenceStageWidth)
        let b = min(a, hStage / Double(referenceStageHeight))
        let d = Double(index) - q
        let r = abs(d)
        let h = exp(-1.45 * d * d)
        // The camera moves several leaves, but the light must never color two faces at once.
        let light = min(1.0, max(0.0, (0.5 - r) / 0.28))
        let k = min(1.0, max(0.0, inspectProgress))

        let x = a * (102.0 + 27.0 * q + 35.0 * d + 19.0 * tanh(d))
        let y = hStage * 0.5 + b * (5.0 + 8.0 * (1.0 - exp(-0.30 * d * d)))
        let z = -b * 20.0 * log(1.0 + d * d)
        let phi = (18.0 + 16.0 * h) * tanh((1.6 - d) / 0.80)
        let yaw = -90.0 + phi + 16.0 * k * h
        let pitch = -6.0 + 2.0 * k
        let f = Double(focalLengthBase) * b

        return SlicePose(
            index: index,
            signedDistance: d,
            absDistance: r,
            scaleA: CGFloat(a),
            scaleB: CGFloat(b),
            focusWeight: d > -0.5 && d <= 0.5 ? CGFloat(0.12 + 0.88 * light * light * (3 - 2 * light)) : 0,
            centerX: CGFloat(x),
            centerY: CGFloat(y),
            centerZ: CGFloat(z),
            phiDegrees: phi,
            yawDegrees: yaw,
            pitchDegrees: pitch,
            focalLength: CGFloat(f),
            zIndex: 100.0 - r
        )
    }

    /// Exact Spec 5.5 three-layer inner paper sheet specs (returned in back -> mid -> front draw order).
    /// Overshoot is clamped to `<= 2pt` per Spec 6.1 so sheets never pierce glass bottom.
    static func innerPageSpecs(
        scaleB b: CGFloat,
        browseSettle: Double,
        pageProgress: SIMD3<Double>
    ) -> [InnerPageSpec] {
        let settle = min(1.0, max(0.0, browseSettle))
        // Ordered back (tier 2) -> mid (tier 1) -> front (tier 0)
        let rawConfigs: [(tier: Int, w: CGFloat, h: CGFloat, browseExp: CGFloat, inspectExp: CGFloat, dx: CGFloat, yaw: Double, roll: Double, zOff: CGFloat, p: Double)] = [
            (2, 132, 157, 4.0, 29.0, -9.0, -6.0,  4.6, -1.6, pageProgress.x),
            (1, 135, 159, 2.0, 19.0,  0.0,  0.0,  0.0,  0.0, pageProgress.y),
            (0, 138, 161, 0.0, 10.0,  7.0,  4.0, -3.6,  1.6, pageProgress.z),
        ]
        return rawConfigs.map { cfg in
            let restExp: CGFloat = -4.0
            let settledBrowseExp = restExp + (cfg.browseExp - restExp) * CGFloat(settle)
            let span = cfg.inspectExp - settledBrowseExp
            let rawInspectExp = settledBrowseExp + span * CGFloat(cfg.p)
            // Spec 6.1: max overshoot <= 2pt above inspect target and never below rest (-4pt)
            let clampedExp = min(cfg.inspectExp + 2.0, max(restExp, rawInspectExp))
            let pClamped = min(1.12, max(0.0, cfg.p))
            let spread = 0.16 * settle + (1.0 - 0.16 * settle) * pClamped
            return InnerPageSpec(
                tier: cfg.tier,
                width: cfg.w * b,
                height: cfg.h * b,
                exposePt: clampedExp * b,
                shiftXPt: cfg.dx * CGFloat(spread) * b,
                localYawDegrees: cfg.yaw * spread,
                rollDegrees: cfg.roll * spread,
                localZOffsetPt: cfg.zOff * b,
                tipBendPt: min(4.5, CGFloat(1.2 + 3.3 * min(1.0, pClamped))) * b
            )
        }
    }

    /// Exact curved-surface perspective projection matching `App/SLArchive.metal` vertex shader byte-for-byte.
    static func projectLocalPoint(
        u: Double,
        v: Double,
        pose: SlicePose,
        inspectFit: InspectFit = .identity
    ) -> CGPoint {
        let b = Double(pose.scaleB)
        let lx = 76.0 * b * u
        let ly = b * (89.0 * v - 3.2 * (1.0 - u * u))
        let facing = abs(cos(pose.yawDegrees * .pi / 180))
        let t = min(1, max(0, (facing - 0.05) / 0.27))
        let lz = b * t * t * (3 - 2 * t) * (6.4 * u * u + 1.8 * u * v + 1.2 * v * v)
        return projectRotated(localPoint: SIMD3<Double>(lx, ly, lz), pose: pose, inspectFit: inspectFit)
    }

    private static func projectRotated(
        localPoint p: SIMD3<Double>,
        pose: SlicePose,
        inspectFit: InspectFit
    ) -> CGPoint {
        let yaw = pose.yawDegrees * .pi / 180.0
        let pitch = pose.pitchDegrees * .pi / 180.0
        let cy = cos(yaw), sy = sin(yaw)
        let r1 = SIMD3<Double>(cy * p.x + sy * p.z, p.y, -sy * p.x + cy * p.z)
        let cx = cos(pitch), sx = sin(pitch)
        let rot = SIMD3<Double>(r1.x, cx * r1.y - sx * r1.z, sx * r1.y + cx * r1.z)

        let f = Double(pose.focalLength)
        let denom = max(f * 0.15, f - Double(pose.centerZ) - rot.z)
        let px = Double(pose.centerX) + f * rot.x / denom
        let py = Double(pose.centerY) - f * rot.y / denom

        let zoom = Double(inspectFit.zoomScale)
        let zx = Double(inspectFit.pivot.x) + (px - Double(inspectFit.pivot.x)) * zoom + Double(inspectFit.shift.width)
        let zy = Double(inspectFit.pivot.y) + (py - Double(inspectFit.pivot.y)) * zoom + Double(inspectFit.shift.height)
        return CGPoint(x: zx, y: zy)
    }

    /// Computes close-up inspect zoom (`<= 1.34x`) & recentering around focal slice + 3 fanned pages (Spec 5.2).
    static func inspectFit(
        focalIndex: Int,
        q: Double,
        stageWidth: CGFloat,
        stageHeight: CGFloat,
        inspectProgress k: Double,
        pageProgress: SIMD3<Double>
    ) -> InspectFit {
        let clampedK = min(1.0, max(0.0, k))
        let focalPose = pose(index: focalIndex, q: q, stageWidth: stageWidth, stageHeight: stageHeight, inspectProgress: clampedK)
        let pivot = CGPoint(x: focalPose.centerX, y: focalPose.centerY)
        guard clampedK > 0.0005 else {
            return InspectFit(zoomScale: 1.0, pivot: pivot, shift: .zero)
        }

        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude

        func include(_ pt: CGPoint) {
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }

        for u in [-1.0, 0.0, 1.0] {
            for v in [-1.0, 1.0] {
                include(projectLocalPoint(u: u, v: v, pose: focalPose))
            }
        }

        let specs = innerPageSpecs(scaleB: focalPose.scaleB, browseSettle: 1.0, pageProgress: pageProgress)
        let pocketHalfH = Double(sliceBaseHeight * 0.5 * focalPose.scaleB)
        for spec in specs {
            let roll = spec.rollDegrees * .pi / 180
            let yaw = spec.localYawDegrees * .pi / 180
            let height = Double(spec.height)
            let bend = Double(spec.tipBendPt)
            for sx in [-1.0, 1.0] {
                let x = sx * Double(spec.width) * 0.5
                let rx = cos(roll) * x - sin(roll) * height
                let pt = SIMD3<Double>(
                    cos(yaw) * rx + sin(yaw) * bend + Double(spec.shiftXPt),
                    pocketHalfH + Double(spec.exposePt) + sin(roll) * x + (cos(roll) - 1) * height,
                    -sin(yaw) * rx + cos(yaw) * bend + Double(spec.localZOffsetPt)
                )
                include(projectRotated(localPoint: pt, pose: focalPose, inspectFit: .identity))
            }
        }

        let bboxW = max(1.0, maxX - minX)
        let bboxH = max(1.0, maxY - minY)
        // Spec 5.2: >= 8pt top/bottom, >= 12pt left/right; zoom capped at 1.34x
        let availW = max(40.0, stageWidth - 24.0)
        let availH = max(40.0, stageHeight - 16.0)
        let targetZoom = min(maxInspectZoom, min(availW / bboxW, availH / bboxH))
        let zoom = 1.0 + (max(1.0, targetZoom) - 1.0) * CGFloat(clampedK)

        let bboxCenterX = (minX + maxX) * 0.5
        let bboxCenterY = (minY + maxY) * 0.5
        let zoomedCenterX = pivot.x + (bboxCenterX - pivot.x) * zoom
        let zoomedCenterY = pivot.y + (bboxCenterY - pivot.y) * zoom
        let shiftX = (stageWidth * 0.5 - zoomedCenterX) * CGFloat(clampedK)
        let shiftY = (stageHeight * 0.5 - zoomedCenterY) * CGFloat(clampedK)
        return InspectFit(zoomScale: zoom, pivot: pivot, shift: CGSize(width: shiftX, height: shiftY))
    }

    /// Floating focus label rectangle in stage coordinates (Spec 5.5: 134x86 browse, 166x108 inspect).
    static func floatingLabelRect(
        focalIndex: Int,
        q: Double,
        stageWidth: CGFloat,
        stageHeight: CGFloat,
        inspectProgress k: Double,
        inspectFit: InspectFit = .identity
    ) -> CGRect {
        let clampedK = CGFloat(min(1.0, max(0.0, k)))
        let width: CGFloat = 134.0 + (166.0 - 134.0) * clampedK
        let height: CGFloat = 86.0 + (108.0 - 86.0) * clampedK
        let focalPose = pose(index: focalIndex, q: q, stageWidth: stageWidth, stageHeight: stageHeight, inspectProgress: Double(clampedK))
        let focalX = inspectFit.pivot.x + (focalPose.centerX - inspectFit.pivot.x) * inspectFit.zoomScale + inspectFit.shift.width
        let left = min(max(12, focalX - width * 0.82), max(12, stageWidth - width - 12))
        let focalY = focalPose.centerY + inspectFit.shift.height
        let centerY = min(stageHeight - height * 0.5 - 8,
                          max(height * 0.5 + 8, focalY - 45 - 8 * clampedK))
        return CGRect(x: left, y: centerY - height * 0.5, width: width, height: height)
    }

    /// Projected 2D quad corners of a slice reusing exact rendering vertices (Spec 5.2).
    static func projectedQuad(
        index: Int,
        q: Double,
        stageWidth: CGFloat,
        stageHeight: CGFloat = referenceStageHeight,
        inspectProgress: Double = 0.0,
        inspectFit: InspectFit = .identity
    ) -> [CGPoint] {
        let p = pose(index: index, q: q, stageWidth: stageWidth, stageHeight: stageHeight, inspectProgress: inspectProgress)
        return [
            projectLocalPoint(u: -1.0, v: 1.0, pose: p, inspectFit: inspectFit),
            projectLocalPoint(u:  1.0, v: 1.0, pose: p, inspectFit: inspectFit),
            projectLocalPoint(u:  1.0, v: -1.0, pose: p, inspectFit: inspectFit),
            projectLocalPoint(u: -1.0, v: -1.0, pose: p, inspectFit: inspectFit),
        ]
    }

    private static func pointInPolygon(_ pt: CGPoint, polygon: [CGPoint], padX: CGFloat = 4.0) -> Bool {
        guard polygon.count >= 3 else { return false }
        var minX = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for v in polygon {
            minX = min(minX, v.x); maxX = max(maxX, v.x)
            minY = min(minY, v.y); maxY = max(maxY, v.y)
        }
        guard pt.x >= minX - padX && pt.x <= maxX + padX && pt.y >= minY - 4 && pt.y <= maxY + 4 else {
            return false
        }
        // Thin near-edge-on slice comfort hit box when projected width < 22pt
        if (maxX - minX) < 22.0 {
            let cx = (minX + maxX) * 0.5
            return abs(pt.x - cx) <= 14.0 && pt.y >= minY - 4.0 && pt.y <= maxY + 4.0
        }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let vi = polygon[i]
            let vj = polygon[j]
            if ((vi.y > pt.y) != (vj.y > pt.y)) &&
                (pt.x < (vj.x - vi.x) * (pt.y - vi.y) / max(1e-5, abs(vj.y - vi.y)) * (vj.y > vi.y ? 1.0 : -1.0) + vi.x) {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// Projected-polygon front-to-back hit test reusing exact rendered slice vertices (Spec 5.2).
    static func hitTest(
        point: CGPoint,
        count: Int,
        q: Double,
        stageWidth: CGFloat,
        stageHeight: CGFloat = referenceStageHeight,
        inspectProgress: Double = 0.0
    ) -> Int? {
        guard count > 0 else { return nil }
        let poses = (0..<count).map {
            pose(index: $0, q: q, stageWidth: stageWidth, stageHeight: stageHeight, inspectProgress: inspectProgress)
        }
        // Front-to-back order (higher centerZ = closer to camera; ties broken by smaller absDistance)
        let frontToBack = (0..<count).sorted { a, b in
            if abs(poses[a].centerZ - poses[b].centerZ) > 0.25 {
                return poses[a].centerZ > poses[b].centerZ
            }
            return poses[a].absDistance < poses[b].absDistance
        }
        for idx in frontToBack {
            let quad = projectedQuad(
                index: idx,
                q: q,
                stageWidth: stageWidth,
                stageHeight: stageHeight,
                inspectProgress: inspectProgress
            )
            if pointInPolygon(point, polygon: quad) {
                return idx
            }
        }
        // Comfort fallback inside slice vertical band for gaps between oblique slices
        let bandCandidates = frontToBack.filter { idx in
            let p = poses[idx]
            let halfH = sliceBaseHeight * 0.5 * p.scaleB + 12.0
            return point.y >= p.centerY - halfH && point.y <= p.centerY + halfH
        }
        guard !bandCandidates.isEmpty else { return nil }
        let nearest = bandCandidates.min { abs(point.x - poses[$0].centerX) < abs(point.x - poses[$1].centerX) }
        if let nearest, abs(point.x - poses[nearest].centerX) <= 30.0 * poses[nearest].scaleA {
            return nearest
        }
        return nil
    }
}

// MARK: - 3. Single-Writer Analytic Spring, Focus Controller & UIKit Stage Gesture Bridge (R2)

struct SLArchiveSpring: Equatable {
    static let horizontalSnapOmega: Double = 26.0
    static let horizontalSnapZeta: Double = 0.88

    let omega: Double
    let zeta: Double
    let initialPosition: Double
    let initialVelocity: Double
    let target: Double

    /// Exact analytic solution of `x'' + 2ζω·x' + ω²(x - target) = 0` evaluated at real elapsed seconds `t`.
    func sample(at elapsed: Double) -> (position: Double, velocity: Double) {
        let t = max(0.0, elapsed)
        let e0 = initialPosition - target
        let v0 = initialVelocity
        if abs(zeta - 1.0) < 1e-6 {
            let c = v0 + omega * e0
            let decay = exp(-omega * t)
            let e = (e0 + c * t) * decay
            let v = (c - omega * (e0 + c * t)) * decay
            return (target + e, v)
        } else if zeta < 1.0 {
            let wd = omega * sqrt(max(1e-9, 1.0 - zeta * zeta))
            let a = e0
            let b = (v0 + zeta * omega * e0) / wd
            let decay = exp(-zeta * omega * t)
            let cosT = cos(wd * t)
            let sinT = sin(wd * t)
            let e = decay * (a * cosT + b * sinT)
            let v = decay * ((b * wd - zeta * omega * a) * cosT - (a * wd + zeta * omega * b) * sinT)
            return (target + e, v)
        } else {
            let s = omega * sqrt(max(1e-9, zeta * zeta - 1.0))
            let r1 = -zeta * omega + s
            let r2 = -zeta * omega - s
            let c1 = (v0 - r2 * e0) / (r1 - r2)
            let c2 = e0 - c1
            let e1 = c1 * exp(r1 * t)
            let e2 = c2 * exp(r2 * t)
            return (target + e1 + e2, c1 * r1 * exp(r1 * t) + c2 * r2 * exp(r2 * t))
        }
    }
}

/// The stage and its detail card share the display-link position without rebuilding the header.
@MainActor
final class SLArchiveMotionState: ObservableObject {
    @Published var continuousQ: Double
    @Published var inspectProgress: Double = 0.0
    @Published var pageProgress: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
    @Published var browsePageSettle: Double = 1.0


    init(initialQ: Double) {
        self.continuousQ = initialQ
    }
}

/// Weak proxy target preventing `CADisplayLink` retain cycles; fires synchronously on main RunLoop vsync.
@MainActor
private final class SLArchiveDisplayLinkProxy: NSObject {
    weak var owner: SLArchiveFocusController?

    init(owner: SLArchiveFocusController) {
        self.owner = owner
    }

    @objc func step(_ link: CADisplayLink) {
        owner?.handleDisplayLinkTick(link)
    }
}

/// Non-actor-isolated handle ensuring `CADisplayLink` is always invalidated on deallocation without Swift 6 actor warnings.
final class SLArchiveDisplayLinkHandle {
    var link: CADisplayLink?

    func invalidate() {
        link?.invalidate()
        link = nil
    }

    deinit {
        link?.invalidate()
    }
}

/// Single writer for continuous position `q`, settled `committedIndex`, and zero-overlap `textOpacity`.
/// Eliminates bidirectional scroll/binding feedback loops and overlapping cross-module text animations.
@MainActor
final class SLArchiveFocusController: ObservableObject {
    static let settlePositionTolerance: Double = 0.012
    static let settleVelocityTolerance: Double = 0.12
    static let requiredSettledSamples: Int = 2
    static let fadeOutStartDeviation: Double = 0.08
    static let fadeOutEndDeviation: Double = 0.30
    static let textFadeInDuration: Double = 0.09
    static let rubberBandLimit: Double = 0.22
    static let velocityProjectionGain: Double = 0.14
    static let velocityProjectionMax: Double = 2.2
    static let dragStepAt393: Double = 76.0

    static let inspectCameraOmega: Double = 20.0
    static let inspectCameraZeta: Double = 0.94
    static let pageFanOmega: Double = 21.0
    static let pageFanZeta: Double = 0.78
    static let pageStaggerDelays: SIMD3<Double> = SIMD3<Double>(0.0, 0.028, 0.056)

    let motionState: SLArchiveMotionState

    @Published private(set) var committedIndex: Int
    @Published private(set) var targetIndex: Int
    @Published private(set) var isSettled: Bool = true
    @Published private(set) var textOpacity: Double = 1.0
    @Published private(set) var pendingInspectTarget: Int? = nil

    var itemCount: Int = 8
    var onCommitIndex: ((Int) -> Void)?
    var onTriggerPendingInspect: (() -> Void)?

    private var isDragging = false
    private var dragStartQ: Double = 0
    private var currentVelocityQ: Double = 0
    private var activeSpring: SLArchiveSpring?
    private var springStartTime: CFTimeInterval = 0
    private var settledSampleStreak: Int = 0
    private var fadeInStartTime: CFTimeInterval?
    private var fadeInInitialOpacity: Double = 0
    private var inspectSpring: SLArchiveSpring?
    private var inspectStartTime: CFTimeInterval = 0
    private var inspectVelocity: Double = 0
    private var pageSprings: [SLArchiveSpring?] = [nil, nil, nil]
    private var pageStartTimes: [CFTimeInterval] = [0, 0, 0]
    private var pageVelocities: SIMD3<Double> = SIMD3<Double>(0, 0, 0)
    private var browseSettleStartTime: CFTimeInterval?
    private var currentReduceMotion: Bool = false
    private var lastHapticIndex: Int
    private let displayLinkHandle = SLArchiveDisplayLinkHandle()

    init(initialIndex: Int = SLStudyHallSnapshot.defaultFocusIndex, itemCount: Int = 8) {
        let clamped = min(max(0, initialIndex), max(0, itemCount - 1))
        self.itemCount = max(1, itemCount)
        self.committedIndex = clamped
        self.targetIndex = clamped
        self.lastHapticIndex = clamped
        self.motionState = SLArchiveMotionState(initialQ: Double(clamped))
    }

    static func applyBoundaryRubberBand(_ rawQ: Double, itemCount: Int) -> Double {
        let maxIdx = Double(max(0, itemCount - 1))
        if rawQ < 0 {
            let e = -rawQ
            return -rubberBandLimit * (1.0 - exp(-e / rubberBandLimit))
        }
        if rawQ > maxIdx {
            let e = rawQ - maxIdx
            return maxIdx + rubberBandLimit * (1.0 - exp(-e / rubberBandLimit))
        }
        return rawQ
    }

    static func projectedTargetIndex(q: Double, velocityQ: Double, itemCount: Int) -> Int {
        guard itemCount > 1 else { return 0 }
        let delta = min(velocityProjectionMax, max(-velocityProjectionMax, velocityProjectionGain * velocityQ))
        let raw = Int((q + delta).rounded())
        return min(itemCount - 1, max(0, raw))
    }

    static func dragTextOpacity(continuousQ: Double, committedIndex: Int) -> Double {
        let d = abs(continuousQ - Double(committedIndex))
        if d <= fadeOutStartDeviation { return 1.0 }
        if d >= fadeOutEndDeviation { return 0.0 }
        let t = (d - fadeOutStartDeviation) / (fadeOutEndDeviation - fadeOutStartDeviation)
        return 1.0 - t * t * (3.0 - 2.0 * t)
    }

    func beginDrag() {
        stopDisplayLink()
        activeSpring = nil
        fadeInStartTime = nil
        browseSettleStartTime = nil
        settledSampleStreak = 0
        pendingInspectTarget = nil
        isDragging = true
        isSettled = false
        dragStartQ = motionState.continuousQ
        currentVelocityQ = 0
    }

    func updateDrag(translationX: CGFloat, velocityX: CGFloat, stageWidth: CGFloat) {
        guard isDragging else { return }
        let a = max(240.0, Double(stageWidth)) / Double(SLGlassArchiveProjection.referenceStageWidth)
        let denom = max(1.0, Self.dragStepAt393 * a)
        let rawQ = dragStartQ - Double(translationX) / denom
        let nextQ = Self.applyBoundaryRubberBand(rawQ, itemCount: itemCount)
        motionState.continuousQ = nextQ
        currentVelocityQ = -Double(velocityX) / denom
        textOpacity = Self.dragTextOpacity(continuousQ: nextQ, committedIndex: committedIndex)
        motionState.browsePageSettle = textOpacity
    }

    func endDrag(
        velocityX: CGFloat,
        stageWidth: CGFloat,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        guard isDragging else { return }
        isDragging = false
        currentReduceMotion = reduceMotion
        let a = max(240.0, Double(stageWidth)) / Double(SLGlassArchiveProjection.referenceStageWidth)
        let denom = max(1.0, Self.dragStepAt393 * a)
        let vq = -Double(velocityX) / denom
        currentVelocityQ = vq
        let nextTarget = Self.projectedTargetIndex(q: motionState.continuousQ, velocityQ: vq, itemCount: itemCount)
        launchSpring(to: nextTarget, initialVelocity: vq, reduceMotion: reduceMotion, now: now)
    }

    /// Single entry point for tapping a neighbor slice, control bar arrows, VoiceOver adjustment, or external sync.
    func selectTarget(
        _ index: Int,
        reduceMotion: Bool,
        recordInspectIfSameTarget: Bool = false,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        let clamped = min(max(0, index), max(0, itemCount - 1))
        currentReduceMotion = reduceMotion
        if isDragging {
            isDragging = false
        }
        if !isSettled && clamped == targetIndex && recordInspectIfSameTarget {
            pendingInspectTarget = clamped
            return
        }
        pendingInspectTarget = recordInspectIfSameTarget && clamped == targetIndex ? clamped : nil
        if isSettled && clamped == committedIndex && abs(motionState.continuousQ - Double(clamped)) < Self.settlePositionTolerance {
            targetIndex = clamped
            motionState.continuousQ = Double(clamped)
            textOpacity = 1.0
            if recordInspectIfSameTarget {
                pendingInspectTarget = nil
                onTriggerPendingInspect?()
            }
            return
        }
        launchSpring(to: clamped, initialVelocity: currentVelocityQ, reduceMotion: reduceMotion, now: now)
    }

    func syncExternalIndex(_ index: Int, reduceMotion: Bool) {
        let clamped = min(max(0, index), max(0, itemCount - 1))
        guard clamped != targetIndex else { return }
        selectTarget(clamped, reduceMotion: reduceMotion)
    }

    func pause() {
        stopDisplayLink()
        if isDragging {
            isDragging = false
            motionState.continuousQ = Double(committedIndex)
            motionState.browsePageSettle = 1
            isSettled = true
            textOpacity = 1
        }
        if let spring = activeSpring {
            activeSpring = nil
            settledSampleStreak = 0
            pendingInspectTarget = nil
            let finalTarget = min(max(0, Int(spring.target.rounded())), max(0, itemCount - 1))
            motionState.continuousQ = Double(finalTarget)
            currentVelocityQ = 0
            commitSettledTarget(finalTarget, at: CACurrentMediaTime(), reduceMotion: true)
        } else if fadeInStartTime != nil {
            fadeInStartTime = nil
            textOpacity = 1.0
        }
        if let insp = inspectSpring {
            inspectSpring = nil
            inspectVelocity = 0
            motionState.inspectProgress = insp.target
        }
        for i in 0..<3 {
            if let ps = pageSprings[i] {
                pageSprings[i] = nil
                motionState.pageProgress[i] = ps.target
                pageVelocities[i] = 0
            }
        }
        if browseSettleStartTime != nil {
            browseSettleStartTime = nil
            motionState.browsePageSettle = 1.0
        }
    }

    /// Drives inspect camera (`ω=20, ζ=0.94`) and 3-layer staggered inner pages (`ω=21, ζ=0.78`, `0/28/56ms`, reverse on collapse).
    func setInspectTarget(
        _ inspecting: Bool,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime()
    ) {
        currentReduceMotion = reduceMotion
        let target: Double = inspecting ? 1.0 : 0.0
        if inspecting {
            activeSpring = nil
            fadeInStartTime = nil
            settledSampleStreak = 0
            pendingInspectTarget = nil
            isDragging = false
            motionState.continuousQ = Double(committedIndex)
            targetIndex = committedIndex
            currentVelocityQ = 0
            isSettled = true
            textOpacity = 1.0
            motionState.browsePageSettle = 1.0
        }
        if reduceMotion {
            inspectSpring = nil
            inspectVelocity = 0
            motionState.inspectProgress = target
            for i in 0..<3 {
                pageSprings[i] = nil
                pageVelocities[i] = 0
                motionState.pageProgress[i] = target
            }
            return
        }
        inspectSpring = SLArchiveSpring(
            omega: Self.inspectCameraOmega,
            zeta: Self.inspectCameraZeta,
            initialPosition: motionState.inspectProgress,
            initialVelocity: inspectVelocity,
            target: target
        )
        inspectStartTime = now
        // Stagger: open back->mid->front (0, 28, 56ms), collapse front->mid->back (56, 28, 0ms) (Spec 5.5)
        for i in 0..<3 {
            pageSprings[i] = SLArchiveSpring(
                omega: Self.pageFanOmega,
                zeta: Self.pageFanZeta,
                initialPosition: motionState.pageProgress[i],
                initialVelocity: pageVelocities[i],
                target: target
            )
            pageStartTimes[i] = now + Self.pageStaggerDelays[inspecting ? i : 2 - i]
        }
        startDisplayLinkIfNeeded()
    }

    /// Direct interactive pinch or downward-scroll unwind update for inspect progress `k` (Spec 6.3).
    func setInteractiveInspectProgress(_ k: Double) {
        let clamped = min(1.0, max(0.0, k))
        inspectSpring = nil
        inspectVelocity = 0
        for i in 0..<3 {
            pageSprings[i] = nil
            pageVelocities[i] = 0
        }
        motionState.inspectProgress = clamped
        let stagger = 0.16 * clamped * (1 - clamped)
        motionState.pageProgress = SIMD3(clamped + stagger, clamped, clamped - stagger)
    }

    func snapForInspect(reduceMotion: Bool = false) {
        setInspectTarget(true, reduceMotion: reduceMotion)
    }

    private func launchSpring(to target: Int, initialVelocity: Double, reduceMotion: Bool, now: CFTimeInterval) {
        targetIndex = target
        fadeInStartTime = nil
        settledSampleStreak = 0
        isSettled = false
        if target != committedIndex {
            // Guarantee old text cannot linger across an instant jump or fast switch.
            textOpacity = min(textOpacity, Self.dragTextOpacity(continuousQ: motionState.continuousQ, committedIndex: committedIndex))
        }
        if reduceMotion {
            stopDisplayLink()
            activeSpring = nil
            motionState.continuousQ = Double(target)
            currentVelocityQ = 0
            motionState.browsePageSettle = 1
            commitSettledTarget(target, at: now, reduceMotion: true)
            return
        }
        activeSpring = SLArchiveSpring(
            omega: SLArchiveSpring.horizontalSnapOmega,
            zeta: SLArchiveSpring.horizontalSnapZeta,
            initialPosition: motionState.continuousQ,
            initialVelocity: max(-16, min(16, initialVelocity)),
            target: Double(target)
        )
        springStartTime = now
        startDisplayLinkIfNeeded()
    }

    fileprivate func handleDisplayLinkTick(_ link: CADisplayLink) {
        advanceClock(to: link.targetTimestamp, reduceMotion: currentReduceMotion)
    }

    /// Deterministic clock advancement driven by `CADisplayLink` at runtime and exercisable directly in unit checks.
    func advanceClock(to timestamp: CFTimeInterval, reduceMotion: Bool) {
        var keepRunning = false

        if let spring = activeSpring {
            let elapsed = max(0.0, timestamp - springStartTime)
            let sample = spring.sample(at: elapsed)
            motionState.continuousQ = sample.position
            currentVelocityQ = sample.velocity
            motionState.browsePageSettle = min(motionState.browsePageSettle, Self.dragTextOpacity(
                continuousQ: sample.position, committedIndex: committedIndex
            ))

            if targetIndex == committedIndex {
                textOpacity = Self.dragTextOpacity(continuousQ: sample.position, committedIndex: committedIndex)
            } else {
                textOpacity = min(textOpacity, Self.dragTextOpacity(continuousQ: sample.position, committedIndex: committedIndex))
            }

            if abs(sample.position - spring.target) < Self.settlePositionTolerance &&
                abs(sample.velocity) < Self.settleVelocityTolerance {
                settledSampleStreak += 1
            } else {
                settledSampleStreak = 0
            }

            if settledSampleStreak >= Self.requiredSettledSamples {
                let settledTarget = min(max(0, Int(spring.target.rounded())), max(0, itemCount - 1))
                activeSpring = nil
                settledSampleStreak = 0
                motionState.continuousQ = Double(settledTarget)
                currentVelocityQ = 0
                commitSettledTarget(settledTarget, at: timestamp, reduceMotion: reduceMotion)
                if !reduceMotion && motionState.browsePageSettle < 1 {
                    browseSettleStartTime = timestamp - 0.18 * motionState.browsePageSettle
                    keepRunning = true
                } else {
                    motionState.browsePageSettle = 1.0
                }
            } else {
                keepRunning = true
            }
        }

        if let start = fadeInStartTime {
            let elapsed = max(0.0, timestamp - start)
            let progress = min(1.0, elapsed / Self.textFadeInDuration)
            let eased = 1.0 - (1.0 - progress) * (1.0 - progress)
            textOpacity = fadeInInitialOpacity + (1.0 - fadeInInitialOpacity) * eased
            if progress >= 1.0 {
                textOpacity = 1.0
                fadeInStartTime = nil
            } else {
                keepRunning = true
            }
        }

        if let bStart = browseSettleStartTime {
            let elapsed = max(0.0, timestamp - bStart)
            let t = min(1.0, elapsed / 0.18)
            motionState.browsePageSettle = t * t * (3.0 - 2.0 * t)
            if t >= 1.0 {
                motionState.browsePageSettle = 1.0
                browseSettleStartTime = nil
            } else {
                keepRunning = true
            }
        }

        if let insp = inspectSpring {
            let elapsed = max(0.0, timestamp - inspectStartTime)
            let sample = insp.sample(at: elapsed)
            motionState.inspectProgress = min(1.0, max(0.0, sample.position))
            inspectVelocity = sample.velocity
            if abs(sample.position - insp.target) < 0.003 && abs(sample.velocity) < 0.03 {
                motionState.inspectProgress = insp.target
                inspectVelocity = 0
                inspectSpring = nil
            } else {
                keepRunning = true
            }
        }

        for i in 0..<3 {
            guard let ps = pageSprings[i] else { continue }
            let elapsed = timestamp - pageStartTimes[i]
            if elapsed < 0 {
                keepRunning = true
                continue
            }
            let sample = ps.sample(at: elapsed)
            motionState.pageProgress[i] = max(0.0, min(1.10, sample.position))
            pageVelocities[i] = sample.velocity
            if abs(sample.position - ps.target) < 0.003 && abs(sample.velocity) < 0.03 {
                motionState.pageProgress[i] = ps.target
                pageVelocities[i] = 0
                pageSprings[i] = nil
            } else {
                keepRunning = true
            }
        }

        if !keepRunning && activeSpring == nil && fadeInStartTime == nil && inspectSpring == nil && browseSettleStartTime == nil {
            stopDisplayLink()
        }
    }

    private func commitSettledTarget(_ index: Int, at timestamp: CFTimeInterval, reduceMotion: Bool) {
        let changed = (committedIndex != index)
        if changed {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                textOpacity = 0.0
                committedIndex = index
                targetIndex = index
                isSettled = true
            }
            if index != lastHapticIndex {
                lastHapticIndex = index
                let generator = UISelectionFeedbackGenerator()
                generator.selectionChanged()
            }
            onCommitIndex?(index)
            if reduceMotion {
                textOpacity = 1.0
                fadeInStartTime = nil
                stopDisplayLink()
            } else {
                fadeInInitialOpacity = 0.0
                fadeInStartTime = timestamp
                startDisplayLinkIfNeeded()
            }
        } else {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                targetIndex = index
                isSettled = true
            }
            if reduceMotion || textOpacity >= 0.999 {
                textOpacity = 1.0
                fadeInStartTime = nil
                stopDisplayLink()
            } else {
                fadeInInitialOpacity = textOpacity
                fadeInStartTime = timestamp
                startDisplayLinkIfNeeded()
            }
        }

        let inspectGoal = pendingInspectTarget
        pendingInspectTarget = nil
        if inspectGoal == index {
            onTriggerPendingInspect?()
        }
    }

    private func startDisplayLinkIfNeeded() {
        guard displayLinkHandle.link == nil else { return }
        let proxy = SLArchiveDisplayLinkProxy(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(SLArchiveDisplayLinkProxy.step(_:)))
        let maxFPS = Float(max(60, UIScreen.main.maximumFramesPerSecond))
        if ProcessInfo.processInfo.isLowPowerModeEnabled || maxFPS <= 60 {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        } else {
            let cap = min(120, maxFPS)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, cap), maximum: cap, preferred: cap)
        }
        link.add(to: .main, forMode: .common)
        displayLinkHandle.link = link
    }

    private func stopDisplayLink() {
        displayLinkHandle.invalidate()
    }
}

/// Horizontal-axis `UIPanGestureRecognizer` implementing Spec 6.2 axis arbitration:
/// waits `7pt`, claims horizontal only when `|dx| > 1.25 * |dy|`, yields vertical or unresolved `12pt` diagonals to parent `ScrollView`.
final class SLHorizontalAxisPanGestureRecognizer: UIPanGestureRecognizer {
    private var initialLocation: CGPoint = .zero
    private var axisLocked = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        axisLocked = false
        if let touch = touches.first {
            initialLocation = touch.location(in: view)
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard !axisLocked, state == .possible, let touch = touches.first else { return }
        let current = touch.location(in: view)
        let dx = current.x - initialLocation.x
        let dy = current.y - initialLocation.y
        let distance = hypot(dx, dy)
        guard distance >= 7.0 else { return }
        if abs(dx) > 1.25 * abs(dy) {
            axisLocked = true
            state = .began
        } else if abs(dy) >= abs(dx) || distance >= 12.0 {
            state = .failed
        }
    }

    override func reset() {
        axisLocked = false
        initialLocation = .zero
        super.reset()
    }
}

/// Native UIKit stage gesture bridge replacing the hidden horizontal `ScrollView` + `dockedID`.
private struct SLArchiveStageGestureBridge: UIViewRepresentable {
    let isEnabled: Bool
    let onPanBegan: () -> Void
    let onPanChanged: (CGFloat, CGFloat) -> Void
    let onPanEnded: (CGFloat) -> Void
    let onTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false

        let pan = SLHorizontalAxisPanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handlePan(_:))
        )
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator

        let tap = UITapGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleTap(_:))
        )
        tap.cancelsTouchesInView = false
        tap.require(toFail: pan)
        tap.delegate = context.coordinator

        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(tap)
        context.coordinator.panRecognizer = pan
        context.coordinator.tapRecognizer = tap
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.parent = self
        uiView.isUserInteractionEnabled = isEnabled
        context.coordinator.panRecognizer?.isEnabled = isEnabled
        context.coordinator.tapRecognizer?.isEnabled = isEnabled
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: SLArchiveStageGestureBridge
        weak var panRecognizer: SLHorizontalAxisPanGestureRecognizer?
        weak var tapRecognizer: UITapGestureRecognizer?

        init(parent: SLArchiveStageGestureBridge) {
            self.parent = parent
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard parent.isEnabled, let view = recognizer.view else { return }
            let translation = recognizer.translation(in: view)
            let velocity = recognizer.velocity(in: view)
            switch recognizer.state {
            case .began:
                parent.onPanBegan()
                parent.onPanChanged(translation.x, velocity.x)
            case .changed:
                parent.onPanChanged(translation.x, velocity.x)
            case .ended, .cancelled, .failed:
                parent.onPanEnded(recognizer.state == .ended ? velocity.x : 0)
            default:
                break
            }
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard parent.isEnabled, recognizer.state == .ended, let view = recognizer.view else { return }
            parent.onTap(recognizer.location(in: view))
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled else { return false }
            guard gestureRecognizer === panRecognizer,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view else {
                return true
            }
            let translation = pan.translation(in: view)
            let velocity = pan.velocity(in: view)
            let dx = abs(translation.x) > 0.5 ? translation.x : velocity.x
            let dy = abs(translation.y) > 0.5 ? translation.y : velocity.y
            return abs(dx) > 1.25 * abs(dy)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer is UIScreenEdgePanGestureRecognizer
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
    }
}

// MARK: - 4. iOS 18+ Guarded Zoom Transition Source Helper

extension View {
    @ViewBuilder
    func slArchiveZoomSource<ID: Hashable>(id: ID, in namespace: Namespace.ID?, enabled: Bool = true) -> some View {
        if #available(iOS 18.0, *), enabled, let namespace {
            self.matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }
}

// MARK: - 5. Single-Instance Screen-Parallel Floating Label (Zero Cross-Module Numeric Ghosting)

struct SLArchiveFloatingFocusLabel: View {
    let item: SLGlassArchiveItem
    let interpolatedTint: Color
    let textOpacity: Double
    let isInspecting: Bool
    let placedBelowStage: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var cardWidth: CGFloat? {
        if placedBelowStage { return nil }
        return isInspecting ? 166.0 : 134.0
    }

    private var cardHeight: CGFloat? {
        if placedBelowStage { return nil }
        return isInspecting ? 108.0 : 86.0
    }

    private var cornerRadius: CGFloat {
        isInspecting ? 18.0 : 15.0
    }

    var body: some View {
        let hairline = 1.0 / max(1.0, displayScale)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: isInspecting ? 5 : 3) {
            HStack(alignment: .center, spacing: 5) {
                Circle()
                    .fill(interpolatedTint)
                    .frame(width: isInspecting ? 7.0 : 6.0, height: isInspecting ? 7.0 : 6.0)

                Text(item.title)
                    .font(.system(size: isInspecting ? 16 : 14, weight: .semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 4)

                Text(item.code)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(interpolatedTint)
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(item.heroNumber)
                    .font(.system(size: isInspecting ? 34 : 29, weight: .medium).monospacedDigit())
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.60)

                if !item.heroUnit.isEmpty {
                    Text(item.heroUnit)
                        .font(.system(size: isInspecting ? 13 : 12, weight: .medium))
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        }
        .padding(.horizontal, isInspecting ? 14 : 11)
        .padding(.vertical, isInspecting ? 11 : 9)
        .frame(
            maxWidth: placedBelowStage ? .infinity : cardWidth,
            minHeight: placedBelowStage ? 84 : cardHeight,
            maxHeight: placedBelowStage ? nil : cardHeight,
            alignment: .leading
        )
        .modifier(
            SLFloatingFocusGlassModifier(
                shape: shape,
                tint: interpolatedTint,
                hairline: hairline,
                scheme: scheme,
                reduceTransparency: reduceTransparency
            )
        )
        .opacity(textOpacity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("archive-focus-label")
        .accessibilityLabel("\(item.code) \(item.title)，\(item.heroNumber) \(item.heroUnit)，\(item.floatingCaption)")
    }
}

private struct SLFloatingFocusGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color
    let hairline: CGFloat
    let scheme: ColorScheme
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background {
                    shape
                        .fill(
                            scheme == .dark
                                ? SLStudyPalette.darkGlassBase
                                : SLStudyPalette.lightGlassBase
                        )
                        .overlay {
                            shape.fill(tint.opacity(scheme == .dark ? 0.16 : 0.10))
                        }
                        .overlay {
                            shape.strokeBorder(tint.opacity(0.45), lineWidth: max(1.0, hairline))
                        }
                }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular.tint(tint.opacity(scheme == .dark ? 0.20 : 0.14)), in: shape)
                    .overlay {
                        shape.strokeBorder(SLStudyPalette.topHighlight(for: scheme).opacity(0.55), lineWidth: hairline)
                    }
            } else {
                legacyMaterialBody(content)
            }
            #else
            legacyMaterialBody(content)
            #endif
        }
    }

    private func legacyMaterialBody(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background {
                shape.fill(tint.opacity(scheme == .dark ? 0.16 : 0.10))
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            SLStudyPalette.topHighlight(for: scheme),
                            tint.opacity(0.32),
                            SLStudyPalette.dividerColor(for: scheme)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: hairline
                )
            }
            .shadow(color: SLStudyPalette.ambientShadow(for: scheme), radius: 12, x: 0, y: 6)
    }
}

// MARK: - 6. Interactive 3D Curved Glass Archive Stage (Native Metal Optical Renderer + Safe Fallback)

struct SLGlassArchiveView: View {
    let items: [SLGlassArchiveItem]
    @ObservedObject var focusController: SLArchiveFocusController
    @ObservedObject var motionState: SLArchiveMotionState
    @Binding var isInspecting: Bool
    let stageHeight: CGFloat
    let isRenderingActive: Bool
    let lowPower: Bool
    var zoomNamespace: Namespace.ID? = nil
    var onStageFrameChange: ((CGRect) -> Void)? = nil
    let onOpenRoute: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var pinchStartInspectK: Double? = nil

    private var placeLabelBelowStage: Bool {
        dynamicTypeSize >= .xxLarge && !dynamicTypeSize.isAccessibilitySize
    }

    private var usesMetalStage: Bool {
        SLArchiveMetalContext.shared.isAvailable && !reduceTransparency
    }

    private var archiveTint: Color { SLArchiveOpticalPalette.lightColor(SLGlassArchiveProjection.lightSource) }

    /// Single source of truth for readable text: always reads `focusController.committedIndex`.
    private var committedItem: SLGlassArchiveItem {
        guard !items.isEmpty else { return SLGlassArchiveItem.fallbackPlaceholder }
        let idx = min(max(0, focusController.committedIndex), items.count - 1)
        return items[idx]
    }

    private var inspectTransitionAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.16)
            : .spring(response: 0.34, dampingFraction: 0.90)
    }

    var body: some View {
        VStack(spacing: placeLabelBelowStage ? 10 : 0) {
            GeometryReader { stageGeo in
                let stageWidth = max(240.0, stageGeo.size.width)
                let inspectFit = SLGlassArchiveProjection.inspectFit(
                    focalIndex: committedItem.index,
                    q: motionState.continuousQ,
                    stageWidth: stageWidth,
                    stageHeight: stageHeight,
                    inspectProgress: motionState.inspectProgress,
                    pageProgress: motionState.pageProgress
                )
                let floatingRect = SLGlassArchiveProjection.floatingLabelRect(
                    focalIndex: committedItem.index,
                    q: motionState.continuousQ,
                    stageWidth: stageWidth,
                    stageHeight: stageHeight,
                    inspectProgress: motionState.inspectProgress,
                    inspectFit: inspectFit
                )

                ZStack {
                    if usesMetalStage {
                        // 1a. Native Metal 24x12 curved glass stage (n=1.49 refraction, 3 staggered pages, real spill, embedded floating label)
                        SLArchiveMetalStageView(
                            items: items,
                            continuousQ: motionState.continuousQ,
                            committedIndex: focusController.committedIndex,
                            inspectProgress: motionState.inspectProgress,
                            pageProgress: motionState.pageProgress,
                            browsePageSettle: motionState.browsePageSettle,
                            textOpacity: focusController.textOpacity,
                            showFloatingLabel: !placeLabelBelowStage,
                            isInspecting: isInspecting,
                            isRenderingActive: isRenderingActive && scenePhase == .active,
                            lowPower: lowPower,
                            gestureEnabled: !isInspecting,
                            onPanBegan: {
                                focusController.beginDrag()
                            },
                            onPanChanged: { tx, vx in
                                focusController.updateDrag(translationX: tx, velocityX: vx, stageWidth: stageWidth)
                            },
                            onPanEnded: { vx in
                                focusController.endDrag(velocityX: vx, stageWidth: stageWidth, reduceMotion: reduceMotion)
                            },
                            onTap: { location in
                                handleStageTap(location, stageWidth: stageWidth, labelRect: floatingRect)
                            }
                        )
                        .zIndex(10)

                        // Native accessibility semantic mirrors (0 visual cost, exact projected coordinates for VoiceOver & UITests)
                        metalAccessibilityMirrors(
                            stageWidth: stageWidth,
                            floatingRect: floatingRect,
                            inspectFit: inspectFit
                        )
                        .allowsHitTesting(false)
                        .zIndex(20)
                    } else {
                        // 1b. Safe SwiftUI fallback (Simulator without Metal or Reduce Transparency)
                        darkOpticalFallbackBackdrop(stageWidth: stageWidth)
                            .allowsHitTesting(false)

                        fallbackVisualStage(stageWidth: stageWidth, inspectFit: inspectFit)
                            .allowsHitTesting(false)

                        if !placeLabelBelowStage && !isInspecting {
                            SLArchiveFloatingFocusLabel(
                                item: committedItem,
                                interpolatedTint: archiveTint,
                                textOpacity: focusController.textOpacity,
                                isInspecting: false,
                                placedBelowStage: false
                            )
                            .position(x: floatingRect.midX, y: floatingRect.midY)
                            .allowsHitTesting(false)
                            .zIndex(210)
                        }

                        SLArchiveStageGestureBridge(
                            isEnabled: !isInspecting,
                            onPanBegan: {
                                focusController.beginDrag()
                            },
                            onPanChanged: { tx, vx in
                                focusController.updateDrag(translationX: tx, velocityX: vx, stageWidth: stageWidth)
                            },
                            onPanEnded: { vx in
                                focusController.endDrag(velocityX: vx, stageWidth: stageWidth, reduceMotion: reduceMotion)
                            },
                            onTap: { location in
                                handleStageTap(location, stageWidth: stageWidth, labelRect: floatingRect)
                            }
                        )
                        .allowsHitTesting(!isInspecting)
                        .zIndex(220)
                    }

                    // Close-Up Inspect interactive chrome (bounded inside fixed stageHeight; zero height jump)
                    if isInspecting {
                        inspectInteractiveLayer(
                            stageWidth: stageWidth,
                            floatingRect: floatingRect
                        )
                        .transition(.opacity)
                        .zIndex(260)
                    }
                }
                .frame(width: stageWidth, height: stageHeight)
                .clipShape(RoundedRectangle(cornerRadius: scheme == .dark ? 0 : 20, style: .continuous))
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
                    if !rect.isEmpty {
                        onStageFrameChange?(rect)
                    }
                }
                .simultaneousGesture(pinchMagnifyGesture)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("glass-archive")
                .accessibilityLabel("专升本玻璃档案架")
                .accessibilityValue("\(committedItem.code) \(committedItem.title)，\(committedItem.metricSummary)")
                .accessibilityAdjustableAction { direction in
                    guard !isInspecting else { return }
                    switch direction {
                    case .increment:
                        let next = min(items.count - 1, focusController.targetIndex + 1)
                        if next != focusController.targetIndex {
                            focusController.selectTarget(next, reduceMotion: reduceMotion)
                        }
                    case .decrement:
                        let prev = max(0, focusController.targetIndex - 1)
                        if prev != focusController.targetIndex {
                            focusController.selectTarget(prev, reduceMotion: reduceMotion)
                        }
                    @unknown default:
                        break
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: stageHeight)
            .overlay(alignment: .bottom) {
                if isInspecting && !placeLabelBelowStage {
                    GeometryReader { geometry in
                        inspectDockBar(item: committedItem, tint: archiveTint, stageWidth: geometry.size.width)
                            .frame(maxWidth: .infinity)
                    }
                    .frame(height: 56)
                    .offset(y: 57)
                    .transition(.opacity)
                }
            }
            .zIndex(1)
            .padding(.horizontal, scheme == .dark ? 0 : 12)

            if placeLabelBelowStage {
                Button {
                    guard focusController.isSettled else { return }
                    if isInspecting {
                        commitOpenCurrentModule()
                    } else {
                        enterInspectMode()
                    }
                } label: {
                    SLArchiveFloatingFocusLabel(
                        item: committedItem,
                        interpolatedTint: archiveTint,
                        textOpacity: focusController.textOpacity,
                        isInspecting: isInspecting,
                        placedBelowStage: true
                    )
                }
                .buttonStyle(.plain)
                .disabled(!focusController.isSettled)
                .padding(.horizontal, 20)
            }
        }
        .onAppear {
            focusController.itemCount = max(1, items.count)
            focusController.onTriggerPendingInspect = {
                enterInspectMode()
            }
        }
        .onChange(of: items.count) { _, newCount in
            focusController.itemCount = max(1, newCount)
        }
        .onChange(of: isInspecting) { _, inspecting in
            focusController.setInspectTarget(inspecting, reduceMotion: reduceMotion)
        }
        .onChange(of: isRenderingActive) { _, active in
            if !active {
                focusController.pause()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                focusController.pause()
            }
        }
        .onDisappear {
            focusController.pause()
        }
    }

    // MARK: - Accessibility Semantic Mirrors for Metal Stage

    @ViewBuilder
    private func metalAccessibilityMirrors(
        stageWidth: CGFloat,
        floatingRect: CGRect,
        inspectFit: SLGlassArchiveProjection.InspectFit
    ) -> some View {
        let committedIdx = focusController.committedIndex
        ZStack {
            ForEach(items) { item in
                let pose = SLGlassArchiveProjection.pose(
                    index: item.index,
                    q: motionState.continuousQ,
                    stageWidth: stageWidth,
                    stageHeight: stageHeight,
                    inspectProgress: motionState.inspectProgress
                )
                let isFocal = item.index == committedIdx
                Color.clear
                    .frame(width: max(36, 44 * pose.scaleA), height: max(44, SLGlassArchiveProjection.sliceBaseHeight * pose.scaleB))
                    .slArchiveZoomSource(id: item.route, in: zoomNamespace, enabled: !reduceMotion)
                    .position(x: pose.centerX, y: pose.centerY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier(item.accessibilityID)
                    .accessibilityLabel("\(item.code) \(item.title)，\(item.metricSummary)")
                    .accessibilityValue(isFocal ? (isInspecting ? "近看态，可进入" : "当前焦点，轻点近看") : "轻点聚焦")
                    .accessibilityAction {
                        handleSliceTap(item.index)
                    }
                    .accessibilityAction(named: Text("直接进入")) {
                        guard focusController.isSettled else { return }
                        openModuleRoute(item.route)
                    }
            }

            if !placeLabelBelowStage {
                Color.clear
                    .frame(width: floatingRect.width, height: floatingRect.height)
                    .position(x: floatingRect.midX, y: floatingRect.midY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("archive-focus-label")
                    .accessibilityLabel("\(committedItem.code) \(committedItem.title)，\(committedItem.heroNumber) \(committedItem.heroUnit)，\(committedItem.floatingCaption)")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction {
                        if isInspecting { commitOpenCurrentModule() } else { enterInspectMode() }
                    }
            }
        }
        .frame(width: stageWidth, height: stageHeight)
    }

    // MARK: - Dark Optical Fallback Stage (Non-Metal / Reduce Transparency)

    private func darkOpticalFallbackBackdrop(stageWidth: CGFloat) -> some View {
        let focalPose = SLGlassArchiveProjection.pose(
            index: committedItem.index,
            q: motionState.continuousQ,
            stageWidth: stageWidth,
            stageHeight: stageHeight,
            inspectProgress: motionState.inspectProgress
        )
        return ZStack {
            LinearGradient(
                stops: [
                    .init(color: SLArchiveOpticalPalette.voidTop, location: 0.0),
                    .init(color: SLArchiveOpticalPalette.voidMid, location: 0.5),
                    .init(color: SLArchiveOpticalPalette.voidBottom, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            if !reduceTransparency {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [archiveTint.opacity(0.16), .clear],
                            center: .center,
                            startRadius: 4,
                            endRadius: stageWidth * 0.28
                        )
                    )
                    .frame(width: stageWidth * 0.56, height: stageHeight * 0.22)
                    .position(x: focalPose.centerX, y: focalPose.centerY)
            }
        }
    }

    @ViewBuilder
    private func fallbackVisualStage(
        stageWidth: CGFloat,
        inspectFit: SLGlassArchiveProjection.InspectFit
    ) -> some View {
        let focalTint = archiveTint
        let committedIdx = focusController.committedIndex
        ZStack {
            ForEach(items) { item in
                let pose = SLGlassArchiveProjection.pose(
                    index: item.index,
                    q: motionState.continuousQ,
                    stageWidth: stageWidth,
                    stageHeight: stageHeight,
                    inspectProgress: motionState.inspectProgress
                )
                let isFocal = item.index == committedIdx
                let sliceOpacity = isFocal ? 1.0 : 1.0 - 0.33 * motionState.inspectProgress

                SLArchiveSliceSurface(
                    item: item,
                    signedDistance: pose.signedDistance,
                    focusWeight: pose.focusWeight,
                    activeFocalColor: focalTint,
                    settleMultiplier: CGFloat(motionState.browsePageSettle),
                    inspectProgress: isFocal ? CGFloat(motionState.inspectProgress) : 0,
                    lowPower: lowPower
                )
                .saturation(0)
                .colorMultiply(Color(red: 1 - 0.84 * Double(pose.focusWeight),
                                     green: 1, blue: 1 - 0.45 * Double(pose.focusWeight)))
                .scaleEffect(pose.scaleB * 0.86)
                .slArchiveZoomSource(id: item.route, in: zoomNamespace, enabled: !reduceMotion)
                .opacity(sliceOpacity)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(item.accessibilityID)
                .accessibilityLabel("\(item.code) \(item.title)，\(item.metricSummary)")
                .accessibilityValue(isFocal ? (isInspecting ? "近看态，可进入" : "当前焦点，轻点近看") : "轻点聚焦")
                .accessibilityAction {
                    handleSliceTap(item.index)
                }
                .accessibilityAction(named: Text("直接进入")) {
                    guard focusController.isSettled else { return }
                    openModuleRoute(item.route)
                }
                .rotation3DEffect(
                    .degrees(reduceMotion ? -34.0 : pose.yawDegrees),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: SLGlassArchiveProjection.perspective
                )
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0.0 : pose.pitchDegrees),
                    axis: (x: 1, y: 0, z: 0),
                    perspective: SLGlassArchiveProjection.perspective
                )
                .position(x: pose.centerX, y: pose.centerY)
                .zIndex(pose.zIndex)
            }
        }
        .scaleEffect(inspectFit.zoomScale, anchor: UnitPoint(x: inspectFit.pivot.x / stageWidth,
                                                            y: inspectFit.pivot.y / stageHeight))
        .offset(inspectFit.shift)
        .frame(width: stageWidth, height: stageHeight)
    }

    // MARK: - Inspect Interactive Layer (`archive-inspect` + `archive-open` + `44×44` Close)

    @ViewBuilder
    private func inspectInteractiveLayer(stageWidth: CGFloat, floatingRect: CGRect) -> some View {
        let item = committedItem
        let tint = archiveTint

        ZStack {
            // Blank stage area tap dismisses Inspect State back to Browse State
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture {
                    exitInspectMode()
                }
                .accessibilityHidden(true)

            ZStack {
                if !placeLabelBelowStage {
                    if usesMetalStage {
                        // Metal already renders the enlarged floating glass label + glyph in the same drawable;
                        // provide an exact transparent hit zone over it to open the module on tap.
                        Color.clear
                            .frame(width: floatingRect.width, height: floatingRect.height)
                            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .position(x: floatingRect.midX, y: floatingRect.midY)
                            .onTapGesture {
                                commitOpenCurrentModule()
                            }
                    } else {
                        SLArchiveFloatingFocusLabel(
                            item: item,
                            interpolatedTint: tint,
                            textOpacity: 1.0,
                            isInspecting: true,
                            placedBelowStage: false
                        )
                        .position(x: floatingRect.midX, y: floatingRect.midY)
                        .onTapGesture {
                            commitOpenCurrentModule()
                        }
                    }
                } else {
                    inspectDockBar(item: item, tint: archiveTint, stageWidth: stageWidth)
                        .position(x: stageWidth * 0.5, y: stageHeight - 32)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("archive-inspect")

            // Top-right 44 × 44pt reachable close button
            Button {
                exitInspectMode()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(Color.black.opacity(0.56))
                            .overlay {
                                Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
                            }
                    )
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭近看")
            .accessibilityIdentifier("archive-inspect-close")
            .position(x: stageWidth - 34.0, y: 26.0)
        }
        .frame(width: stageWidth, height: stageHeight)
    }

    private func inspectDockBar(item: SLGlassArchiveItem, tint: Color, stageWidth: CGFloat) -> some View {
        let barShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2.5) {
                ForEach(Array(item.inspectHighlights.prefix(2).enumerated()), id: \.offset) { idx, line in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(idx == 0 ? tint : Color.white.opacity(0.45))
                            .frame(width: 4.5, height: 4.5)
                        Text(line)
                            .font(.caption.monospacedDigit().weight(idx == 0 ? .medium : .regular))
                            .foregroundStyle(idx == 0 ? Color.white : Color.white.opacity(0.76))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                }
            }

            Spacer(minLength: 6)

            Button {
                commitOpenCurrentModule()
            } label: {
                HStack(spacing: 5) {
                    Text("进入")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 16)
                .frame(minWidth: 78, minHeight: 44)
                .background(tint.opacity(0.19), in: Capsule())
                .overlay { Capsule().strokeBorder(tint.opacity(0.52), lineWidth: 0.6) }
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(SLObsidianPressStyle())
            .accessibilityIdentifier("archive-open")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .frame(width: max(220.0, min(353.0, stageWidth - 36.0)))
        .background {
            barShape
                .fill(Color(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 24.0 / 255.0).opacity(0.88))
                .overlay {
                    barShape.strokeBorder(tint.opacity(0.45), lineWidth: 0.9)
                }
        }
    }

    /// Continuous pinch-to-inspect per Spec 6.3:
    /// from browse `k = clamp((m - 1) / 0.34, 0, 1)`, from inspect `clamp(k0 + (m - 1) / 0.34, 0, 1)`, snap at `0.5`.
    private var pinchMagnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard focusController.isSettled else { return }
                if pinchStartInspectK == nil {
                    pinchStartInspectK = motionState.inspectProgress
                }
                let startK = pinchStartInspectK ?? (isInspecting ? 1.0 : 0.0)
                let nextK = min(1.0, max(0.0, startK + Double(value.magnification - 1.0) / 0.34))
                focusController.setInteractiveInspectProgress(nextK)
            }
            .onEnded { value in
                guard let startK = pinchStartInspectK else { return }
                pinchStartInspectK = nil
                let finalK = min(1.0, max(0.0, startK + Double(value.magnification - 1.0) / 0.34))
                if finalK >= 0.5 {
                    enterInspectMode()
                } else {
                    exitInspectMode()
                }
            }
    }

    // MARK: - Interaction State Transitions

    private func enterInspectMode() {
        guard focusController.isSettled else { return }
        if !isInspecting {
            let impact = UIImpactFeedbackGenerator(style: .light)
            impact.impactOccurred()
        } else {
            focusController.setInspectTarget(true, reduceMotion: reduceMotion)
            return
        }
        withAnimation(inspectTransitionAnimation) {
            isInspecting = true
        }
    }

    private func exitInspectMode() {
        guard isInspecting else {
            focusController.setInspectTarget(false, reduceMotion: reduceMotion)
            return
        }
        withAnimation(inspectTransitionAnimation) {
            isInspecting = false
        }
    }

    private func commitOpenCurrentModule() {
        guard focusController.isSettled else { return }
        let clamped = min(max(0, focusController.committedIndex), max(0, items.count - 1))
        guard items.indices.contains(clamped) else { return }
        openModuleRoute(items[clamped].route)
    }

    private func openModuleRoute(_ route: String) {
        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()
        if isInspecting {
            focusController.setInspectTarget(false, reduceMotion: true)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                isInspecting = false
            }
        }
        onOpenRoute(route)
    }

    private func handleStageTap(_ location: CGPoint, stageWidth: CGFloat, labelRect: CGRect) {
        guard !isInspecting else { return }
        if !placeLabelBelowStage && focusController.isSettled && labelRect.contains(location) {
            enterInspectMode()
            return
        }
        guard let tapped = SLGlassArchiveProjection.hitTest(
            point: location,
            count: items.count,
            q: motionState.continuousQ,
            stageWidth: stageWidth,
            stageHeight: stageHeight,
            inspectProgress: motionState.inspectProgress
        ) else { return }
        handleSliceTap(tapped)
    }

    private func handleSliceTap(_ targetIndex: Int) {
        guard items.indices.contains(targetIndex) else { return }
        if isInspecting {
            if targetIndex == focusController.committedIndex {
                openModuleRoute(items[targetIndex].route)
            } else {
                exitInspectMode()
            }
            return
        }
        if focusController.isSettled && targetIndex == focusController.committedIndex {
            enterInspectMode()
        } else {
            focusController.selectTarget(
                targetIndex,
                reduceMotion: reduceMotion,
                recordInspectIfSameTarget: true
            )
        }
    }
}
