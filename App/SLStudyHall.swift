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
    var onNavigateSubjectModule: ((String, Int) -> Void)? = nil
    var prewarmedSnapshot: SLStudyHallSnapshot? = nil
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
    @State private var scrollAtTop = true
    @State private var inspectScrollStartK: Double? = nil

    init(
        onNavigate: @escaping (String) -> Void,
        onNavigateSubjectModule: ((String, Int) -> Void)? = nil,
        prewarmedSnapshot: SLStudyHallSnapshot? = nil,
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
        self.onNavigateSubjectModule = onNavigateSubjectModule
        self.prewarmedSnapshot = prewarmedSnapshot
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
        _cachedSnapshot = State(initialValue: prewarmedSnapshot)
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

    /// Zero-string-allocation O(1) mutation stamp refreshing `cachedSnapshot` only when real study data or filter changes.
    private var progressStamp: SLStudyHallProgressStamp {
        SLStudyHallProgressStamp(from: study, subjectFilter: currentSubjectFilter, dayStamp: Int(activeDayStamp))
    }

    private var activeSnapshot: SLStudyHallSnapshot {
        if let cachedSnapshot, cachedSnapshot.subjectFilter == currentSubjectFilter {
            return cachedSnapshot
        }
        if let prewarmedSnapshot, prewarmedSnapshot.subjectFilter == currentSubjectFilter {
            return prewarmedSnapshot
        }
        return SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
    }

    private func triggerSubjectModule(route: String, subjectID: Int) {
        if let onNavigateSubjectModule {
            onNavigateSubjectModule(route, subjectID)
            return
        }
        if (1...4).contains(subjectID) {
            switch route {
            case "/practice":
                if study.progress.subject != subjectID { study.progress.subject = subjectID }
            case "/flashcards":
                if study.progress.cardSubject != subjectID { study.progress.cardSubject = subjectID }
            case "/knowledge", "/knowledge/map", "/wrong-book", "/mock-exam":
                subjectFilterBinding.wrappedValue = subjectID
            default:
                break
            }
        }
        onNavigate(route)
    }

    private func handleVerticalScrollOffset(_ offsetY: CGFloat, availableHeight: CGFloat, stageHeight: CGFloat) {
        let offscreen = offsetY >= stageHeight
        if offscreen != stageScrolledOffscreen {
            stageScrolledOffscreen = offscreen
        }
        let atTop = abs(offsetY) < 1.5
        if atTop != scrollAtTop {
            scrollAtTop = atTop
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
                                .padding(.bottom, 16)
                            SLHallPocketGallery(
                                snapshot: snap,
                                focusedItem: focusedItem,
                                motion: focusController.motionState,
                                subjectFilter: subjectFilterBinding,
                                isActive: isRenderingActive && !morphOverlayMode,
                                onOpenSubjectModule: triggerSubjectModule
                            )
                            .padding(.horizontal, 16)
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
                                    isScrollAtTop: scrollAtTop,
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

                            VStack(spacing: 0) {
                                SLArchiveRuler(
                                    items: snap.items,
                                    controller: focusController,
                                    motion: focusController.motionState,
                                    onSelect: selectModule,
                                    onOpen: {
                                        onNavigate(focusedItem.route)
                                    }
                                )

                                SLHallOpticalSeamBridge(
                                    motion: focusController.motionState,
                                    itemCount: snap.items.count
                                )

                                SLHallPocketGallery(
                                    snapshot: snap,
                                    focusedItem: focusedItem,
                                    motion: focusController.motionState,
                                    subjectFilter: subjectFilterBinding,
                                    isActive: isRenderingActive && !morphOverlayMode,
                                    onOpenSubjectModule: triggerSubjectModule
                                )
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 18)
                            .opacity(morphDetailOpacity)
                            .offset(y: morphDetailOffsetY)
                            .allowsHitTesting(!morphOverlayMode && !isInspectingBinding.wrappedValue)
                            .accessibilityHidden(morphOverlayMode || isInspectingBinding.wrappedValue)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .coordinateSpace(name: "sl-hall-scroll")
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
                        .init(color: SLArchiveOpticalPalette.voidMid, location: 0.44),
                        .init(color: Color(red: 16.0 / 255.0, green: 18.0 / 255.0, blue: 21.0 / 255.0), location: 1.0),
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
            if let cachedSnapshot, cachedSnapshot.subjectFilter == currentSubjectFilter {
                // Keep warm snapshot without redundant 992-item scan
            } else if let prewarmedSnapshot, prewarmedSnapshot.subjectFilter == currentSubjectFilter {
                cachedSnapshot = prewarmedSnapshot
            } else {
                cachedSnapshot = SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
            }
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
        .onChange(of: progressStamp) { _, _ in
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
                    Image(systemName: "arrow.up.right")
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
            .accessibilityLabel(item.ctaTitle)
            .accessibilityIdentifier("archive-open-focused")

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
        .accessibilityIdentifier("archive-ruler")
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

/// Luminous optical bridge connecting `SLArchiveRuler`'s live tick beam directly into the top specular rim of `SLHallPocketGallery`.
private struct SLHallOpticalSeamBridge: View {
    @ObservedObject var motion: SLArchiveMotionState
    let itemCount: Int

    var body: some View {
        let lightX = min(0.90, max(0.10, CGFloat(motion.continuousQ + 0.5) / CGFloat(max(1, itemCount))))
        let accent = SLArchiveOpticalPalette.lightColor(SLGlassArchiveProjection.lightSource)
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let beamX = w * lightX
            ZStack {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(0.24), accent.opacity(0.06), .clear],
                            center: .center,
                            startRadius: 1,
                            endRadius: 68
                        )
                    )
                    .frame(width: 136, height: 14)
                    .position(x: beamX, y: 5)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accent.opacity(0.65), Color.white.opacity(0.32), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1.5, height: 10)
                    .position(x: beamX, y: 5)
            }
        }
        .frame(height: 10)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
