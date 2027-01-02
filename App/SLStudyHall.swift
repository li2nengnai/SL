import SwiftUI

/// One data pass for the launch, the eight modules and their four subject shelves.
@MainActor
final class SLStudyHallCache {
    private var stamp: SLStudyHallProgressStamp?
    private(set) var current: SLStudyHallSnapshot?

    func snapshot(from study: Learning, active: Bool = true) -> SLStudyHallSnapshot {
        if !active, let current { return current }
        let day = Int(Calendar.current.startOfDay(for: .now).timeIntervalSinceReferenceDate)
        let next = SLStudyHallProgressStamp(from: study, subjectFilter: 0, dayStamp: day)
        if let current, stamp == next { return current }
        let snapshot = SLStudyHallSnapshot.capture(from: study)
        current = snapshot
        stamp = next
        return snapshot
    }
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

    static let subjectsRoute = "/subjects"

    let snapshot: SLStudyHallSnapshot
    @Binding var focusedIndex: Int
    let onNavigate: (String) -> Void
    let zoomNamespace: Namespace.ID?
    var backTitle = "空间"
    var onBack: (() -> Void)?
    var isRenderingActive = true
    var morphOverlayMode = false
    var morphTopBarOpacity = 1.0
    var morphDetailOpacity = 1.0
    var morphDetailOffsetY: CGFloat = 0
    var onStageFrameChange: ((CGRect) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isInspecting = false
    @State private var showingTools = false
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @StateObject private var focusController = SLArchiveFocusController()

    static func stageRect(in size: CGSize) -> CGRect {
        let height = max(208, min(size.width * 0.91, size.height - 236))
        let top = 56 + max(0, size.height - height - 228) * 0.42
        return CGRect(x: 0, y: top, width: size.width, height: height)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: 56)
                .opacity(morphTopBarOpacity)

            if dynamicTypeSize.isAccessibilitySize {
                ScrollView {
                    accessibilityEightModuleList(items: snapshot.items, focusedIndex: focusedIndex)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 16)
                }
                .opacity(morphDetailOpacity)
            } else {
                GeometryReader { geo in
                    let size = CGSize(width: geo.size.width, height: geo.size.height + 56)
                    let stage = Self.stageRect(in: size)
                    if size.height < 460 || dynamicTypeSize >= .xxLarge {
                        ScrollView(.vertical, showsIndicators: false) {
                            moduleStage(stage)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    } else {
                        moduleStage(stage)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !morphOverlayMode { SLHallBackdrop() }
        }
        .environment(\.colorScheme, .dark)
        .slStudyDepth(covered: showingTools)
        .allowsHitTesting(!morphOverlayMode)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("study-hall")
        .accessibilityAction(.escape) { goBack() }
        .onAppear {
            let binding = $focusedIndex
            focusController.onCommitIndex = { binding.wrappedValue = $0 }
            focusController.syncExternalIndex(focusedIndex, reduceMotion: true)
        }
        .onChange(of: focusedIndex) { _, index in
            focusController.syncExternalIndex(index, reduceMotion: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func moduleStage(_ stage: CGRect) -> some View {
        VStack(spacing: 0) {
            SLGlassArchiveView(
                items: snapshot.items,
                focusController: focusController,
                motionState: focusController.motionState,
                isInspecting: $isInspecting,
                stageHeight: stage.height,
                isRenderingActive: isRenderingActive && !showingTools,
                lowPower: lowPower,
                zoomNamespace: zoomNamespace,
                onStageFrameChange: onStageFrameChange,
                onOpenItem: openSubjects
            )
            .opacity(morphOverlayMode ? 0 : 1)
            .padding(.top, stage.minY - 56)

            Spacer(minLength: 8)
            SLArchiveRuler(
                items: snapshot.items,
                controller: focusController,
                motion: focusController.motionState,
                onSelect: { focusController.selectTarget($0, reduceMotion: reduceMotion) },
                onOpen: { openSubjects(snapshot.items[focusController.committedIndex]) }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .opacity(isInspecting ? 0.22 : morphDetailOpacity)
            .offset(y: morphDetailOffsetY)
            .allowsHitTesting(!isInspecting)
            .accessibilityHidden(isInspecting)
        }
    }

    private func openSubjects(_ item: SLGlassArchiveItem) {
        focusController.syncExternalIndex(item.index, reduceMotion: true)
        focusedIndex = item.index
        onNavigate(Self.subjectsRoute)
    }

    private func goBack() {
        if isInspecting {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { isInspecting = false }
        } else if let onBack {
            onBack()
        } else {
            dismiss()
        }
    }

    private var header: some View {
        let back = isInspecting ? "模块" : backTitle
        let accent = SLArchiveOpticalPalette.lightColor(.practice)
        return HStack(spacing: 6) {
            Button(action: goBack) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.backward")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(accent)
                    Text(back).font(.subheadline.weight(.medium)).lineLimit(1)
                }
                .padding(.horizontal, 14)
                .frame(minWidth: 44, maxWidth: 94, minHeight: 44)
                .fixedSize(horizontal: true, vertical: false)
                .background(.white.opacity(0.055), in: Capsule())
                .slGlass(in: Capsule(), style: .clear, interactive: true)
            }
            .accessibilityLabel("返回\(back)")
            .accessibilityIdentifier("close-study")

            Spacer(minLength: 0)
            if snapshot.hasUnfinishedExam {
                Button { onNavigate("/mock-exam") } label: {
                    Image(systemName: "timer").frame(width: 44, height: 44)
                }
                .accessibilityLabel("继续未交卷模考")
                .accessibilityIdentifier("study-hall-resume")
            }
            Button { showingTools = true } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 44, height: 44)
                    .slGlass(in: Circle(), style: .clear, interactive: true)
            }
            .accessibilityLabel("更多学习工具")
            .accessibilityIdentifier("study-more")
            .popover(isPresented: $showingTools, arrowEdge: .top) {
                toolsMenu
                    .presentationCompactAdaptation(.popover)
                    .presentationBackground(SLArchiveOpticalPalette.voidTop)
            }
        }
        .overlay {
            Text(isInspecting ? "近看模块" : "学习模块").font(.subheadline.weight(.semibold)).tracking(1.5)
                .foregroundStyle(SLHallSmokedPocketPalette.secondaryInk)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 16)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
    }

    private var toolsMenu: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Self.overflowRoutes) { entry in
                    Button {
                        showingTools = false
                        onNavigate(entry.route)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: entry.icon)
                                .foregroundStyle(SLArchiveOpticalPalette.lightColor(.practice))
                                .frame(width: 24)
                            Text(entry.name)
                            Spacer()
                        }
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(entry.name)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 244, height: 334)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private func accessibilityEightModuleList(items: [SLGlassArchiveItem], focusedIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                let accent = SLArchiveOpticalPalette.lightColor(SLGlassArchiveProjection.lightSource)
                Button {
                    openSubjects(item)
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
                                    .foregroundStyle(SLStudyPalette.ink(for: .dark))
                            }

                            Text(item.title)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(SLStudyPalette.ink(for: .dark))

                            Text(item.metricSummary)
                                .font(.subheadline)
                                .foregroundStyle(SLStudyPalette.ink(for: .dark))

                            Text(item.detailLine)
                                .font(.footnote)
                                .foregroundStyle(SLStudyPalette.secondaryInk(for: .dark))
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

struct SLHallBackdrop: View {
    var body: some View {
        LinearGradient(
            colors: [SLArchiveOpticalPalette.voidTop, SLArchiveOpticalPalette.voidMid, SLArchiveOpticalPalette.voidBottom],
            startPoint: .top, endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

private struct SLArchiveRuler: View {
    let items: [SLGlassArchiveItem]
    @ObservedObject var controller: SLArchiveFocusController
    @ObservedObject var motion: SLArchiveMotionState
    let onSelect: (Int) -> Void
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var rulerLens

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
                    HStack(spacing: 5) {
                        Text("学科档案")
                        Image(systemName: "chevron.forward")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(accent)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(accent.opacity(0.09), in: Capsule())
                    .overlay { Capsule().strokeBorder(accent.opacity(0.3), lineWidth: 0.7) }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .offset(x: reduceMotion ? 0 : -CGFloat(drift) * 16)
            .opacity(reduceMotion ? 1 : 1 - Double(SLStudyLaunchGeometry.smoothstep(edge0: 0.24, edge1: 0.5, x: CGFloat(abs(drift)))))
            .disabled(!controller.isSettled)
            .accessibilityLabel("查看\(item.title)学科档案")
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
                                .padding(.horizontal, 4)
                                .frame(maxWidth: .infinity)
                                .frame(height: 26)
                                .background {
                                    Capsule().fill(accent.gradient)
                                        .overlay { Capsule().strokeBorder(.white.opacity(0.36), lineWidth: 0.6) }
                                        .shadow(color: accent.opacity(0.20), radius: 6, y: 1)
                                        .matchedGeometryEffect(id: "module", in: rulerLens)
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
            .animation(reduceMotion ? nil : SLStudyMotion.settle, value: index)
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
                    onTap: { point in onSelect(min(items.count - 1, max(0, Int(point.x / interval)))) }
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
