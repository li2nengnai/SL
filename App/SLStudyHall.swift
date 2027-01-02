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
                                            withAnimation(reduceMotion ? nil : .timingCurve(0.44, 0.03, 0.43, 1, duration: 0.88)) {
                                                scrollProxy.scrollTo("hall-detail-page", anchor: .top)
                                            }
                                        } else {
                                            onNavigate(focusedItem.route)
                                        }
                                    }
                                )

                                SLHallPocketGallery(
                                    moduleTitle: focusedItem.title,
                                    viewportHeight: availableHeight,
                                    isActive: isRenderingActive && !morphOverlayMode
                                ) {
                                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.42)) {
                                        scrollProxy.scrollTo("hall-detail-page", anchor: .top)
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 14)
                            .opacity(morphDetailOpacity)
                            .offset(y: morphDetailOffsetY)
                            .allowsHitTesting(!morphOverlayMode && !isInspectingBinding.wrappedValue)
                            .accessibilityHidden(morphOverlayMode || isInspectingBinding.wrappedValue)

                            SLArchiveDetailCanvas(
                                snapshot: snap,
                                motion: focusController.motionState,
                                subject: subjectFilterBinding,
                                isSettled: focusController.isSettled,
                                canvasWidth: containerGeo.size.width - 24,
                                minimumHeight: max(390, availableHeight * 0.79),
                                onNavigate: onNavigate
                            )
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
        let start = max(0, min(index - 2, items.count - 5))
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                        Text(item.metricSummary)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.69))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: showsDetail ? "arrow.down" : "arrow.up.right")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white.opacity(0.92))
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.08), in: Circle())
                        .overlay { Circle().strokeBorder(.white.opacity(0.13), lineWidth: 0.6) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .offset(x: reduceMotion ? 0 : -CGFloat(drift) * 16)
            .opacity(reduceMotion ? 1 : 1 - min(1, abs(drift) * 1.6))
            .disabled(!controller.isSettled)
            .accessibilityLabel(showsDetail ? "查看明细" : item.ctaTitle)
            .accessibilityIdentifier(showsDetail ? "archive-show-detail" : "archive-open-focused")

            HStack(spacing: 4) {
                ForEach(start..<min(items.count, start + 5), id: \.self) { target in
                    let selected = target == index
                    Button {
                        if selected { onOpen() } else { onSelect(target) }
                    } label: {
                        if selected {
                            Text(item.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.black.opacity(0.86))
                                .lineLimit(1)
                                .minimumScaleFactor(0.76)
                                .padding(.horizontal, 11)
                                .frame(height: 24)
                                .background {
                                    Capsule().fill(accent.gradient)
                                        .overlay { Capsule().strokeBorder(.white.opacity(0.36), lineWidth: 0.6) }
                                        .shadow(color: accent.opacity(0.20), radius: 6, y: 1)
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        } else {
                            Image(systemName: items[target].icon)
                                .font(.system(size: 13))
                                .foregroundStyle(.white.opacity(abs(target - index) == 1 ? 0.8 : 0.51))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }
                    .disabled(selected && !controller.isSettled)
                    .accessibilityLabel(items[target].title)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(height: 44)
            track
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            let lightX = CGFloat(motion.continuousQ + 0.5) / CGFloat(max(1, items.count))
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.125, green: 0.130, blue: 0.128), Color(red: 0.082, green: 0.086, blue: 0.085)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                SLPocketShape()
                    .fill(LinearGradient(colors: [.white.opacity(0.068), .white.opacity(0.012)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .scaleEffect(x: -1, y: 1)
                    .offset(y: 12)
                RadialGradient(colors: [accent.opacity(0.14), .clear],
                               center: UnitPoint(x: lightX, y: 1.02), startRadius: 0, endRadius: 128)
                LinearGradient(stops: [
                    .init(color: .clear, location: 0.68),
                    .init(color: .white.opacity(0.06), location: 0.78),
                    .init(color: .clear, location: 0.84)
                ], startPoint: .topLeading, endPoint: .bottomTrailing)
                .offset(x: (lightX - 0.5) * 92)
            }
            .clipShape(shape)
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.05)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing),
                               lineWidth: 0.7)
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
            let milestoneAmber = Color(red: 0.95, green: 0.67, blue: 0.23)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    for tick in 0...(items.count * 8) {
                        let major = tick % 8 == 4
                        let tickX = CGFloat(tick) * interval / 8
                        let distSlots = abs(tickX - x) / max(1, interval)
                        let weight = max(0, 1 - distSlots)
                        let near = max(0, 1 - distSlots * 0.5)
                        let height: CGFloat = (major ? 8.5 : tick % 4 == 0 ? 5.2 : 3.0) + weight * 3.2
                        let mark = CGRect(x: tickX - 0.42, y: 18 - height, width: 0.84, height: height)
                        let alpha = (major ? 0.64 : 0.24) + Double(weight) * 0.28
                        context.fill(Path(mark), with: .color(.white.opacity(alpha)))
                        if major {
                            let slotIdx = tick / 8
                            let isBoundary = (slotIdx == 0 || slotIdx == items.count - 1)
                            let dotColor = isBoundary && weight < 0.35 ? milestoneAmber : accent
                            let dotAlpha = isBoundary ? max(0.72, 0.35 + 0.60 * Double(near)) : (0.28 + 0.64 * Double(near))
                            let dotR: CGFloat = 1.45 + 0.45 * weight
                            let dot = CGRect(x: tickX - dotR, y: 2.2 - dotR * 0.5, width: dotR * 2, height: dotR * 2)
                            context.fill(Path(ellipseIn: dot), with: .color(dotColor.opacity(dotAlpha)))
                        }
                    }
                }
                Capsule().fill(LinearGradient(colors: [.white, accent], startPoint: .top, endPoint: .bottom))
                    .frame(width: 1.9, height: 15.5)
                    .overlay(alignment: .top) {
                        Circle().fill(accent).frame(width: 5.5, height: 5.5)
                            .overlay { Circle().strokeBorder(.white.opacity(0.85), lineWidth: 0.8) }
                    }
                    .shadow(color: accent.opacity(0.75), radius: 4.5)
                    .position(x: x, y: 10.5)
                HStack(spacing: 0) {
                    ForEach(items) { leaf in
                        Text(leaf.code)
                            .font(.system(size: 10, weight: leaf.index == index ? .semibold : .medium, design: .monospaced))
                            .foregroundStyle(leaf.index == index ? accent : .white.opacity(0.46))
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

private struct SLDetailFolderFace: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let r = min(26, w * 0.07)
        let step = min(40, w * 0.103)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: r))
        p.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero)
        p.addLine(to: CGPoint(x: w * 0.25, y: 0))
        p.addCurve(to: CGPoint(x: w * 0.50, y: step),
                   control1: CGPoint(x: w * 0.34, y: 0),
                   control2: CGPoint(x: w * 0.41, y: step))
        p.addLine(to: CGPoint(x: w - r, y: step))
        p.addQuadCurve(to: CGPoint(x: w, y: step + r), control: CGPoint(x: w, y: step))
        p.addLine(to: CGPoint(x: w, y: rect.height - r))
        p.addQuadCurve(to: CGPoint(x: w - r, y: rect.height), control: CGPoint(x: w, y: rect.height))
        p.addLine(to: CGPoint(x: r, y: rect.height))
        p.addQuadCurve(to: CGPoint(x: 0, y: rect.height - r), control: CGPoint(x: 0, y: rect.height))
        p.closeSubpath()
        return p
    }
}

private struct SLArchiveDetailCanvas: View {
    let snapshot: SLStudyHallSnapshot
    @ObservedObject var motion: SLArchiveMotionState
    @Binding var subject: Int
    let isSettled: Bool
    let canvasWidth: CGFloat
    let minimumHeight: CGFloat
    let onNavigate: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.displayScale) private var displayScale

    private var item: SLGlassArchiveItem {
        snapshot.items[min(snapshot.items.count - 1, max(0, Int(motion.continuousQ.rounded())))]
    }

    private struct InnerSheetLayout {
        let source: SLGlassArchiveItem
        let layer: Int
        let width: CGFloat
        let height: CGFloat
        let angleDegrees: Double
        let offsetX: CGFloat
        let offsetY: CGFloat
    }

    private func innerSheetLayouts(width w: CGFloat, reveal: CGFloat, drift: CGFloat) -> [InnerSheetLayout] {
        let angles: [Double] = [-8, -4, 0]
        let xRatios: [CGFloat] = [0.11, 0.255, 0.40]
        let yRatios: [CGFloat] = [0.54, 0.39, 0.22]
        let widths: [CGFloat] = [w * 0.45, w * 0.47, w * 0.50]
        return (0..<3).map { layer in
            let source = snapshot.items[(item.index + snapshot.items.count + layer - 2) % snapshot.items.count]
            let parallax = reduceMotion ? 0 : drift * (6 + CGFloat(layer) * 9)
            return InnerSheetLayout(
                source: source,
                layer: layer,
                width: widths[layer],
                height: reveal + 78,
                angleDegrees: reduceMotion ? 0 : angles[layer],
                offsetX: w * xRatios[layer] - parallax,
                offsetY: reveal * yRatios[layer]
            )
        }
    }

    var body: some View {
        let accent = Color(red: 0.67, green: 1.0, blue: 0.82)
        let drift = CGFloat(motion.continuousQ - Double(item.index))
        let glide = reduceMotion ? 0 : CGFloat(sin(motion.continuousQ * 2 * .pi)) * 0.30
        let activity = snapshot.activity(for: item)
        let reveal = min(112, max(72, canvasWidth * 0.215))
        let inset = min(24, max(16, canvasWidth * 0.056))

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Button { onNavigate(item.route) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text(item.title).font(.title3.weight(.semibold))
                            Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold))
                                .foregroundStyle(accent.opacity(0.92))
                        }
                        Text(item.floatingCaption)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.80))
                            .lineLimit(1).minimumScaleFactor(0.76)
                    }
                    .frame(minHeight: 44)
                }
                .disabled(!isSettled)
                .accessibilityLabel(item.ctaTitle)
                .accessibilityIdentifier("archive-detail-open")
                Spacer(minLength: 4)
                Group {
                    if let id = item.fixedSubjectID {
                        Text(SLStudyHallSnapshot.shortSubjectName(for: id))
                            .font(.caption.weight(.medium))
                            .frame(minHeight: 32)
                            .accessibilityIdentifier("archive-fixed-subject")
                    } else {
                        SLArchiveSubjectMenu(subject: $subject)
                    }
                }
                .padding(.horizontal, 12)
                .background {
                    Capsule()
                        .fill(Color.black.opacity(0.22))
                        .overlay { Capsule().strokeBorder(.white.opacity(0.16), lineWidth: 0.65) }
                        .frame(height: 28)
                }
                .fixedSize()
                .padding(.top, min(32, canvasWidth * 0.078))
            }

            dailyProgress(count: activity.today, item: item, accent: accent)

            Button { onNavigate(item.route) } label: {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 12) {
                        Image(systemName: item.icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(accent)
                            .frame(width: 34, height: 34)
                            .background(
                                Circle()
                                    .fill(Color(red: 0.05, green: 0.24, blue: 0.15).opacity(0.72))
                                    .overlay { Circle().strokeBorder(accent.opacity(0.38), lineWidth: 0.75) }
                            )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.detailLine)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.96))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(item.metricSummary)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.76))
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background {
                        let rowShape = RoundedRectangle(cornerRadius: 17, style: .continuous)
                        rowShape.fill(LinearGradient(
                            colors: [.white.opacity(0.12), Color(red: 0.03, green: 0.16, blue: 0.10).opacity(0.34)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        rowShape.strokeBorder(LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.07)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ), lineWidth: 1.1 / displayScale)
                    }

                    SLArchiveModuleDetailBody(payload: item.detailPayload, accent: accent)
                        .environment(\.colorScheme, .dark)
                        .padding(15)
                        .frame(maxWidth: .infinity, minHeight: max(96, minimumHeight - reveal - 360), alignment: .leading)
                        .background {
                            let pane = RoundedRectangle(cornerRadius: 18, style: .continuous)
                            pane.fill(LinearGradient(
                                colors: [.white.opacity(0.10), Color(red: 0.02, green: 0.13, blue: 0.08).opacity(0.38)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ))
                            pane.strokeBorder(LinearGradient(
                                colors: [.white.opacity(0.25), .white.opacity(0.05), .white.opacity(0.12)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ), lineWidth: 1.2 / displayScale)
                        }
                }
                .contentShape(Rectangle())
            }
            .disabled(!isSettled)
            .offset(x: reduceMotion ? 0 : -drift * 22)
            .opacity(reduceMotion ? 1 : 1 - Double(min(1, abs(drift) * 1.9)))

            HStack(spacing: 10) {
                statistic("待背闪卡", value: "\(activity.due)", icon: "rectangle.on.rectangle", route: "/flashcards")
                Rectangle().fill(.white.opacity(0.18)).frame(width: 1 / displayScale, height: 28)
                statistic("正确率", value: activity.accuracyText, icon: "chart.line.uptrend.xyaxis", route: "/history")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background {
                let foot = RoundedRectangle(cornerRadius: 16, style: .continuous)
                foot.fill(Color.black.opacity(0.18))
                foot.strokeBorder(.white.opacity(0.12), lineWidth: 0.7)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.16), radius: 1.2, y: 1)
        .padding(.horizontal, inset)
        .padding(.top, inset)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, minHeight: minimumHeight - reveal, alignment: .topLeading)
        .background { folderFront(drift: glide, rawDrift: drift, reveal: reveal) }
        .padding(.top, reveal)
        .background { folderBack(drift: glide, rawDrift: drift, reveal: reveal) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive-detail")
    }

    private func dailyProgress(count: Int, item: SLGlassArchiveItem, accent: Color) -> some View {
        let goal = max(1, snapshot.dailyGoal)
        let todayFraction = CGFloat(min(goal, count)) / CGFloat(goal)
        let isPractice = item.kind == .practice
        let displayFraction = isPractice
            ? todayFraction
            : min(1.0, max(0.0, CGFloat(item.progressFraction)))
        let targetRoute = isPractice ? "/practice" : item.route
        let leftLabel = isPractice ? "今日刷题" : "\(item.title)里程碑 · 今日 \(count)/\(goal)"
        let rightLabel = isPractice ? "\(count) / \(goal)" : item.shortBadge

        return Button { onNavigate(targetRoute) } label: {
            VStack(spacing: 9) {
                HStack(spacing: 6) {
                    Text(leftLabel)
                        .foregroundStyle(.white.opacity(0.88))
                    Spacer(minLength: 6)
                    Text(rightLabel)
                        .monospacedDigit()
                        .foregroundStyle(accent.opacity(0.96))
                    Image(systemName: "arrow.up.right").font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                }
                .font(.footnote.weight(.medium))
                Canvas { context, size in
                    let end = max(8, size.width - 4)
                    let x = 4 + (end - 4) * displayFraction
                    var dotted = Path()
                    dotted.move(to: CGPoint(x: x, y: 3))
                    dotted.addLine(to: CGPoint(x: end, y: 3))
                    context.stroke(
                        dotted,
                        with: .color(.white.opacity(0.56)),
                        style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [0.4, 3.6])
                    )
                    if displayFraction > 0.005 {
                        let solidRect = CGRect(x: 0, y: 2, width: x, height: 2.0)
                        context.fill(
                            Path(roundedRect: solidRect, cornerRadius: 1),
                            with: .linearGradient(
                                Gradient(colors: [accent.opacity(0.75), .white]),
                                startPoint: CGPoint(x: 0, y: 3),
                                endPoint: CGPoint(x: x, y: 3)
                            )
                        )
                    }
                    let endDot = CGRect(x: end - 1.6, y: 1.4, width: 3.2, height: 3.2)
                    context.fill(Path(ellipseIn: endDot), with: .color(.white.opacity(0.45)))

                    var marker = Path()
                    marker.move(to: CGPoint(x: x - 4.2, y: 1.2))
                    marker.addLine(to: CGPoint(x: x + 4.2, y: 1.2))
                    marker.addLine(to: CGPoint(x: x, y: 8.2))
                    marker.closeSubpath()
                    context.fill(marker, with: .color(.white))
                }
                .shadow(color: accent.opacity(0.62), radius: 3.5)
                .frame(height: 9)
                .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private func statistic(_ title: String, value: String, icon: String, route: String) -> some View {
        Button { onNavigate(route) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.medium))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.10), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption2).foregroundStyle(.white.opacity(0.74))
                    Text(value).font(.headline.monospacedDigit())
                }
                .lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private func folderFront(drift: CGFloat, rawDrift: CGFloat, reveal: CGFloat) -> some View {
        let face = SLDetailFolderFace()
        let deepEdge = Color(red: 0.065, green: 0.365, blue: 0.218)
        let jadeCore = Color(red: 0.215, green: 0.575, blue: 0.388)
        let bottomPine = Color(red: 0.032, green: 0.165, blue: 0.102)

        return GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let sheets = innerSheetLayouts(width: w, reveal: reveal, drift: rawDrift)

            ZStack(alignment: .topLeading) {
                // Base translucent deep-emerald glass body
                LinearGradient(
                    stops: [
                        .init(color: deepEdge, location: 0.02),
                        .init(color: jadeCore, location: min(0.88, max(0.18, 0.48 + drift * 0.16))),
                        .init(color: deepEdge, location: 0.98)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .opacity(reduceTransparency ? 1.0 : 0.88)

                // Optical under-lip transmission: blurred continuation of the 3 inner glass sheets fading into the emerald pocket
                if !reduceTransparency {
                    ZStack(alignment: .topLeading) {
                        ForEach(0..<sheets.count, id: \.self) { idx in
                            let spec = sheets[idx]
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color(red: 0.58, green: 0.98, blue: 0.78).opacity(0.30 + Double(idx) * 0.07),
                                            Color(red: 0.18, green: 0.62, blue: 0.41).opacity(0.12)
                                        ],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(.white.opacity(0.35), lineWidth: 1.0)
                                }
                                .frame(width: spec.width, height: spec.height)
                                .rotationEffect(.degrees(spec.angleDegrees), anchor: .topLeading)
                                .offset(x: spec.offsetX, y: spec.offsetY - reveal + 3.5)
                        }
                    }
                    .blur(radius: 9.5)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0.82), location: 0.0),
                                .init(color: .white.opacity(0.34), location: 0.20),
                                .init(color: .clear, location: 0.46)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    RadialGradient(
                        colors: [Color(red: 0.66, green: 1.0, blue: 0.83).opacity(0.24), .clear],
                        center: UnitPoint(x: 0.48 + drift * 0.16, y: 0.04),
                        startRadius: 2,
                        endRadius: w * 0.46
                    )
                }

                // Vertical Beer-Lambert depth falloff into shadowed emerald base
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: bottomPine.opacity(0.45), location: 0.48),
                        .init(color: bottomPine.opacity(0.86), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: w, height: h)
            .clipShape(face)
            .overlay {
                face.stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.86), location: 0.0),
                            .init(color: Color(red: 0.76, green: 1.0, blue: 0.88).opacity(0.62), location: 0.36),
                            .init(color: .white.opacity(0.20), location: 0.72),
                            .init(color: .white.opacity(0.08), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2.2 / displayScale
                )
            }
            .shadow(color: .black.opacity(0.26), radius: 8, y: -2)
        }
        .allowsHitTesting(false)
    }

    private func folderBack(drift: CGFloat, rawDrift: CGFloat, reveal: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return GeometryReader { geo in
            let w = max(1, geo.size.width)
            let sheets = innerSheetLayouts(width: w, reveal: reveal, drift: rawDrift)
            ZStack(alignment: .topLeading) {
                LinearGradient(
                    colors: [
                        Color(red: 0.036, green: 0.185, blue: 0.114),
                        Color(red: 0.022, green: 0.115, blue: 0.072)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                if !reduceTransparency {
                    RadialGradient(
                        colors: [
                            Color(red: 0.18, green: 0.64, blue: 0.41).opacity(0.56),
                            Color(red: 0.07, green: 0.34, blue: 0.21).opacity(0.22),
                            .clear
                        ],
                        center: UnitPoint(x: 0.54 + drift * 0.14, y: 0.24),
                        startRadius: 4,
                        endRadius: w * 0.62
                    )
                }
                ForEach(0..<sheets.count, id: \.self) { idx in
                    let spec = sheets[idx]
                    insert(spec.source, layer: spec.layer, width: spec.width, height: spec.height)
                        .rotationEffect(.degrees(spec.angleDegrees), anchor: .topLeading)
                        .offset(x: spec.offsetX, y: spec.offsetY)
                }
            }
            .frame(width: w, height: geo.size.height)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.32), .white.opacity(0.07)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
        }
    }

    private func insert(_ source: SLGlassArchiveItem, layer: Int, width: CGFloat, height: CGFloat) -> some View {
        let sheet = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let isFrontSheet = (layer == 2)
        let light = Double(layer) * 0.052
        return Button { onNavigate(source.route) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(isFrontSheet ? source.title : source.code)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(.white.opacity(isFrontSheet ? 0.18 : 0.12), in: Capsule())
                    if !isFrontSheet {
                        Text(source.title)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    Spacer(minLength: 2)
                    if isFrontSheet {
                        Image(systemName: "arrow.up.right.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                    }
                }
                if isFrontSheet {
                    Text(source.inspectHighlights.first ?? source.shortBadge)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.88))
                }
                HStack(spacing: 5) {
                    Capsule()
                        .fill(.white.opacity(isFrontSheet ? 0.34 : 0.20))
                        .frame(width: width * (isFrontSheet ? 0.42 : 0.30), height: 2.6)
                    Capsule()
                        .fill(.white.opacity(isFrontSheet ? 0.18 : 0.11))
                        .frame(width: width * 0.20, height: 2.6)
                }
                .padding(.top, 1)
            }
            .lineLimit(1).minimumScaleFactor(0.72)
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .padding(.top, 10)
            .frame(width: width, height: height, alignment: .topLeading)
            .background {
                sheet.fill(
                    Color(red: 0.06, green: 0.30, blue: 0.19)
                        .opacity(reduceTransparency ? 0.96 : (0.54 + Double(layer) * 0.06))
                )
                sheet.fill(LinearGradient(stops: [
                    .init(color: .white.opacity(0.22 + light), location: 0.0),
                    .init(color: .white.opacity(0.28 + light), location: 0.22),
                    .init(color: .white.opacity(0.10), location: 0.50),
                    .init(color: .white.opacity(0.18 + light * 0.5), location: 0.68),
                    .init(color: .white.opacity(0.06), location: 0.92)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                sheet.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(isFrontSheet ? 0.88 : 0.68), .white.opacity(0.16)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isFrontSheet ? 0.95 : 0.75
                )
            }
            .contentShape(sheet)
        }
        .buttonStyle(.plain)
        .disabled(!isSettled)
        .accessibilityLabel(source.ctaTitle)
        .shadow(color: .black.opacity(0.34), radius: 6 + CGFloat(layer) * 1.5, x: -4, y: 3)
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
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("−128 的补码").font(.caption.weight(.medium))
                    Spacer(minLength: 4)
                    Text("0x80")
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                }
                HStack(spacing: 4) {
                    ForEach(0..<8, id: \.self) { bit in
                        let signBit = bit == 0
                        let cell = RoundedRectangle(cornerRadius: 8, style: .continuous)
                        Text(signBit ? "1" : "0")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(signBit ? Color.black.opacity(0.86) : Color.white.opacity(0.93))
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background {
                                cell.fill(signBit ? accent : Color.black.opacity(0.19))
                                cell.strokeBorder(.white.opacity(signBit ? 0.51 : 0.15), lineWidth: 0.65)
                            }
                            .shadow(color: signBit ? accent.opacity(0.35) : .clear, radius: 5)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("二进制 1000 0000")
                Text("原码与反码均无法表示 −128")
                    .font(.caption2).foregroundStyle(.white.opacity(0.76))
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
