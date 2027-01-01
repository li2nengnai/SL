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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    private func handleVerticalScrollOffset(_ offsetY: CGFloat, availableHeight: CGFloat, stageHeight: CGFloat) {
        let offscreen = offsetY >= stageHeight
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
                focusController.setInspectTarget(true, reduceMotion: reduceMotion)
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
        let stageRenderEnabled = isRenderingActive && !stageScrolledOffscreen

        GeometryReader { containerGeo in
            let availableHeight = containerGeo.size.height
            let headerHeight = max(48, availableHeight * 0.105)
            let stageHeight = max(208, min(containerGeo.size.width * 0.91, availableHeight * 0.51))
            let introHeight = headerHeight + stageHeight
            let rulerHeight = min(276, max(182, availableHeight - introHeight - 12))

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        if dynamicTypeSize.isAccessibilitySize {
                            hallHeader(snapshot: snap)
                                .padding(.horizontal, 16)
                                .id("hall-top-anchor")
                            accessibilityEightModuleList(items: snap.items, focusedIndex: clampedFocus)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 24)
                        } else {
                            VStack(spacing: 0) {
                                hallHeader(snapshot: snap)
                                    .padding(.horizontal, 16)
                                    .frame(height: headerHeight)
                                    .opacity(morphDetailOpacity)
                                    .disabled(morphOverlayMode)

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
                            }
                            .id("hall-top-anchor")
                            .onGeometryChange(for: CGFloat.self) { proxy in
                                -proxy.frame(in: .named("sl-hall-scroll")).minY
                            } action: { offset in
                                handleVerticalScrollOffset(offset, availableHeight: availableHeight, stageHeight: introHeight)
                            }

                            VStack(spacing: 14) {
                                SLArchiveRuler(
                                    items: snap.items,
                                    controller: focusController,
                                    motion: focusController.motionState,
                                    showsDetail: isSameRouteAsMainAction,
                                    onSelect: selectModule,
                                    onOpen: {
                                        if isSameRouteAsMainAction {
                                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.34)) {
                                                scrollProxy.scrollTo("hall-detail-page", anchor: .top)
                                            }
                                        } else {
                                            onNavigate(focusedItem.route)
                                        }
                                    }
                                )
                                .frame(height: rulerHeight)

                                SLArchiveDetailCanvas(
                                    snapshot: snap,
                                    motion: focusController.motionState,
                                    subject: subjectFilterBinding,
                                    isSettled: focusController.isSettled,
                                    minimumHeight: max(372, availableHeight - rulerHeight - 30),
                                    onNavigate: onNavigate
                                )
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 16)
                            .id("hall-detail-page")
                            .opacity(morphDetailOpacity)
                            .offset(y: morphDetailOffsetY)
                            .allowsHitTesting(!morphOverlayMode && !isInspectingBinding.wrappedValue)
                            .accessibilityHidden(morphOverlayMode || isInspectingBinding.wrappedValue)
                        }
                    }
                    .scrollTargetLayout()
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .coordinateSpace(name: "sl-hall-scroll")
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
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
            }
        }
        .environment(\.colorScheme, .dark)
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

    private func hallHeader(snapshot: SLStudyHallSnapshot) -> some View {
        HStack(spacing: 6) {
            if dynamicTypeSize.isAccessibilitySize {
                SLArchiveSubjectMenu(subject: subjectFilterBinding)
            } else {
                HStack(spacing: 0) {
                    ForEach(SLStudyHallSnapshot.subjectFilterOptions) { option in
                        let active = currentSubjectFilter == option.id
                        Button {
                            subjectFilterBinding.wrappedValue = option.id
                        } label: {
                            Text(option.id == 0 ? "全部" : option.title)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .foregroundStyle(.white.opacity(active ? 1 : 0.54))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .overlay(alignment: .bottom) {
                                    if active {
                                        Capsule().fill(.white.opacity(0.8)).frame(width: 12, height: 1)
                                            .padding(.bottom, 5)
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel(option.title)
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .background { Capsule().fill(.white.opacity(0.04)).frame(height: 32) }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hall-subject-filter")
            }
            if snapshot.hasUnfinishedExam {
                Button { onNavigate("/mock-exam") } label: {
                    Image(systemName: "timer").frame(width: 44, height: 44)
                }
                .accessibilityLabel("继续未交卷模考")
                .accessibilityIdentifier("study-hall-resume")
            }
            if isPermanentMode {
                Menu {
                    ForEach(Self.overflowRoutes) { entry in
                        Button(entry.name, systemImage: entry.icon) { onNavigate(entry.route) }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("更多学习工具")
                .accessibilityIdentifier("study-more")
            }
        }
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }


    private func accessibilityEightModuleList(items: [SLGlassArchiveItem], focusedIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                let accent = SLArchiveOpticalPalette.lightColor(SLGlassArchiveProjection.lightSource)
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

private struct SLArchiveSubjectMenu: View {
    @Binding var subject: Int

    var body: some View {
        Menu {
            Picker("学科筛选", selection: $subject) {
                ForEach(SLStudyHallSnapshot.subjectFilterOptions) { option in
                    Text(option.title).tag(option.id)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(SLStudyHallSnapshot.shortSubjectName(for: subject))
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.caption.weight(.medium))
            .frame(minHeight: 44)
        }
        .accessibilityIdentifier("archive-detail-subject")
    }
}

private struct SLArchiveRuler: View {
    let items: [SLGlassArchiveItem]
    @ObservedObject var controller: SLArchiveFocusController
    @ObservedObject var motion: SLArchiveMotionState
    let showsDetail: Bool
    let onSelect: (Int) -> Void
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var index: Int { min(items.count - 1, max(0, Int(motion.continuousQ.rounded()))) }
    private var accent: Color { SLArchiveOpticalPalette.lightColor(SLGlassArchiveProjection.lightSource) }

    var body: some View {
        let item = items[index]
        let drift = motion.continuousQ - Double(index)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.title)
                            .font(.headline.weight(.medium))
                        Text(item.metricSummary)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: showsDetail ? "arrow.down" : "arrow.up.right")
                        .font(.callout)
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.06), in: Circle())
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
            }
            .offset(x: reduceMotion ? 0 : -CGFloat(drift) * 16)
            .opacity(reduceMotion ? 1 : 1 - min(1, abs(drift) * 1.6))
            .disabled(!controller.isSettled)
            .accessibilityLabel(showsDetail ? "查看明细" : item.ctaTitle)
            .accessibilityIdentifier(showsDetail ? "archive-show-detail" : "archive-open-focused")

            Spacer(minLength: 10)
            HStack(spacing: 8) {
                ForEach(-2...2, id: \.self) { step in
                    let target = index + step
                    if items.indices.contains(target) {
                        Button {
                            if step == 0 { onOpen() } else { onSelect(target) }
                        } label: {
                            if step == 0 {
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.black)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                                    .padding(.horizontal, 12)
                                    .frame(height: 26)
                                    .background(accent, in: Capsule())
                            } else {
                                Image(systemName: items[target].icon)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white.opacity(abs(step) == 1 ? 0.74 : 0.4))
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        .disabled(step == 0 && !controller.isSettled)
                        .accessibilityLabel(items[target].title)
                        .accessibilityAddTraits(step == 0 ? .isSelected : [])
                    } else {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 44)
                    }
                }
            }
            .frame(height: 44)
            track
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.065), .white.opacity(0.105), .white.opacity(0.045)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.white.opacity(0.09), lineWidth: 0.5)
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive-control-bar")
    }

    private var track: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let interval = width / CGFloat(items.count)
            let gain = CGFloat(SLArchiveFocusController.dragStepAt393) / interval
            let x = interval * (CGFloat(motion.continuousQ) + 0.5)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    for tick in 0..<(items.count * 8) {
                        let major = tick % 8 == 4
                        let height: CGFloat = major ? 10 : 4
                        let tickX = CGFloat(tick) * interval / 8
                        let mark = CGRect(x: tickX, y: 16 - height, width: 0.75, height: height)
                        context.fill(Path(mark), with: .color(.white.opacity(major ? 0.65 : 0.28)))
                    }
                }
                Capsule().fill(accent).frame(width: 2, height: 16)
                    .position(x: x, y: 9)
                HStack(spacing: 0) {
                    ForEach(items) { leaf in
                        Text(leaf.code)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(leaf.index == index ? accent : .white.opacity(0.45))
                            .frame(width: interval)
                    }
                }
                .offset(y: 23)
                SLArchiveStageGestureBridge(
                    isEnabled: true,
                    onPanBegan: { controller.beginDrag() },
                    onPanChanged: { tx, vx in
                        controller.updateDrag(translationX: -tx * gain, velocityX: -vx * gain, stageWidth: 393)
                    },
                    onPanEnded: { vx in
                        controller.endDrag(velocityX: -vx * gain, stageWidth: 393, reduceMotion: reduceMotion)
                    },
                    onTap: { point in onSelect(min(items.count - 1, Int(point.x / interval))) }
                )
            }
        }
        .frame(height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("模块刻度")
        .accessibilityValue(items[index].title)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSelect(min(items.count - 1, index + 1))
            case .decrement: onSelect(max(0, index - 1))
            @unknown default: break
            }
        }
    }
}

private struct SLArchiveDetailCanvas: View {
    let snapshot: SLStudyHallSnapshot
    @ObservedObject var motion: SLArchiveMotionState
    @Binding var subject: Int
    let isSettled: Bool
    let minimumHeight: CGFloat
    let onNavigate: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.displayScale) private var displayScale

    private var item: SLGlassArchiveItem {
        snapshot.items[min(snapshot.items.count - 1, max(0, Int(motion.continuousQ.rounded())))]
    }

    var body: some View {
        let accent = SLArchiveOpticalPalette.lightColor(SLGlassArchiveProjection.lightSource)
        let drift = CGFloat(motion.continuousQ - Double(item.index))
        let glide = reduceMotion ? 0 : CGFloat(sin(motion.continuousQ * 2 * .pi)) * 0.32
        let goal = max(1, snapshot.dailyGoal)
        let completed = min(goal, snapshot.todayPracticeCount)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Button { onNavigate(item.route) } label: {
                    HStack(spacing: 7) {
                        Text(item.title).font(.title2.weight(.semibold))
                        Image(systemName: "arrow.up.right").font(.caption.weight(.medium))
                    }
                    .frame(minHeight: 44)
                }
                .disabled(!isSettled)
                .accessibilityLabel(item.ctaTitle)
                .accessibilityIdentifier("archive-detail-open")
                Spacer(minLength: 4)
                SLArchiveSubjectMenu(subject: $subject)
            }

            Button { onNavigate(item.route) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.detailLine)
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.84))
                        .fixedSize(horizontal: false, vertical: true)
                    SLArchiveModuleDetailBody(payload: item.detailPayload, accent: accent)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 17))
                .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.14), lineWidth: 0.6) }
                .contentShape(Rectangle())
            }
            .disabled(!isSettled)
            .offset(x: reduceMotion ? 0 : -drift * 24)
            .opacity(reduceMotion ? 1 : 1 - Double(min(1, abs(drift) * 2)))

            Spacer(minLength: 0)
            Button { onNavigate("/practice") } label: {
                VStack(spacing: 9) {
                    HStack {
                        Text("今日刷题")
                        Spacer()
                        Text("\(snapshot.todayPracticeCount) / \(goal)")
                        Image(systemName: "arrow.up.right")
                    }
                    ProgressView(value: Double(completed), total: Double(goal))
                        .tint(.white.opacity(0.92))
                }
                .font(.footnote.monospacedDigit())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            HStack(spacing: 12) {
                Button { onNavigate("/flashcards") } label: {
                    Label("待背 \(snapshot.dueCardCount)", systemImage: "rectangle.on.rectangle")
                }
                Spacer(minLength: 0)
                Button { onNavigate("/history") } label: {
                    Label("正确率 \(snapshot.accuracyText)", systemImage: "chart.line.uptrend.xyaxis")
                }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white.opacity(0.78))
            .frame(minHeight: 32)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, minHeight: minimumHeight - 76, alignment: .topLeading)
        .background { folderFront(accent: accent, drift: glide) }
        .padding(.top, 76)
        .background { folderBack(accent: accent, drift: glide) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive-detail")
    }

    private func folderFront(accent: Color, drift: CGFloat) -> some View {
        let edge = SLPocketShape()
        return ZStack {
            Color(red: 0.026, green: 0.26, blue: 0.16).opacity(reduceTransparency ? 1 : 0.72)
            LinearGradient(colors: [accent.opacity(0.26), accent.opacity(0.07), .black.opacity(0.21)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            if !reduceTransparency {
                RadialGradient(colors: [accent.opacity(0.29), .clear],
                               center: UnitPoint(x: 0.68 + 0.23 * drift, y: 0.05),
                               startRadius: 1, endRadius: 270)
            }
        }
        .clipShape(edge)
        .overlay {
            edge.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.64), accent.opacity(0.33), .white.opacity(0.16)],
                               startPoint: .topTrailing, endPoint: .bottomLeading),
                lineWidth: 1 / max(1, displayScale)
            )
        }
        .scaleEffect(x: -1, y: 1)
        .shadow(color: .black.opacity(0.16), radius: 4, y: -1)
    }

    private func folderBack(accent: Color, drift: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                Color(red: 0.044, green: 0.20, blue: 0.145)
                LinearGradient(colors: [accent.opacity(0.13), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                ForEach(0..<3, id: \.self) { layer in
                    let t = CGFloat(layer)
                    let source = snapshot.items[(item.index + snapshot.items.count + layer - 2) % snapshot.items.count]
                    let shift = w * (0.09 + t * 0.15) - drift * (8 + t * 11)
                    let sheet = RoundedRectangle(cornerRadius: 16, style: .continuous)
                    Button { onNavigate(source.route) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: source.icon)
                            if layer == 2 {
                                Text(source.shortBadge).lineLimit(1).minimumScaleFactor(0.7)
                                Spacer(minLength: 2)
                                Image(systemName: "arrow.up.right")
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(14)
                        .frame(width: w * 0.52, height: 160, alignment: .topLeading)
                        .background {
                            sheet.fill(LinearGradient(colors: [.white.opacity(0.22), accent.opacity(0.13)],
                                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                            sheet.strokeBorder(.white.opacity(0.38), lineWidth: 0.65)
                        }
                        .contentShape(sheet)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isSettled)
                    .accessibilityLabel(source.ctaTitle)
                    .rotationEffect(.degrees(Double(layer - 2) * 4))
                    .offset(x: shift, y: 35 - t * 10)
                }
            }
            .frame(width: w, height: geo.size.height)
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.17), lineWidth: 0.6) }
        }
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
                                .fill(accent.opacity(0.48 + 0.12 * Double(row.subjectID.magnitude % 5)))
                                .frame(width: 6, height: 6)
                            Text(row.subjectName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.white.opacity(0.78))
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
                        .fill(accent.opacity(0.48 + 0.12 * Double(m.id.magnitude % 5)))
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
                        .fill(accent.opacity(0.48 + 0.12 * Double(m.id.magnitude % 5)))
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
