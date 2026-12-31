import SwiftUI
import UIKit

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

// MARK: - 2. 3D Curved Glass Spatial Coordinates & C1-Continuous Projection

enum SLGlassArchiveProjection {
    static let referenceStageWidth: CGFloat = 393.0
    static let stageHeight: CGFloat = 272.0
    static let inspectStageHeight: CGFloat = 340.0
    static let scrollStep: CGFloat = 104.0
    static let perspective: CGFloat = 0.34
    static let basePitchDegrees: Double = -5.0

    struct SlicePose: Equatable {
        let signedDistance: Double
        let absDistance: Double
        let angleDegrees: Double
        let offsetXAt393: Double
        let centerX: CGFloat
        let centerY: CGFloat
        let scale: CGFloat
        let zIndex: Double
        let focusWeight: CGFloat
    }

    /// Y-axis oblique perspective angle:
    /// - Normal browse (`inspectProgress = 0`): `50° + 33° * (1 - exp(-0.74 * r))` (`50°` at focus, `~82°` far).
    /// - Close-up inspect (`inspectProgress = 1`): focal slice unfolds from `50°` down to `36°`.
    static func angleDegrees(forDistance r: Double, inspectProgress: Double = 0.0) -> Double {
        let clamped = max(0.0, r)
        let baseAngle = 50.0 + 33.0 * (1.0 - exp(-0.74 * clamped))
        let inspect = min(1.0, max(0.0, inspectProgress))
        guard inspect > 0.0001 else { return baseAngle }
        let focalRelief = 14.0 * inspect * exp(-3.2 * clamped * clamped)
        return baseAngle - focalRelief
    }

    /// C1-continuous horizontal spacing at `r = 1` (`X(1) = 88`, `X'(1-) = X'(1+) = 56`):
    /// - `r <= 1`: `88 * r + 32 * r² * (1 - r)`
    /// - `r > 1`:  `88 + 112 * (1 - exp(-0.50 * (r - 1)))`
    static func horizontalOffset(forDistance r: Double) -> Double {
        let clamped = max(0.0, r)
        if clamped <= 1.0 {
            return 88.0 * clamped + 32.0 * clamped * clamped * (1.0 - clamped)
        }
        return 88.0 + 112.0 * (1.0 - exp(-0.50 * (clamped - 1.0)))
    }

    /// Depth scale: `1 - 0.20 * (1 - exp(-0.65 * r))`
    static func scale(forDistance r: Double) -> CGFloat {
        let clamped = max(0.0, r)
        return CGFloat(1.0 - 0.20 * (1.0 - exp(-0.65 * clamped)))
    }

    /// Vertical arc: `136 - 7 * exp(-1.6 * r²) + 8 * (1 - exp(-0.45 * r))`
    static func centerY(forDistance r: Double) -> CGFloat {
        let clamped = max(0.0, r)
        let y = 136.0 - 7.0 * exp(-1.6 * clamped * clamped) + 8.0 * (1.0 - exp(-0.45 * clamped))
        return CGFloat(y)
    }

    /// Smoothstep focus weight: `t = clamp(1 - |d| / 0.80, 0, 1)`, `focus = t²(3 - 2t)`
    static func focusWeight(forSignedDistance d: Double) -> CGFloat {
        let t = min(1.0, max(0.0, 1.0 - abs(d) / 0.80))
        return CGFloat(t * t * (3.0 - 2.0 * t))
    }

    static func pose(index: Int, q: Double, stageWidth: CGFloat, inspectProgress: Double = 0.0) -> SlicePose {
        let w = max(240.0, stageWidth)
        let d = Double(index) - q
        let r = abs(d)
        let signD: Double = d == 0.0 ? 0.0 : (d > 0.0 ? 1.0 : -1.0)
        let rawX = horizontalOffset(forDistance: r)
        let cx = w * 0.5 + CGFloat(signD * rawX) * (w / referenceStageWidth)
        let cy = centerY(forDistance: r)
        let sc = scale(forDistance: r)
        return SlicePose(
            signedDistance: d,
            absDistance: r,
            angleDegrees: angleDegrees(forDistance: r, inspectProgress: inspectProgress),
            offsetXAt393: rawX,
            centerX: cx,
            centerY: cy,
            scale: sc,
            zIndex: 100.0 - r,
            focusWeight: focusWeight(forSignedDistance: d)
        )
    }

    /// Cosine-projected 2D hit rectangle in stage coordinates so neighbor taps land accurately on the visible oblique plate.
    static func hitRect(index: Int, q: Double, stageWidth: CGFloat) -> CGRect {
        let p = pose(index: index, q: q, stageWidth: stageWidth)
        let rad = p.angleDegrees * .pi / 180.0
        let projectedW = max(26.0, SLArchiveSliceSurface.sliceWidth * CGFloat(cos(rad)) * p.scale)
        let projectedH = SLArchiveSliceSurface.sliceHeight * p.scale
        return CGRect(
            x: p.centerX - projectedW * 0.5,
            y: p.centerY - projectedH * 0.5,
            width: projectedW,
            height: projectedH
        )
    }

    /// Front-face priority + Voronoi horizontal partition so every visible slice (`0..<8`) is cleanly hittable at its 3D center.
    static func hitTest(point: CGPoint, count: Int, q: Double, stageWidth: CGFloat) -> Int? {
        guard count > 0 else { return nil }
        let poses = (0..<count).map { pose(index: $0, q: q, stageWidth: stageWidth) }
        if let focalIdx = (0..<count).min(by: { poses[$0].absDistance < poses[$1].absDistance }),
           poses[focalIdx].absDistance < 0.45 {
            let rawFocalRect = hitRect(index: focalIdx, q: q, stageWidth: stageWidth)
            let maxSafeHalfW = min(rawFocalRect.width * 0.5, 42.0 * (stageWidth / referenceStageWidth))
            let safeFocalRect = CGRect(
                x: poses[focalIdx].centerX - maxSafeHalfW,
                y: rawFocalRect.minY - 6.0,
                width: maxSafeHalfW * 2.0,
                height: rawFocalRect.height + 12.0
            )
            if safeFocalRect.contains(point) {
                return focalIdx
            }
        }
        let withinBand = (0..<count).filter { idx in
            let p = poses[idx]
            let halfH = SLArchiveSliceSurface.sliceHeight * p.scale * 0.5 + 14.0
            return point.y >= (p.centerY - halfH) && point.y <= (p.centerY + halfH)
        }
        let pool = withinBand.isEmpty ? Array(0..<count) : withinBand
        return pool.min { idxA, idxB in
            abs(point.x - poses[idxA].centerX) < abs(point.x - poses[idxB].centerX)
        }
    }
}

// MARK: - 3. iOS 18+ Guarded Zoom Transition Source Helper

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

// MARK: - 4. Single-Instance Screen-Parallel Floating Label (A2.4.1)

struct SLArchiveFloatingFocusLabel: View {
    let item: SLGlassArchiveItem
    let interpolatedTint: Color
    let isInspecting: Bool
    let placedBelowStage: Bool

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var cardWidth: CGFloat? {
        if placedBelowStage { return nil }
        return isInspecting ? 208.0 : 158.0
    }

    private var cardHeight: CGFloat? {
        if placedBelowStage { return nil }
        return isInspecting ? 140.0 : 106.0
    }

    private var cornerRadius: CGFloat {
        isInspecting ? 24.0 : 20.0
    }

    var body: some View {
        let hairline = 1.0 / max(1.0, displayScale)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        VStack(alignment: .leading, spacing: isInspecting ? 6 : 4) {
            HStack(alignment: .center, spacing: 6) {
                Circle()
                    .fill(interpolatedTint)
                    .frame(width: isInspecting ? 7.5 : 6.5, height: isInspecting ? 7.5 : 6.5)

                Text(item.title)
                    .font(.system(size: isInspecting ? 18 : 15, weight: .semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)

                Spacer(minLength: 4)

                Text(item.code)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(interpolatedTint)
            }

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(item.heroNumber)
                    .font(.system(size: isInspecting ? 46 : 36, weight: .medium).monospacedDigit())
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.58)
                    .contentTransition(.numericText())

                if !item.heroUnit.isEmpty {
                    Text(item.heroUnit)
                        .font(.system(size: isInspecting ? 12.5 : 11, weight: .medium))
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }

            Text(item.floatingCaption)
                .font(.system(size: isInspecting ? 14 : 12, weight: .regular).monospacedDigit())
                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                .lineLimit(placedBelowStage ? 2 : 1)
                .minimumScaleFactor(0.78)
        }
        .padding(.horizontal, isInspecting ? 16 : 13)
        .padding(.vertical, isInspecting ? 14 : 11)
        .frame(
            maxWidth: placedBelowStage ? .infinity : cardWidth,
            minHeight: placedBelowStage ? 96 : cardHeight,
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

// MARK: - 5. Interactive 3D Curved Glass Archive Stage (Browse <-> Inspect -> Business Page)

struct SLGlassArchiveView: View {
    let items: [SLGlassArchiveItem]
    @Binding var focusedIndex: Int
    @Binding var isInspecting: Bool
    let lowPower: Bool
    var zoomNamespace: Namespace.ID? = nil
    var onFirstFrameReady: (() -> Void)? = nil
    let onOpenRoute: (String) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var dockedID: Int? = SLStudyHallSnapshot.defaultFocusIndex
    @State private var continuousQ: Double = Double(SLStudyHallSnapshot.defaultFocusIndex)
    @State private var rawScrollQ: Double = Double(SLStudyHallSnapshot.defaultFocusIndex)
    @State private var didPositionInitialFocus = false
    @State private var didReportFirstFrame = false
    @State private var settleMultiplier: CGFloat = 1.0
    @State private var inspectPullOffset: CGFloat = 0
    @State private var didCommitInspectPull = false
    @State private var lastHapticIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    @State private var lastHapticTime: TimeInterval = 0
    @State private var lastSampleQ: Double = Double(SLStudyHallSnapshot.defaultFocusIndex)
    @State private var lastSampleTime: TimeInterval = 0
    @State private var estimatedVelocityQ: Double = 0

    private static let railSpaceName = "sl-glass-archive-rail"

    private var placeLabelBelowStage: Bool {
        dynamicTypeSize >= .xxLarge && !dynamicTypeSize.isAccessibilitySize
    }

    private var currentStageHeight: CGFloat {
        isInspecting ? SLGlassArchiveProjection.inspectStageHeight : SLGlassArchiveProjection.stageHeight
    }

    /// Continuous RGB-interpolated theme color driven by `continuousQ` so both floating label and neighbor bleed glide seamlessly.
    private var interpolatedFocalColor: Color {
        guard !items.isEmpty else { return SLStudyPalette.moduleColor(.practice, for: scheme) }
        let clampedQ = min(Double(items.count - 1), max(0.0, continuousQ))
        let lower = min(max(0, Int(floor(clampedQ))), items.count - 1)
        let upper = min(max(0, lower + 1), items.count - 1)
        let fraction = clampedQ - Double(lower)
        return SLStudyPalette.interpolatedModuleColor(
            from: items[lower].kind,
            to: items[upper].kind,
            fraction: fraction,
            for: scheme
        )
    }

    private var activeFloatingItem: SLGlassArchiveItem {
        guard !items.isEmpty else {
            return SLGlassArchiveItem.fallbackPlaceholder
        }
        let nearest = min(max(0, Int(continuousQ.rounded())), items.count - 1)
        return items[nearest]
    }

    private var inspectTransitionAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.16)
            : .spring(response: 0.38, dampingFraction: 0.89)
    }

    var body: some View {
        VStack(spacing: placeLabelBelowStage ? 12 : 0) {
            GeometryReader { stageGeo in
                let stageWidth = max(240.0, stageGeo.size.width)
                let sideInset = max(0.0, (stageWidth - SLGlassArchiveProjection.scrollStep) * 0.5)

                ScrollViewReader { reader in
                    ZStack {
                        // 1. Stationary viewport 3D glass stage (scales to 1.30x in Inspect State, neighbors at 55% opacity)
                        visualStage(stageWidth: stageWidth, reader: reader)
                            .scaleEffect(isInspecting && !reduceMotion ? 1.30 : 1.0, anchor: .center)
                            .offset(y: isInspecting ? -10 : 0)
                            .allowsHitTesting(false)

                        // 2. Single-instance screen-parallel floating focus label (when not moved below stage for XXL Dynamic Type)
                        if !placeLabelBelowStage && !isInspecting {
                            let widthRatio = stageWidth / SLGlassArchiveProjection.referenceStageWidth
                            SLArchiveFloatingFocusLabel(
                                item: activeFloatingItem,
                                interpolatedTint: interpolatedFocalColor,
                                isInspecting: false,
                                placedBelowStage: false
                            )
                            .position(
                                x: stageWidth * 0.5 - 54.0 * widthRatio,
                                y: SLGlassArchiveProjection.stageHeight * 0.5 - 16.0
                            )
                            .allowsHitTesting(false)
                            .zIndex(210)
                        }

                        // 3. Native iOS 17 horizontal magnetic rail (active in Browse State)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 0) {
                                ForEach(items) { item in
                                    Color.clear
                                        .frame(
                                            width: SLGlassArchiveProjection.scrollStep,
                                            height: SLGlassArchiveProjection.stageHeight
                                        )
                                        .id(item.index)
                                        .accessibilityHidden(true)
                                }
                            }
                            .scrollTargetLayout()
                            .background {
                                Color.clear
                                    .onGeometryChange(for: CGFloat.self) { proxy in
                                        proxy.frame(in: .named(Self.railSpaceName)).minX
                                    } action: { minX in
                                        updateContinuousScroll(minX: minX, sideInset: sideInset)
                                    }
                            }
                        }
                        .coordinateSpace(name: Self.railSpaceName)
                        .contentMargins(.horizontal, sideInset, for: .scrollContent)
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $dockedID)
                        .scrollDisabled(isInspecting)
                        .allowsHitTesting(!isInspecting)
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            guard !isInspecting else { return }
                            guard let tapped = SLGlassArchiveProjection.hitTest(
                                point: location,
                                count: items.count,
                                q: continuousQ,
                                stageWidth: stageWidth
                            ) else { return }
                            handleSliceTap(tapped, reader: reader)
                        }
                        .onAppear {
                            if !didReportFirstFrame, stageGeo.size.width > 100 {
                                didReportFirstFrame = true
                                DispatchQueue.main.async {
                                    onFirstFrameReady?()
                                }
                            }
                            guard !didPositionInitialFocus else { return }
                            let initial = min(max(0, focusedIndex), max(0, items.count - 1))
                            dockedID = initial
                            continuousQ = Double(initial)
                            lastHapticIndex = initial
                            reader.scrollTo(initial, anchor: .center)
                            DispatchQueue.main.async {
                                if abs(rawScrollQ - Double(initial)) > 0.20 {
                                    dockedID = initial
                                    reader.scrollTo(initial, anchor: .center)
                                }
                                continuousQ = Double(initial)
                                didPositionInitialFocus = true
                            }
                        }
                        .onChange(of: stageWidth) { _, newW in
                            if !didReportFirstFrame, newW > 100 {
                                didReportFirstFrame = true
                                onFirstFrameReady?()
                            }
                            guard didPositionInitialFocus, items.indices.contains(focusedIndex) else { return }
                            dockedID = focusedIndex
                            reader.scrollTo(focusedIndex, anchor: .center)
                        }
                        .onChange(of: dockedID) { _, newDocked in
                            guard didPositionInitialFocus, let newDocked, items.indices.contains(newDocked) else { return }
                            if focusedIndex != newDocked {
                                focusedIndex = newDocked
                            }
                            handleDockedFocusArrival(newDocked)
                        }
                        .onChange(of: focusedIndex) { _, externalTarget in
                            guard didPositionInitialFocus,
                                  items.indices.contains(externalTarget),
                                  dockedID != externalTarget else { return }
                            scrollToSlice(externalTarget, reader: reader)
                        }

                        // 4. Close-Up Inspect Overlay (A2.4.2: 208×140 label at (-44, -24), 44×44 close, key items + "进入" + local pull-up)
                        if isInspecting {
                            inspectInteractiveLayer(stageWidth: stageWidth)
                                .transition(.opacity)
                                .zIndex(260)
                        }
                    }
                    .frame(width: stageWidth, height: currentStageHeight)
                    .simultaneousGesture(pinchMagnifyGesture)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("glass-archive")
                    .accessibilityLabel("专升本玻璃档案架")
                    .accessibilityValue("\(activeFloatingItem.code) \(activeFloatingItem.title)，\(activeFloatingItem.metricSummary)")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment:
                            let next = min(items.count - 1, focusedIndex + 1)
                            if next != focusedIndex {
                                scrollToSlice(next, reader: reader)
                            }
                        case .decrement:
                            let prev = max(0, focusedIndex - 1)
                            if prev != focusedIndex {
                                scrollToSlice(prev, reader: reader)
                            }
                        @unknown default:
                            break
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: currentStageHeight)

            if placeLabelBelowStage {
                Button {
                    if isInspecting {
                        commitOpenCurrentModule()
                    } else {
                        enterInspectMode()
                    }
                } label: {
                    SLArchiveFloatingFocusLabel(
                        item: activeFloatingItem,
                        interpolatedTint: interpolatedFocalColor,
                        isInspecting: isInspecting,
                        placedBelowStage: true
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: - 3D Slices Stage

    @ViewBuilder
    private func visualStage(stageWidth: CGFloat, reader: ScrollViewProxy) -> some View {
        let focalTint = interpolatedFocalColor
        let inspectAmount: Double = isInspecting ? 1.0 : 0.0
        ZStack {
            ForEach(items) { item in
                let pose = SLGlassArchiveProjection.pose(
                    index: item.index,
                    q: continuousQ,
                    stageWidth: stageWidth,
                    inspectProgress: inspectAmount
                )
                let isFocal = item.index == focusedIndex
                let sliceOpacity: Double = isInspecting ? (isFocal ? 1.0 : 0.55) : 1.0

                SLArchiveSliceSurface(
                    item: item,
                    signedDistance: pose.signedDistance,
                    focusWeight: pose.focusWeight,
                    activeFocalColor: focalTint,
                    settleMultiplier: isFocal ? settleMultiplier : 1.0,
                    inspectProgress: isFocal ? CGFloat(inspectAmount) : 0,
                    lowPower: lowPower
                )
                .slArchiveZoomSource(id: item.route, in: zoomNamespace, enabled: !reduceMotion)
                .opacity(sliceOpacity)
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(item.accessibilityID)
                .accessibilityLabel("\(item.code) \(item.title)，\(item.metricSummary)")
                .accessibilityValue(isFocal ? (isInspecting ? "近看态，可进入" : "当前焦点，轻点近看") : "轻点聚焦")
                .accessibilityAction {
                    handleSliceTap(item.index, reader: reader)
                }
                .accessibilityAction(named: Text("直接进入")) {
                    openModuleRoute(item.route)
                }
                .scaleEffect(reduceMotion ? (0.92 + 0.08 * pose.focusWeight) : pose.scale)
                .rotation3DEffect(
                    .degrees(reduceMotion ? -34.0 : -pose.angleDegrees),
                    axis: (x: 0, y: 1, z: 0),
                    perspective: SLGlassArchiveProjection.perspective
                )
                .rotation3DEffect(
                    .degrees(reduceMotion ? 0.0 : SLGlassArchiveProjection.basePitchDegrees),
                    axis: (x: 1, y: 0, z: 0),
                    perspective: SLGlassArchiveProjection.perspective
                )
                .position(
                    x: pose.centerX,
                    y: pose.centerY + (isInspecting ? 12.0 : 0.0)
                )
                .zIndex(pose.zIndex)
            }
        }
        .frame(width: stageWidth, height: currentStageHeight)
    }

    // MARK: - Inspect Interactive Layer (`archive-inspect` + `archive-open` + `44×44` Close + Local Pull-Out)

    @ViewBuilder
    private func inspectInteractiveLayer(stageWidth: CGFloat) -> some View {
        let item = activeFloatingItem
        let tint = interpolatedFocalColor
        let widthRatio = stageWidth / SLGlassArchiveProjection.referenceStageWidth

        ZStack {
            // Blank stage area tap dismisses Inspect State back to Browse State
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture {
                    exitInspectMode()
                }
                .accessibilityHidden(true)

            // Card-scoped inspect unit: enlarged floating label + key items + explicit "进入" button + local upward pull-out
            ZStack {
                if !placeLabelBelowStage {
                    SLArchiveFloatingFocusLabel(
                        item: item,
                        interpolatedTint: tint,
                        isInspecting: true,
                        placedBelowStage: false
                    )
                    .offset(y: inspectPullOffset)
                    .position(
                        x: stageWidth * 0.5 - 44.0 * widthRatio,
                        y: currentStageHeight * 0.5 - 38.0
                    )
                    .onTapGesture {
                        commitOpenCurrentModule()
                    }
                }

                inspectDockBar(item: item, tint: tint, stageWidth: stageWidth)
                    .offset(y: inspectPullOffset * 0.65)
                    .position(
                        x: stageWidth * 0.5,
                        y: currentStageHeight - 36.0
                    )
            }
            .gesture(inspectCardPullOutGesture)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("archive-inspect")

            // Top-right 44 × 44pt reachable close button
            Button {
                exitInspectMode()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(
                                scheme == .dark
                                    ? SLStudyPalette.darkGlassBase.opacity(0.92)
                                    : SLStudyPalette.lightGlassBase.opacity(0.92)
                            )
                            .overlay {
                                Circle().strokeBorder(SLStudyPalette.dividerColor(for: scheme), lineWidth: 0.8)
                            }
                    )
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭近看")
            .accessibilityIdentifier("archive-inspect-close")
            .position(x: stageWidth - 36.0, y: 28.0)
        }
        .frame(width: stageWidth, height: currentStageHeight)
    }

    private func inspectDockBar(item: SLGlassArchiveItem, tint: Color, stageWidth: CGFloat) -> some View {
        let barShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2.5) {
                ForEach(Array(item.inspectHighlights.prefix(2).enumerated()), id: \.offset) { idx, line in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(idx == 0 ? tint : SLStudyPalette.tertiaryInk(for: scheme))
                            .frame(width: 4.5, height: 4.5)
                        Text(line)
                            .font(.caption.monospacedDigit().weight(idx == 0 ? .medium : .regular))
                            .foregroundStyle(idx == 0 ? SLStudyPalette.ink(for: scheme) : SLStudyPalette.secondaryInk(for: scheme))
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
                .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                .padding(.horizontal, 16)
                .frame(minWidth: 78, minHeight: 44)
                .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule(style: .continuous))
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(SLObsidianPressStyle())
            .accessibilityIdentifier("archive-open")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 7)
        .frame(width: max(220.0, min(353.0, stageWidth - 40.0)))
        .background {
            barShape
                .fill(
                    scheme == .dark
                        ? SLStudyPalette.darkGlassBase.opacity(0.92)
                        : SLStudyPalette.lightGlassBase.opacity(0.94)
                )
                .overlay {
                    barShape.strokeBorder(tint.opacity(0.36), lineWidth: 0.9)
                }
                .shadow(color: SLStudyPalette.ambientShadow(for: scheme), radius: 12, y: 6)
        }
    }

    private var inspectCardPullOutGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .local)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard dy < 0, abs(dy) > abs(dx) * 1.15 else { return }
                inspectPullOffset = max(-36.0, dy * 0.45)
                if dy <= -38.0 && !didCommitInspectPull {
                    didCommitInspectPull = true
                    commitOpenCurrentModule()
                }
            }
            .onEnded { value in
                defer {
                    didCommitInspectPull = false
                    withAnimation(inspectTransitionAnimation) {
                        inspectPullOffset = 0
                    }
                }
                let dx = value.translation.width
                let dy = value.translation.height
                if !didCommitInspectPull && dy <= -34.0 && abs(dy) > abs(dx) * 1.15 {
                    commitOpenCurrentModule()
                }
            }
    }

    private var pinchMagnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if !isInspecting && value.magnification >= 1.14 {
                    enterInspectMode()
                } else if isInspecting && value.magnification <= 0.87 {
                    exitInspectMode()
                }
            }
    }

    // MARK: - Scroll & Interaction State Machine

    private func enterInspectMode() {
        guard !isInspecting else { return }
        let nearest = min(max(0, Int(continuousQ.rounded())), max(0, items.count - 1))
        if focusedIndex != nearest {
            focusedIndex = nearest
        }
        continuousQ = Double(focusedIndex)
        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()
        withAnimation(inspectTransitionAnimation) {
            isInspecting = true
        }
    }

    private func exitInspectMode() {
        guard isInspecting else { return }
        inspectPullOffset = 0
        withAnimation(inspectTransitionAnimation) {
            isInspecting = false
        }
    }

    private func commitOpenCurrentModule() {
        let clamped = min(max(0, focusedIndex), max(0, items.count - 1))
        guard items.indices.contains(clamped) else { return }
        openModuleRoute(items[clamped].route)
    }

    private func openModuleRoute(_ route: String) {
        let impact = UIImpactFeedbackGenerator(style: .light)
        impact.impactOccurred()
        inspectPullOffset = 0
        if isInspecting {
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                isInspecting = false
            }
        }
        onOpenRoute(route)
    }

    private func updateContinuousScroll(minX: CGFloat, sideInset: CGFloat) {
        let rawQ = Double((sideInset - minX) / SLGlassArchiveProjection.scrollStep)
        rawScrollQ = rawQ
        guard didPositionInitialFocus else {
            if abs(rawQ - Double(focusedIndex)) < 0.15 {
                continuousQ = rawQ
            }
            return
        }
        guard !isInspecting else { return }
        let maxIndex = Double(max(0, items.count - 1))
        let clampedQ = min(maxIndex + 0.45, max(-0.45, rawQ))
        let now = Date.timeIntervalSinceReferenceDate
        let dt = now - lastSampleTime
        if dt > 0.004 && dt < 0.25 {
            estimatedVelocityQ = abs(clampedQ - lastSampleQ) / dt
        }
        lastSampleQ = clampedQ
        lastSampleTime = now
        continuousQ = clampedQ

        let nearest = min(max(0, Int(clampedQ.rounded())), max(0, items.count - 1))
        if abs(clampedQ - Double(nearest)) < 0.18 && estimatedVelocityQ < 2.2 {
            if focusedIndex != nearest {
                focusedIndex = nearest
            }
            fireDockedSelectionHapticIfSettled(nearest, at: now)
        }
    }

    private func handleDockedFocusArrival(_ targetIndex: Int) {
        let now = Date.timeIntervalSinceReferenceDate
        if estimatedVelocityQ < 3.4 || abs(continuousQ - Double(targetIndex)) < 0.35 {
            fireDockedSelectionHapticIfSettled(targetIndex, at: now)
        }
        guard !reduceMotion else { return }
        settleMultiplier = 1.06
        withAnimation(.spring(response: 0.36, dampingFraction: 0.87)) {
            settleMultiplier = 1.0
        }
    }

    private func fireDockedSelectionHapticIfSettled(_ index: Int, at now: TimeInterval) {
        guard index != lastHapticIndex, now - lastHapticTime >= 0.12 else { return }
        lastHapticIndex = index
        lastHapticTime = now
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }

    private func handleSliceTap(_ targetIndex: Int, reader: ScrollViewProxy) {
        guard items.indices.contains(targetIndex) else { return }
        if targetIndex == focusedIndex && abs(continuousQ - Double(targetIndex)) <= 0.38 {
            if isInspecting {
                openModuleRoute(items[targetIndex].route)
            } else {
                enterInspectMode()
            }
        } else {
            if isInspecting {
                exitInspectMode()
            }
            scrollToSlice(targetIndex, reader: reader)
        }
    }

    private func scrollToSlice(_ targetIndex: Int, reader: ScrollViewProxy) {
        guard items.indices.contains(targetIndex) else { return }
        if reduceMotion {
            dockedID = targetIndex
            focusedIndex = targetIndex
            continuousQ = Double(targetIndex)
            reader.scrollTo(targetIndex, anchor: .center)
            fireDockedSelectionHapticIfSettled(targetIndex, at: Date.timeIntervalSinceReferenceDate)
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.87)) {
                dockedID = targetIndex
                focusedIndex = targetIndex
                reader.scrollTo(targetIndex, anchor: .center)
            }
            fireDockedSelectionHapticIfSettled(targetIndex, at: Date.timeIntervalSinceReferenceDate)
        }
    }
}
