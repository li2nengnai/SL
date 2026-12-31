import SwiftUI

enum SLStudyHallHostMode: Equatable {
    case standalone
    case transient
    case permanent(mainActionRoute: String?)
}

struct SLStudyHall: View {
    struct RouteEntry: Identifiable {
        let route: String
        let name: String
        let icon: String
        var id: String { route }
    }

    /// Preserved 7 overflow routes housed in the top-right `study-more` menu so all study tools remain reachable.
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
    var externalFocusedIndex: Binding<Int>? = nil
    var externalSubjectFilter: Binding<Int>? = nil
    var externalIsInspecting: Binding<Bool>? = nil
    var hostMode: SLStudyHallHostMode = .standalone
    var scrollLocked: Bool = false
    var scrollToTopTrigger: Int = 0
    var isRenderingActive: Bool = true
    var morphOverlayMode: Bool = false
    var morphDetailOpacity: Double = 1.0
    var morphDetailOffsetY: CGFloat = 0.0
    var onStageFrameChange: ((CGRect) -> Void)? = nil
    var zoomNamespace: Namespace.ID? = nil

    @EnvironmentObject private var study: Learning
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    @State private var localFocusedIndex: Int
    @State private var localSubjectFilter: Int = 0
    @State private var localIsInspecting: Bool = false
    @StateObject private var focusController: SLArchiveFocusController
    @State private var cachedSnapshot: SLStudyHallSnapshot?
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var activeDayStamp: TimeInterval = Calendar.current.startOfDay(for: .now).timeIntervalSinceReferenceDate
    @State private var stageScrolledOffscreen = false
    @State private var inspectScrollStartK: Double? = nil

    init(
        onNavigate: @escaping (String) -> Void,
        externalFocusedIndex: Binding<Int>? = nil,
        externalSubjectFilter: Binding<Int>? = nil,
        externalIsInspecting: Binding<Bool>? = nil,
        hostMode: SLStudyHallHostMode = .standalone,
        scrollLocked: Bool = false,
        scrollToTopTrigger: Int = 0,
        isRenderingActive: Bool = true,
        morphOverlayMode: Bool = false,
        morphDetailOpacity: Double = 1.0,
        morphDetailOffsetY: CGFloat = 0.0,
        onStageFrameChange: ((CGRect) -> Void)? = nil,
        zoomNamespace: Namespace.ID? = nil
    ) {
        self.onNavigate = onNavigate
        self.externalFocusedIndex = externalFocusedIndex
        self.externalSubjectFilter = externalSubjectFilter
        self.externalIsInspecting = externalIsInspecting
        self.hostMode = hostMode
        self.scrollLocked = scrollLocked
        self.scrollToTopTrigger = scrollToTopTrigger
        self.isRenderingActive = isRenderingActive
        self.morphOverlayMode = morphOverlayMode
        self.morphDetailOpacity = morphDetailOpacity
        self.morphDetailOffsetY = morphDetailOffsetY
        self.onStageFrameChange = onStageFrameChange
        self.zoomNamespace = zoomNamespace
        let seedIndex = externalFocusedIndex?.wrappedValue ?? SLStudyHallSnapshot.defaultFocusIndex
        _localFocusedIndex = State(initialValue: seedIndex)
        _focusController = StateObject(wrappedValue: SLArchiveFocusController(initialIndex: seedIndex))
    }

    private var focusedIndexBinding: Binding<Int> {
        externalFocusedIndex ?? $localFocusedIndex
    }

    private var subjectFilterBinding: Binding<Int> {
        externalSubjectFilter ?? $localSubjectFilter
    }

    private var isInspectingBinding: Binding<Bool> {
        externalIsInspecting ?? $localIsInspecting
    }

    private var currentSubjectFilter: Int {
        subjectFilterBinding.wrappedValue
    }

    private var isPermanentMode: Bool {
        if case .permanent = hostMode { return true }
        return false
    }

    private var permanentMainActionRoute: String? {
        if case .permanent(let route) = hostMode { return route }
        return nil
    }

    /// Content-aware fingerprint so same-count note edits, practice/exam updates, subject filter changes, and day changes all refresh `cachedSnapshot`.
    private var progressDigest: String {
        let p = study.progress
        let examTag = p.exam.map { "\($0.id.uuidString)-\($0.index)-\($0.answers.count)-\($0.submitted != nil)" } ?? "none"
        let latestPractice = p.practice.first.map { "\($0.question):\($0.status):\($0.date.timeIntervalSinceReferenceDate)" } ?? "none"
        let latestExam = p.exams.first.map { "\($0.id.uuidString):\($0.score):\($0.results.count)" } ?? "none"
        let notesSig = p.notes.map { "\($0.id):\($0.subject_id):\($0.title.count):\($0.raw_text_md.count):\($0.title.hashValue)" }.joined(separator: ",")
        let cardsSig = p.cards.map { "\($0.id):\($0.subject_id):\($0.front_md.count)" }.joined(separator: ",")
        return "\(currentSubjectFilter)|\(Int(activeDayStamp))|\(p.practice.count)|\(latestPractice)|\(p.ratings.count)|\(p.cards.count)|\(cardsSig)|\(p.notes.count)|\(notesSig)|\(p.additional.count)|\(p.bookmarked.count)|\(p.exams.count)|\(latestExam)|\(p.goal)|\(examTag)"
    }

    private var activeSnapshot: SLStudyHallSnapshot {
        if let cachedSnapshot, cachedSnapshot.subjectFilter == currentSubjectFilter {
            return cachedSnapshot
        }
        return SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
    }

    /// First-screen stage height budgeted from actual container height `U` (Spec 3.3):
    /// guarantees the summary detail CTA sits >= 12pt above the bottom `safeAreaInset` bar without clipping.
    private func fittedStageHeight(forAvailableHeight availableHeight: CGFloat, hasUnfinishedExam: Bool) -> CGFloat {
        let preferred: CGFloat = isPermanentMode ? 252.0 : 286.0
        guard availableHeight > 320 else { return 208.0 }
        let headerBudget: CGFloat = hasUnfinishedExam ? 104.0 : 62.0
        let controlAndSpacing: CGFloat = 52.0
        let detailAndSpacing: CGFloat = 196.0
        let bottomBreathing: CGFloat = 16.0
        let residual = availableHeight - headerBudget - controlAndSpacing - detailAndSpacing - bottomBreathing
        return min(preferred, max(208.0, residual))
    }

    private func handleVerticalScrollOffset(_ offsetY: CGFloat, availableHeight: CGFloat, stageHeight: CGFloat) {
        // Spec 8.2: stop Metal rendering immediately once stage leaves the visible viewport
        let offscreen = offsetY >= (stageHeight + 90.0)
        if offscreen != stageScrolledOffscreen {
            stageScrolledOffscreen = offscreen
        }

        // Spec 6.3: starting downward scroll while inspecting unwinds k continuously without truncating drag
        if isInspectingBinding.wrappedValue {
            if offsetY > 2.0 {
                let kStart = inspectScrollStartK ?? max(0.01, focusController.motionState.inspectProgress)
                if inspectScrollStartK == nil {
                    inspectScrollStartK = kStart
                }
                let ratio = offsetY / max(1.0, availableHeight)
                let unwind = Double(SLStudyLaunchGeometry.smoothstep(edge0: 0.0, edge1: 0.28, x: ratio))
                let nextK = kStart * (1.0 - unwind)
                focusController.setInteractiveInspectProgress(nextK)
                if nextK <= 0.02 {
                    inspectScrollStartK = nil
                    isInspectingBinding.wrappedValue = false
                }
            } else if inspectScrollStartK != nil {
                inspectScrollStartK = nil
            }
        } else if inspectScrollStartK != nil {
            inspectScrollStartK = nil
        }
    }

    var body: some View {
        let snap = activeSnapshot
        let clampedFocus = min(max(0, focusController.committedIndex), max(0, snap.items.count - 1))
        let focusedItem = snap.items[clampedFocus]
        let isSameRouteAsMainAction = isPermanentMode && permanentMainActionRoute == focusedItem.route
        let stageRenderEnabled = isRenderingActive && !morphOverlayMode && !stageScrolledOffscreen

        GeometryReader { containerGeo in
            let availableHeight = containerGeo.size.height
            let stageHeight = fittedStageHeight(
                forAvailableHeight: availableHeight,
                hasUnfinishedExam: snap.hasUnfinishedExam
            )

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear
                            .frame(height: 0)
                            .id("hall-top-anchor")
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                -proxy.frame(in: .named("sl-hall-scroll")).minY
                            } action: { offsetY in
                                handleVerticalScrollOffset(offsetY, availableHeight: availableHeight, stageHeight: stageHeight)
                            }

                        if dynamicTypeSize.isAccessibilitySize {
                            hallHeader(snapshot: snap)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 12)

                            accessibilityEightModuleList(items: snap.items, focusedIndex: clampedFocus)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 24)
                        } else {
                            // First screen: fixed-budget summary + 3D stage + compact control row + single-metric detail summary
                            VStack(alignment: .leading, spacing: 0) {
                                hallHeader(snapshot: snap)
                                    .padding(.horizontal, 20)
                                    .padding(.bottom, 8)
                                    .opacity(isInspectingBinding.wrappedValue ? 0.0 : morphDetailOpacity)
                                    .allowsHitTesting(!isInspectingBinding.wrappedValue && !morphOverlayMode)
                                    .accessibilityHidden(isInspectingBinding.wrappedValue || morphOverlayMode)

                                SLGlassArchiveView(
                                    items: snap.items,
                                    focusController: focusController,
                                    motionState: focusController.motionState,
                                    isInspecting: isInspectingBinding,
                                    stageHeight: stageHeight,
                                    isRenderingActive: stageRenderEnabled,
                                    lowPower: lowPower,
                                    zoomNamespace: zoomNamespace,
                                    onStageFrameChange: onStageFrameChange,
                                    onOpenRoute: onNavigate
                                )
                                .opacity(morphOverlayMode ? 0.0 : 1.0)
                                .allowsHitTesting(!morphOverlayMode)

                                SLArchiveCompactControlBar(
                                    items: snap.items,
                                    committedIndex: clampedFocus,
                                    onSelect: { nextIdx in
                                        selectModule(nextIdx)
                                    }
                                )
                                .padding(.top, 4)
                                .padding(.horizontal, 20)
                                .opacity(isInspectingBinding.wrappedValue ? 0.0 : morphDetailOpacity)
                                .allowsHitTesting(!isInspectingBinding.wrappedValue && !morphOverlayMode)
                                .accessibilityHidden(isInspectingBinding.wrappedValue || morphOverlayMode)

                                SLArchiveLinkedDetailCard(
                                    item: focusedItem,
                                    subjectFilterTitle: snap.subjectFilterTitle,
                                    textOpacity: focusController.textOpacity,
                                    isSettled: focusController.isSettled,
                                    showDetailInsteadOfOpen: isSameRouteAsMainAction,
                                    lowPower: lowPower,
                                    onOpen: {
                                        guard focusController.isSettled else { return }
                                        onNavigate(focusedItem.route)
                                    },
                                    onShowDetail: {
                                        guard focusController.isSettled else { return }
                                        withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.90)) {
                                            scrollProxy.scrollTo("hall-detail-page", anchor: .top)
                                        }
                                    }
                                )
                                .padding(.top, 10)
                                .padding(.horizontal, 20)
                                .opacity(morphDetailOpacity)
                                .offset(y: morphDetailOffsetY)

                                Spacer(minLength: 16)
                            }
                            .frame(minHeight: max(0, availableHeight), alignment: .topLeading)

                            // Second screen: full differentiated module data + direct module open
                            secondScreenDetailSection(
                                item: focusedItem,
                                subjectFilterTitle: snap.subjectFilterTitle,
                                textOpacity: focusController.textOpacity,
                                isSettled: focusController.isSettled
                            )
                            .id("hall-detail-page")
                            .frame(minHeight: max(0, availableHeight), alignment: .topLeading)
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                            .padding(.bottom, isPermanentMode ? 20 : 32)
                            .opacity(morphOverlayMode ? 0.0 : 1.0)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, isPermanentMode ? 2 : 6)
                }
                .coordinateSpace(name: "sl-hall-scroll")
                .scrollTargetBehavior(.viewAligned)
                .scrollDisabled(scrollLocked || morphOverlayMode)
                .onChange(of: scrollToTopTrigger) { _, _ in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        scrollProxy.scrollTo("hall-top-anchor", anchor: .top)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !morphOverlayMode {
                if scheme == .dark {
                    LinearGradient(
                        stops: [
                            .init(color: SLArchiveOpticalPalette.voidTop, location: 0.0),
                            .init(color: SLArchiveOpticalPalette.voidMid, location: 0.45),
                            .init(color: SLArchiveOpticalPalette.voidBottom, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                } else {
                    Color.clear.slStudyBackdrop(.studioPaper)
                }
            }
        }
        .accessibilityIdentifier("study-hall")
        .onAppear {
            activeDayStamp = Calendar.current.startOfDay(for: .now).timeIntervalSinceReferenceDate
            cachedSnapshot = SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
            focusController.onCommitIndex = { committed in
                if focusedIndexBinding.wrappedValue != committed {
                    focusedIndexBinding.wrappedValue = committed
                }
            }
            let target = focusedIndexBinding.wrappedValue
            if target != focusController.targetIndex {
                focusController.syncExternalIndex(target, reduceMotion: true)
            }
        }
        .onChange(of: focusedIndexBinding.wrappedValue) { _, externalTarget in
            if externalTarget != focusController.targetIndex {
                focusController.syncExternalIndex(externalTarget, reduceMotion: reduceMotion)
            }
        }
        .onChange(of: progressDigest) { _, _ in
            cachedSnapshot = SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                activeDayStamp = Calendar.current.startOfDay(for: .now).timeIntervalSinceReferenceDate
                cachedSnapshot = SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func selectModule(_ nextIdx: Int) {
        if isInspectingBinding.wrappedValue {
            isInspectingBinding.wrappedValue = false
        }
        focusController.selectTarget(nextIdx, reduceMotion: reduceMotion)
    }

    // MARK: - Top Title, 4-Subject Filter & Overflow Entry

    private func hallHeader(snapshot: SLStudyHallSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                SLCore500Glyph(size: 34, tint: SLStudyPalette.ink(for: scheme))

                VStack(alignment: .leading, spacing: 2) {
                    Text("河北专升本")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    Text("今日 \(snapshot.todayPracticeCount)/\(snapshot.dailyGoal) · 待背 \(snapshot.dueCardCount) · 正确率 \(snapshot.accuracyText)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }

                Spacer(minLength: 6)

                subjectFilterMenu

                if isPermanentMode {
                    embeddedOverflowMenu
                }
            }

            if snapshot.hasUnfinishedExam {
                Button {
                    onNavigate("/mock-exam")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "timer")
                            .font(.caption.weight(.semibold))
                        Text("未交卷模考进行中 · 点此继续")
                            .font(.caption.weight(.semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(SLStudyPalette.moduleColor(.mockExam, for: scheme))
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(
                        SLStudyPalette.moduleColor(.mockExam, for: scheme).opacity(scheme == .dark ? 0.16 : 0.11),
                        in: Capsule(style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .accessibilityIdentifier("study-hall-resume")
            }
        }
    }

    private var subjectFilterMenu: some View {
        let activeFilter = currentSubjectFilter
        let activeTitle = SLStudyHallSnapshot.shortSubjectName(for: activeFilter)
        let hairline = 1.0 / max(1.0, displayScale)

        return Menu {
            Picker("学科筛选", selection: subjectFilterBinding) {
                ForEach(SLStudyHallSnapshot.subjectFilterOptions) { option in
                    Text(option.title).tag(option.id)
                }
            }
        } label: {
            HStack(spacing: 5) {
                if activeFilter > 0 {
                    Circle()
                        .fill(SLStudyPalette.subjectColor(id: activeFilter))
                        .frame(width: 6.5, height: 6.5)
                }
                Text(activeTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background {
                Capsule(style: .continuous)
                    .fill(
                        reduceTransparency
                            ? SLStudyPalette.neutralGlass(for: scheme)
                            : SLStudyPalette.neutralGlass(for: scheme).opacity(scheme == .dark ? 0.72 : 0.84)
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(SLStudyPalette.dividerColor(for: scheme), lineWidth: hairline)
                    }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("学科筛选，当前\(activeTitle)")
        .accessibilityIdentifier("hall-subject-filter")
    }

    private var embeddedOverflowMenu: some View {
        let hairline = 1.0 / max(1.0, displayScale)
        return Menu {
            ForEach(Self.overflowRoutes) { entry in
                Button {
                    onNavigate(entry.route)
                } label: {
                    Label(entry.name, systemImage: entry.icon)
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                .frame(width: 34, height: 34)
                .background {
                    Circle()
                        .fill(
                            reduceTransparency
                                ? SLStudyPalette.neutralGlass(for: scheme)
                                : SLStudyPalette.neutralGlass(for: scheme).opacity(scheme == .dark ? 0.72 : 0.84)
                        )
                        .overlay {
                            Circle().strokeBorder(SLStudyPalette.dividerColor(for: scheme), lineWidth: hairline)
                        }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("更多学习工具")
        .accessibilityIdentifier("study-more")
    }

    // MARK: - Second Screen Full Module Detail (Reuses `SLArchiveModuleDetailBody`, Single Snapshot)

    private func secondScreenDetailSection(
        item: SLGlassArchiveItem,
        subjectFilterTitle: String,
        textOpacity: Double,
        isSettled: Bool
    ) -> some View {
        let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
        return SLStudyCard(cornerRadius: 24, padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 8) {
                    Text("\(item.code) · \(item.title)明细")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    Spacer(minLength: 6)
                    Text(subjectFilterTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }

                Text(item.metricSummary)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))

                SLArchiveModuleDetailBody(payload: item.detailPayload, accent: accent)

                Button {
                    guard isSettled else { return }
                    onNavigate(item.route)
                } label: {
                    HStack(spacing: 8) {
                        Text(item.ctaTitle)
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule(style: .continuous))
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(SLObsidianPressStyle())
                .disabled(!isSettled)
                .accessibilityIdentifier("archive-detail-open")
            }
            .opacity(textOpacity)
        }
    }

    // MARK: - Accessibility Dynamic Type Full Vertical 8-Module List

    private func accessibilityEightModuleList(items: [SLGlassArchiveItem], focusedIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
                Button {
                    focusController.selectTarget(item.index, reduceMotion: true)
                    onNavigate(item.route)
                } label: {
                    SLStudyCard(cornerRadius: 24, padding: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(item.code)
                                    .font(.caption.monospacedDigit().weight(.bold))
                                    .foregroundStyle(accent)
                                Image(systemName: item.icon)
                                    .foregroundStyle(accent)
                                Spacer(minLength: 4)
                                Text(item.heroNumber + (item.heroUnit.isEmpty ? "" : " \(item.heroUnit)"))
                                    .font(.subheadline.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            }

                            Text(item.title)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))

                            Text(item.metricSummary)
                                .font(.subheadline)
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))

                            Text(item.detailLine)
                                .font(.footnote)
                                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(.plain)
                .slArchiveZoomSource(id: item.route, in: zoomNamespace, enabled: !reduceMotion)
                .accessibilityIdentifier(item.accessibilityID)
                .accessibilityAddTraits(item.index == focusedIndex ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("glass-archive")
    }
}

// MARK: - 2. Compact Control Bar (Spec 3.3 & 6.2: Arrows + Monospaced `04 / 08` Only; Names in Accessibility Labels)

private struct SLArchiveCompactControlBar: View {
    let items: [SLGlassArchiveItem]
    let committedIndex: Int
    let onSelect: (Int) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var currentItem: SLGlassArchiveItem {
        items[min(max(0, committedIndex), max(0, items.count - 1))]
    }

    private var previousItem: SLGlassArchiveItem? {
        committedIndex > 0 ? items[committedIndex - 1] : nil
    }

    private var nextItem: SLGlassArchiveItem? {
        committedIndex + 1 < items.count ? items[committedIndex + 1] : nil
    }

    var body: some View {
        let item = currentItem
        let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
        let hairline = 1.0 / max(1.0, displayScale)
        let totalText = String(format: "%02d", items.count)

        SLGlassGroup(spacing: 8) {
            VStack(spacing: 4) {
                HStack(spacing: 12) {
                    Button {
                        if let prev = previousItem {
                            onSelect(prev.index)
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(
                                previousItem != nil
                                    ? SLStudyPalette.ink(for: scheme)
                                    : SLStudyPalette.tertiaryInk(for: scheme).opacity(0.42)
                            )
                            .frame(width: 44, height: 36, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(previousItem == nil)
                    .accessibilityLabel(previousItem.map { "上一模块：\($0.title)" } ?? "已在第一模块")

                    Spacer(minLength: 0)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6, height: 6)
                        Text("\(item.code) / \(totalText)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 28)
                    .modifier(
                        SLControlCenterCapsuleModifier(
                            accent: accent,
                            hairline: hairline,
                            scheme: scheme,
                            reduceTransparency: reduceTransparency
                        )
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(item.code) / \(totalText)，\(item.title)")

                    Spacer(minLength: 0)

                    Button {
                        if let next = nextItem {
                            onSelect(next.index)
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(
                                nextItem != nil
                                    ? SLStudyPalette.ink(for: scheme)
                                    : SLStudyPalette.tertiaryInk(for: scheme).opacity(0.42)
                            )
                            .frame(width: 44, height: 36, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(nextItem == nil)
                    .accessibilityLabel(nextItem.map { "下一模块：\($0.title)" } ?? "已在最后模块")
                }
                .frame(height: 36)

                HStack(spacing: 5) {
                    ForEach(items) { tickItem in
                        let selected = tickItem.index == committedIndex
                        Capsule(style: .continuous)
                            .fill(
                                selected
                                    ? accent
                                    : SLStudyPalette.tertiaryInk(for: scheme).opacity(0.36)
                            )
                            .frame(width: selected ? 14.0 : 4.0, height: 3.0)
                    }
                }
                .frame(height: 3)
                .animation(
                    reduceMotion ? nil : .easeOut(duration: 0.16),
                    value: committedIndex
                )
            }
            .frame(height: 44)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive-control-bar")
    }
}

private struct SLControlCenterCapsuleModifier: ViewModifier {
    let accent: Color
    let hairline: CGFloat
    let scheme: ColorScheme
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        let capsule = Capsule(style: .continuous)
        if reduceTransparency {
            content.background {
                capsule
                    .fill(SLStudyPalette.neutralGlass(for: scheme))
                    .overlay {
                        capsule.strokeBorder(accent.opacity(0.55), lineWidth: max(1.0, hairline))
                    }
            }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular.tint(accent.opacity(scheme == .dark ? 0.22 : 0.14)), in: capsule)
                    .overlay {
                        capsule.strokeBorder(accent.opacity(0.38), lineWidth: hairline)
                    }
            } else {
                fallbackBody(content, capsule: capsule)
            }
            #else
            fallbackBody(content, capsule: capsule)
            #endif
        }
    }

    private func fallbackBody(_ content: Content, capsule: Capsule) -> some View {
        content.background {
            capsule
                .fill(accent.opacity(scheme == .dark ? 0.20 : 0.13))
                .background(
                    SLStudyPalette.neutralGlass(for: scheme).opacity(scheme == .dark ? 0.72 : 0.86),
                    in: capsule
                )
                .overlay {
                    capsule.strokeBorder(accent.opacity(0.46), lineWidth: hairline)
                }
        }
    }
}

// MARK: - 3. First-Screen Single-Metric Linked Detail Summary Card (Zero Ghosting, Fixed Compact Height)

private struct SLArchiveLinkedDetailCard: View {
    let item: SLGlassArchiveItem
    let subjectFilterTitle: String
    let textOpacity: Double
    let isSettled: Bool
    let showDetailInsteadOfOpen: Bool
    let lowPower: Bool
    let onOpen: () -> Void
    let onShowDetail: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var compactPreviewLine: String {
        switch item.detailPayload {
        case .notes(let recent, _):
            if let first = recent.first {
                return "最近：\(first.subjectName) · \(first.title)"
            }
            return item.detailLine
        case .knowledgeMap(_, let sampleTopics, let edgeCount):
            if !sampleTopics.isEmpty {
                return "主干：" + sampleTopics.joined(separator: " · ") + "（\(edgeCount) 关联）"
            }
            return item.detailLine
        case .flashcards(_, let reviewedToday, let totalCards, _):
            return "今日已背 \(reviewedToday) 次 · 卡片库共 \(totalCards) 张"
        case .practice(let accuracyText, let answeredTotal, _):
            return "累计判分 \(answeredTotal) 次 · 正确率 \(accuracyText)"
        case .mistakes(let wrongCount, let bookmarkedCount, let latestStem):
            if let latestStem, !latestStem.isEmpty {
                return latestStem
            }
            return "错答 \(wrongCount) 道 · 书签标记 \(bookmarkedCount) 道"
        case .mockExam(let unfinishedTitle, let sectionLabel, let answeredCount, let totalCount, let completedExams, let latestSummary, _):
            if let unfinishedTitle {
                return "\(unfinishedTitle) · \(sectionLabel ?? "已答 \(answeredCount)/\(totalCount)")"
            }
            return latestSummary.map { "已完成 \(completedExams) 场 · 最近 \($0)" } ?? "政治 100 · 英语 100 · 高数 150 · 信息 150"
        case .mathLab:
            return "y = ½x² · x² · sin x 实时切线斜率推演"
        case .itLab:
            return "-128 补码 1000 0000 · 原码/反码边界对照"
        }
    }

    var body: some View {
        let isDark = scheme == .dark
        let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
        let hairline = 1.0 / max(1.0, displayScale)
        let outerShape = RoundedRectangle(cornerRadius: 24, style: .continuous)

        VStack(alignment: .leading, spacing: 11) {
            // Single-layer text group: switches atomically with disabled transaction, fades in 90ms after settle (zero overlap)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text(subjectFilterTitle)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                }

                // Unique detail sentence (does not repeat the floating label's hero number)
                Text(item.detailLine)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)

                // Compact 1-line real module preview + 4pt module-theme progress indicator
                Text(compactPreviewLine)
                    .font(.system(size: 13, weight: .regular).monospacedDigit())
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)

                GeometryReader { barGeo in
                    let clamped = CGFloat(min(1.0, max(0.0, item.progressFraction)))
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous)
                            .fill(SLStudyPalette.dividerColor(for: scheme))
                            .frame(height: 4)

                        if clamped > 0.005 {
                            Capsule(style: .continuous)
                                .fill(accent)
                                .frame(width: max(8.0, barGeo.size.width * clamped), height: 4)
                        }
                    }
                }
                .frame(height: 4)
            }
            .opacity(textOpacity)

            if showDetailInsteadOfOpen {
                Button(action: onShowDetail) {
                    HStack(spacing: 6) {
                        Text("查看明细")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.down")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        (isDark ? Color.white.opacity(0.11) : SLStudyPalette.lightPrimaryInk.opacity(0.08)),
                        in: Capsule(style: .continuous)
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(accent.opacity(0.35), lineWidth: hairline)
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!isSettled)
                .opacity(textOpacity)
                .accessibilityIdentifier("archive-show-detail")
            } else {
                Button(action: onOpen) {
                    HStack(spacing: 8) {
                        Text(item.ctaTitle)
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule(style: .continuous))
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(SLObsidianPressStyle())
                .disabled(!isSettled)
                .opacity(textOpacity)
                .accessibilityIdentifier("archive-open-focused")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, minHeight: 176, alignment: .topLeading)
        .background {
            outerShape
                .fill(
                    reduceTransparency
                        ? SLStudyPalette.neutralGlass(for: scheme)
                        : (isDark
                            ? SLStudyPalette.darkPanelFill(reduceTransparency: false)
                            : SLStudyPalette.lightPanelFill(reduceTransparency: false))
                )
                .overlay {
                    outerShape.fill(
                        LinearGradient(
                            stops: [
                                .init(color: accent.opacity(reduceTransparency ? 0.08 : (isDark ? 0.14 : 0.09)), location: 0.0),
                                .init(color: .clear, location: 0.72)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                .overlay {
                    outerShape.strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: SLStudyPalette.topHighlight(for: scheme), location: 0.0),
                                .init(color: accent.opacity(0.32), location: 0.40),
                                .init(color: SLStudyPalette.dividerColor(for: scheme), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: max(hairline, reduceTransparency ? 1.0 : hairline)
                    )
                }
                .shadow(
                    color: lowPower ? .clear : SLStudyPalette.ambientShadow(for: scheme),
                    radius: lowPower ? 0 : 14,
                    x: 0,
                    y: lowPower ? 0 : 8
                )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive-detail")
    }
}

// MARK: - 4. Module-Exclusive Real Content Inside `archive-detail`

private struct SLArchiveModuleDetailBody: View {
    let payload: SLArchiveDetailPayload
    let accent: Color

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        switch payload {
        case .notes(let recent, let bySubject):
            VStack(alignment: .leading, spacing: 8) {
                if recent.isEmpty {
                    Text("当前筛选下暂无笔记，进入后可新建考纲与公式笔记。")
                        .font(.caption)
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                } else {
                    ForEach(recent) { row in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(SLStudyPalette.subjectColor(id: row.subjectID))
                                .frame(width: 6, height: 6)
                            Text(row.subjectName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(SLStudyPalette.subjectColor(id: row.subjectID))
                            Text(row.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
                subjectDistributionRow(metrics: bySubject, unit: "篇")
            }

        case .knowledgeMap(let nodesBySubject, let sampleTopics, let edgeCount):
            VStack(alignment: .leading, spacing: 8) {
                subjectProportionBar(metrics: nodesBySubject)
                subjectDistributionRow(metrics: nodesBySubject, unit: "")
                if !sampleTopics.isEmpty {
                    Text("主干：" + sampleTopics.joined(separator: " · ") + "（\(edgeCount) 关联）")
                        .font(.caption2)
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                }
            }

        case .flashcards(let dueToday, let reviewedToday, let totalCards, let dueBySubject):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 14) {
                    statChip(title: "待背", value: "\(dueToday)")
                    statChip(title: "今日已背", value: "\(reviewedToday)")
                    statChip(title: "总卡数", value: "\(totalCards)")
                    Spacer(minLength: 0)
                }
                subjectDistributionRow(metrics: dueBySubject, unit: "")
            }

        case .practice(let accuracyText, let answeredTotal, let bySubject):
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("累计判分 \(answeredTotal) 次")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    Spacer(minLength: 6)
                    Text("正确率 \(accuracyText)")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(answeredTotal > 0 ? accent : SLStudyPalette.secondaryInk(for: scheme))
                }
                subjectProportionBar(metrics: bySubject)
                subjectDistributionRow(metrics: bySubject, unit: "题")
            }

        case .mistakes(let wrongCount, let bookmarkedCount, let latestStem):
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 14) {
                    statChip(title: "错答待清", value: "\(wrongCount)")
                    statChip(title: "手动标记", value: "\(bookmarkedCount)")
                    Spacer(minLength: 0)
                }
                Text(latestStem ?? "当前无待清错题，做错或点击书签标记的题目会自动归入此处。")
                    .font(.caption)
                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    .lineLimit(2)
            }

        case .mockExam(let unfinishedTitle, let sectionLabel, let answeredCount, let totalCount, let completedExams, let latestSummary, let profilePoints):
            VStack(alignment: .leading, spacing: 8) {
                if let unfinishedTitle {
                    HStack(spacing: 6) {
                        Circle().fill(accent).frame(width: 6, height: 6)
                        Text(unfinishedTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            .lineLimit(1)
                    }
                    Text("\(sectionLabel ?? "进行中") · 已答 \(answeredCount)/\(totalCount) 题")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                } else {
                    Text(latestSummary.map { "已完成 \(completedExams) 场 · 最近 \($0)" } ?? "500 分标准联考配比")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                    subjectDistributionRow(metrics: profilePoints, unit: "分")
                }
            }

        case .mathLab:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("y = ½x² · x² · sin x")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    Text("在 x₀ = 1.0 处切线斜率 k = 1.0")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }
                Spacer(minLength: 6)
                Canvas { context, size in
                    var curve = Path()
                    for i in 0...24 {
                        let u = CGFloat(i) / 24.0
                        let x = 4.0 + (size.width - 8.0) * u
                        let normX = (u - 0.35) * 2.0
                        let y = size.height - 6.0 - (normX * normX) * (size.height - 14.0) * 0.55
                        if i == 0 { curve.move(to: CGPoint(x: x, y: y)) }
                        else { curve.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    context.stroke(curve, with: .color(accent), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                    var tangent = Path()
                    tangent.move(to: CGPoint(x: size.width * 0.42, y: size.height - 5))
                    tangent.addLine(to: CGPoint(x: size.width * 0.92, y: 7))
                    context.stroke(
                        tangent,
                        with: .color(SLStudyPalette.ink(for: scheme).opacity(0.55)),
                        style: StrokeStyle(lineWidth: 1.2, dash: [3, 2])
                    )
                }
                .frame(width: 76, height: 34)
                .accessibilityHidden(true)
            }

        case .itLab:
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("-128 补码边界寄存器")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    Spacer(minLength: 4)
                    Text("0x80 · 原码/反码不可表示")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }
                HStack(spacing: 4) {
                    ForEach(0..<8, id: \.self) { bitIdx in
                        let bitOn = bitIdx == 0
                        Text(bitOn ? "1" : "0")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(bitOn ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.secondaryInk(for: scheme))
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(bitOn ? accent : SLStudyPalette.dividerColor(for: scheme).opacity(0.55))
                            )
                    }
                }
            }
        }
    }

    private func statChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
        }
    }

    private func subjectProportionBar(metrics: [SLSubjectSliceMetric]) -> some View {
        let total = max(1, metrics.reduce(0) { $0 + max(1, $1.value) })
        return GeometryReader { geo in
            HStack(spacing: 3) {
                ForEach(metrics) { m in
                    let ratio = CGFloat(max(1, m.value)) / CGFloat(total)
                    Capsule(style: .continuous)
                        .fill(SLStudyPalette.subjectColor(id: m.id))
                        .frame(width: max(12, (geo.size.width - 9) * ratio), height: 5)
                }
            }
        }
        .frame(height: 5)
    }

    private func subjectDistributionRow(metrics: [SLSubjectSliceMetric], unit: String) -> some View {
        HStack(spacing: 8) {
            ForEach(metrics) { m in
                HStack(spacing: 3.5) {
                    Circle()
                        .fill(SLStudyPalette.subjectColor(id: m.id))
                        .frame(width: 5, height: 5)
                    Text("\(m.shortName) \(m.value)\(unit)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                if m.id != metrics.last?.id {
                    Spacer(minLength: 0)
                }
            }
        }
    }
}
