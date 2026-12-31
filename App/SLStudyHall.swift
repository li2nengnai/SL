import SwiftUI

struct SLStudyHall: View {
    struct RouteEntry: Identifiable {
        let route: String
        let name: String
        let icon: String
        var id: String { route }
    }

    /// The 7 overflow routes housed in the top-right `study-more` menu so all 13 study routes + `/math` remain reachable.
    static let overflowRoutes: [RouteEntry] = [
        RouteEntry(route: "/history", name: "学习记录", icon: "clock.arrow.circlepath"),
        RouteEntry(route: "/plan", name: "计划与专注", icon: "target"),
        RouteEntry(route: "/policy", name: "院校参考", icon: "graduationcap"),
        RouteEntry(route: "/ai-tools", name: "AI 工坊", icon: "sparkles"),
        RouteEntry(route: "/import-export", name: "导入与导出", icon: "tray.and.arrow.down"),
        RouteEntry(route: "/settings", name: "学习偏好", icon: "gearshape"),
        RouteEntry(route: "/index", name: "全部工具索引", icon: "list.bullet.rectangle"),
    ]

    let onNavigate: (String) -> Void

    @EnvironmentObject private var study: Learning
    @EnvironmentObject private var desk: Desk
    @Environment(\.colorScheme) private var scheme

    @State private var expandedPocket: SLStudyPocketID? = .practice
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var todayPracticeCount: Int {
        study.progress.practice.filter { Calendar.current.isDateInToday($0.date) }.count
    }

    private var dueCardCount: Int {
        study.dueCards(subject: 0, at: .now).count
    }

    private var errorCount: Int {
        study.errors.count
    }

    private var practiceCards: [SLStudyPocketCardSpec] {
        [
            SLStudyPocketCardSpec(
                route: "/practice",
                title: "刷题",
                detail: "\(study.questions.count) 题",
                icon: "pencil.line",
                subjectCode: "math1",
                pigment: SLStudyPalette.math1
            ),
            SLStudyPocketCardSpec(
                route: "/mock-exam",
                title: "模考",
                detail: "500 分",
                icon: "timer",
                subjectCode: "politics",
                pigment: SLStudyPalette.politics
            ),
            SLStudyPocketCardSpec(
                route: "/wrong-book",
                title: "错题本",
                detail: "\(errorCount) 待清",
                icon: "book.closed",
                subjectCode: "english",
                pigment: SLStudyPalette.english
            ),
        ]
    }

    private var memoryCards: [SLStudyPocketCardSpec] {
        [
            SLStudyPocketCardSpec(
                route: "/flashcards",
                title: "背卡",
                detail: "\(dueCardCount) 待背",
                icon: "rectangle.stack",
                subjectCode: "english",
                pigment: SLStudyPalette.english
            ),
            SLStudyPocketCardSpec(
                route: "/knowledge",
                title: "知识库",
                detail: "\(study.articles.count) 篇 · \(study.seed.knowledge_nodes.count) 节点",
                icon: "point.3.connected.trianglepath.dotted",
                subjectCode: "politics",
                pigment: SLStudyPalette.politics
            ),
        ]
    }

    private var labCards: [SLStudyPocketCardSpec] {
        [
            SLStudyPocketCardSpec(
                route: "/math",
                title: "函数实验室",
                detail: "导数与切线",
                icon: "waveform.path.ecg",
                subjectCode: "math1",
                pigment: SLStudyPalette.math1
            ),
            SLStudyPocketCardSpec(
                route: "/it-lab",
                title: "信息演练",
                detail: "8 位编码",
                icon: "desktopcomputer",
                subjectCode: "it_intro",
                pigment: SLStudyPalette.itIntro
            ),
        ]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                summaryHeader

                SLArchivePocketView(
                    pocketID: .practice,
                    indexLabel: "01",
                    title: "练习与考试",
                    subtitle: "刷题巩固 · 500 分模考 · 错题复盘",
                    material: .smokedObsidian,
                    cards: practiceCards,
                    isExpanded: expandedPocket == .practice,
                    lowPower: lowPower,
                    onToggle: { toggle(.practice) },
                    onOpenRoute: onNavigate
                )

                SLArchivePocketView(
                    pocketID: .memory,
                    indexLabel: "02",
                    title: "记忆与知识",
                    subtitle: "FSRS 间隔复习 · 考纲笔记与图谱",
                    material: .warmPorcelain,
                    cards: memoryCards,
                    isExpanded: expandedPocket == .memory,
                    lowPower: lowPower,
                    onToggle: { toggle(.memory) },
                    onOpenRoute: onNavigate
                )

                SLArchivePocketView(
                    pocketID: .lab,
                    indexLabel: "03",
                    title: "学科实验室",
                    subtitle: "函数切线实验室 · 信息位模型",
                    material: .paleCeramic,
                    cards: labCards,
                    isExpanded: expandedPocket == .lab,
                    lowPower: lowPower,
                    onToggle: { toggle(.lab) },
                    onOpenRoute: onNavigate
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 36)
        }
        .slStudyBackdrop(.studioPaper)
        .accessibilityIdentifier("study-hall")
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func toggle(_ id: SLStudyPocketID) {
        expandedPocket = (expandedPocket == id) ? nil : id
    }

    private var summaryHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            SLCore500Glyph(size: 40, tint: SLStudyPalette.ink(for: scheme))

            VStack(alignment: .leading, spacing: 3) {
                Text("河北专升本")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                Text("今日 \(todayPracticeCount)/\(study.progress.goal) 题 · 待背 \(dueCardCount) · 错题 \(errorCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            }

            Spacer(minLength: 6)

            if let resume = desk.data.tool(study.progress.lastTask), resume.kind == .study, resume.id != "/" {
                Button {
                    onNavigate(resume.id)
                } label: {
                    Label("继续" + resume.name, systemImage: resume.icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule())
                }
                .buttonStyle(SLObsidianPressStyle())
                .accessibilityIdentifier("study-hall-resume")
            }
        }
        .padding(.horizontal, 2)
    }
}
