import SwiftUI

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
    var embeddedInHome: Bool = false
    var zoomNamespace: Namespace.ID? = nil
    var onFirstFrameReady: (() -> Void)? = nil

    @EnvironmentObject private var study: Learning
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var localFocusedIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    @State private var localSubjectFilter: Int = 0
    @State private var isInspecting: Bool = false
    @State private var cachedSnapshot: SLStudyHallSnapshot?
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var focusedIndexBinding: Binding<Int> {
        externalFocusedIndex ?? $localFocusedIndex
    }

    private var subjectFilterBinding: Binding<Int> {
        externalSubjectFilter ?? $localSubjectFilter
    }

    private var currentFocusedIndex: Int {
        focusedIndexBinding.wrappedValue
    }

    private var currentSubjectFilter: Int {
        subjectFilterBinding.wrappedValue
    }

    /// Lightweight scalar fingerprint so `cachedSnapshot` refreshes only on actual study data or subject-filter mutation.
    private var progressDigest: String {
        let p = study.progress
        let examTag = p.exam.map { "\($0.id.uuidString)-\($0.index)-\($0.answers.count)-\($0.submitted != nil)" } ?? "none"
        return "\(currentSubjectFilter)|\(p.practice.count)|\(p.ratings.count)|\(p.cards.count)|\(p.notes.count)|\(p.additional.count)|\(p.bookmarked.count)|\(p.exams.count)|\(p.goal)|\(examTag)"
    }

    private var activeSnapshot: SLStudyHallSnapshot {
        if let cachedSnapshot, cachedSnapshot.subjectFilter == currentSubjectFilter {
            return cachedSnapshot
        }
        return SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
    }

    var body: some View {
        let snap = activeSnapshot
        let clampedFocus = min(max(0, currentFocusedIndex), max(0, snap.items.count - 1))
        let focusedItem = snap.items[clampedFocus]

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                hallHeader(snapshot: snap)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)

                if dynamicTypeSize.isAccessibilitySize {
                    // A2.6.1: Accessibility Dynamic Type automatically switches to a full vertical 8-module list
                    accessibilityEightModuleList(items: snap.items, focusedIndex: clampedFocus)
                        .padding(.horizontal, 20)
                } else {
                    // Full-bleed 393 × 272pt (340pt in inspect) 3D Curved Glass Archive Stage
                    SLGlassArchiveView(
                        items: snap.items,
                        focusedIndex: focusedIndexBinding,
                        isInspecting: $isInspecting,
                        lowPower: lowPower,
                        zoomNamespace: zoomNamespace,
                        onFirstFrameReady: onFirstFrameReady,
                        onOpenRoute: onNavigate
                    )

                    // A2.4.3: Compact Control Bar — exact 8pt below archive stage, 44pt visible height
                    SLArchiveCompactControlBar(
                        items: snap.items,
                        focusedIndex: clampedFocus,
                        onSelect: { nextIdx in
                            selectModule(nextIdx)
                        }
                    )
                    .padding(.top, 8)
                    .padding(.horizontal, 20)

                    // A2.4.3: Tinted Linked Detail Card — exact 16pt below control bar, 20pt horizontal margin
                    SLArchiveLinkedDetailCard(
                        item: focusedItem,
                        subjectFilterTitle: snap.subjectFilterTitle,
                        lowPower: lowPower,
                        onOpen: {
                            onNavigate(focusedItem.route)
                        }
                    )
                    .padding(.top, 16)
                    .padding(.horizontal, 20)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, embeddedInHome ? 4 : 10)
            .padding(.bottom, embeddedInHome ? 18 : 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .slStudyBackdrop(.studioPaper)
        .accessibilityIdentifier("study-hall")
        .onAppear {
            cachedSnapshot = SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
            if dynamicTypeSize.isAccessibilitySize {
                onFirstFrameReady?()
            }
        }
        .onChange(of: progressDigest) { _, _ in
            cachedSnapshot = SLStudyHallSnapshot.capture(from: study, subjectFilter: currentSubjectFilter)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func selectModule(_ nextIdx: Int) {
        if isInspecting {
            isInspecting = false
        }
        if reduceMotion {
            focusedIndexBinding.wrappedValue = nextIdx
        } else {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.87)) {
                focusedIndexBinding.wrappedValue = nextIdx
            }
        }
    }

    // MARK: - Top Title, 4-Subject Filter & Overflow Entry

    private func hallHeader(snapshot: SLStudyHallSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                SLCore500Glyph(size: 36, tint: SLStudyPalette.ink(for: scheme))

                VStack(alignment: .leading, spacing: 2.5) {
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

                if embeddedInHome {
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

    // MARK: - A2.6.1 Accessibility Dynamic Type Full Vertical 8-Module List

    private func accessibilityEightModuleList(items: [SLGlassArchiveItem], focusedIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
                Button {
                    focusedIndexBinding.wrappedValue = item.index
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

// MARK: - 2. Compact Control Bar (A2.4.3: 8pt below stage, 44pt visible height, 30pt center capsule, 14pt active tick)

private struct SLArchiveCompactControlBar: View {
    let items: [SLGlassArchiveItem]
    let focusedIndex: Int
    let onSelect: (Int) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var currentItem: SLGlassArchiveItem {
        items[min(max(0, focusedIndex), max(0, items.count - 1))]
    }

    private var previousItem: SLGlassArchiveItem? {
        focusedIndex > 0 ? items[focusedIndex - 1] : nil
    }

    private var nextItem: SLGlassArchiveItem? {
        focusedIndex + 1 < items.count ? items[focusedIndex + 1] : nil
    }

    var body: some View {
        let item = currentItem
        let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
        let hairline = 1.0 / max(1.0, displayScale)
        let totalText = String(format: "%02d", items.count)

        SLGlassGroup(spacing: 8) {
            VStack(spacing: 5) {
                HStack(spacing: 8) {
                    // Left adjacent module (>= 44pt hit height)
                    Button {
                        if let prev = previousItem {
                            onSelect(prev.index)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .semibold))
                            Text(previousItem?.title ?? "首项")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(
                            previousItem != nil
                                ? SLStudyPalette.secondaryInk(for: scheme)
                                : SLStudyPalette.tertiaryInk(for: scheme).opacity(0.45)
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(previousItem == nil)
                    .accessibilityLabel(previousItem.map { "上一模块：\($0.title)" } ?? "已在第一模块")

                    // Center selected 30pt capsule (with >= 44pt touch hit area)
                    HStack(spacing: 7) {
                        Circle()
                            .fill(accent)
                            .frame(width: 6.5, height: 6.5)

                        Text(item.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            .lineLimit(1)

                        Text("\(item.code) / \(totalText)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(accent)
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 30)
                    .modifier(
                        SLControlCenterCapsuleModifier(
                            accent: accent,
                            hairline: hairline,
                            scheme: scheme,
                            reduceTransparency: reduceTransparency
                        )
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())

                    // Right adjacent module (>= 44pt hit height)
                    Button {
                        if let next = nextItem {
                            onSelect(next.index)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(nextItem?.title ?? "末项")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(
                            nextItem != nil
                                ? SLStudyPalette.secondaryInk(for: scheme)
                                : SLStudyPalette.tertiaryInk(for: scheme).opacity(0.45)
                        )
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(nextItem == nil)
                    .accessibilityLabel(nextItem.map { "下一模块：\($0.title)" } ?? "已在最后模块")
                }
                .frame(height: 36)

                // 8 short tick marks — selected tick is 14pt wide, others 4pt wide
                HStack(spacing: 5) {
                    ForEach(items) { tickItem in
                        let selected = tickItem.index == focusedIndex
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
                    reduceMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.32, dampingFraction: 0.86),
                    value: focusedIndex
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

// MARK: - 3. Same-Color Linked Detail Card (A2.4.3: `archive-detail`, 30pt/22pt radii, 16pt top peeking sheets, min 204pt)

private struct SLArchiveLinkedDetailCard: View {
    let item: SLGlassArchiveItem
    let subjectFilterTitle: String
    let lowPower: Bool
    let onOpen: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let isDark = scheme == .dark
        let accent = SLStudyPalette.moduleColor(item.kind, for: scheme)
        let hairline = 1.0 / max(1.0, displayScale)
        let outerShape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

        VStack(spacing: 0) {
            // Top peeking back-layer document paper sheets (16pt exposed, within 12–24pt spec)
            peekingBackSheets(accent: accent, hairline: hairline, isDark: isDark)

            // Outer 30pt tinted glass body (padding 20pt, minHeight 204pt)
            VStack(alignment: .leading, spacing: 14) {
                // Header: 21pt Semibold title + module code + subject scope pill
                HStack(alignment: .center, spacing: 8) {
                    Text(item.code)
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(accent.opacity(isDark ? 0.22 : 0.14), in: Capsule(style: .continuous))

                    Text(item.title)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    Text(subjectFilterTitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            (isDark ? Color.white.opacity(0.07) : SLStudyPalette.lightPrimaryInk.opacity(0.05)),
                            in: Capsule(style: .continuous)
                        )
                }

                // Hero metric (36pt Semibold, within 32–40pt spec) + 4pt module-theme progress bar
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(item.heroNumber)
                            .font(.system(size: 36, weight: .semibold).monospacedDigit())
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            .contentTransition(.numericText())

                        Text(item.heroUnit)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(accent)

                        Spacer(minLength: 4)

                        Text(item.shortBadge)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            .lineLimit(1)
                    }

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

                // Inner 22pt module-exclusive real content card (180ms fade + 6pt vertical slide on switch)
                ZStack {
                    SLArchiveModuleDetailBody(payload: item.detailPayload, accent: accent)
                        .id(item.index)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: 6)),
                                    removal: .opacity
                                )
                        )
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    innerShape
                        .fill(isDark ? Color.white.opacity(0.06) : SLStudyPalette.lightPrimaryInk.opacity(0.038))
                        .overlay {
                            innerShape.strokeBorder(accent.opacity(isDark ? 0.22 : 0.16), lineWidth: hairline)
                        }
                }
                .animation(
                    reduceMotion ? .easeInOut(duration: 0.16) : .easeOut(duration: 0.18),
                    value: item.index
                )

                // Direct primary CTA button
                Button(action: onOpen) {
                    HStack(spacing: 8) {
                        Text(item.ctaTitle)
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule(style: .continuous))
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(SLObsidianPressStyle())
                .accessibilityIdentifier("archive-open-focused")
            }
            .padding(20)
            .frame(maxWidth: .infinity, minHeight: 204, alignment: .topLeading)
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
                                    .init(color: accent.opacity(reduceTransparency ? 0.10 : (isDark ? 0.18 : 0.12)), location: 0.0),
                                    .init(color: accent.opacity(reduceTransparency ? 0.04 : (isDark ? 0.07 : 0.04)), location: 0.65),
                                    .init(color: .clear, location: 1.0)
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
                                    .init(color: accent.opacity(0.40), location: 0.36),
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
                        radius: lowPower ? 0 : 18,
                        x: 0,
                        y: lowPower ? 0 : 10
                    )
            }
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.16) : .easeInOut(duration: 0.24),
            value: item.kind
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("archive-detail")
    }

    private func peekingBackSheets(accent: Color, hairline: CGFloat, isDark: Bool) -> some View {
        let backPaper = isDark
            ? Color(red: 224.0 / 255.0, green: 232.0 / 255.0, blue: 238.0 / 255.0).opacity(reduceTransparency ? 0.32 : 0.20)
            : Color.white.opacity(reduceTransparency ? 0.96 : 0.72)
        let frontPaper = isDark
            ? Color(red: 236.0 / 255.0, green: 242.0 / 255.0, blue: 246.0 / 255.0).opacity(reduceTransparency ? 0.46 : 0.32)
            : Color.white.opacity(reduceTransparency ? 1.0 : 0.90)

        return ZStack(alignment: .bottom) {
            // Far peeking sheet (16pt visible height)
            UnevenRoundedRectangle(
                topLeadingRadius: 14,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 14,
                style: .continuous
            )
            .fill(backPaper)
            .overlay {
                UnevenRoundedRectangle(
                    topLeadingRadius: 14,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 14,
                    style: .continuous
                )
                .strokeBorder(SLStudyPalette.dividerColor(for: scheme), lineWidth: hairline)
            }
            .padding(.horizontal, 36)
            .frame(height: 16)

            // Near peeking sheet (10pt visible height + module accent header rule)
            UnevenRoundedRectangle(
                topLeadingRadius: 14,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 14,
                style: .continuous
            )
            .fill(frontPaper)
            .overlay(alignment: .topLeading) {
                Capsule(style: .continuous)
                    .fill(accent.opacity(0.85))
                    .frame(width: 42, height: 2.5)
                    .padding(.leading, 16)
                    .padding(.top, 4)
            }
            .overlay {
                UnevenRoundedRectangle(
                    topLeadingRadius: 14,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 14,
                    style: .continuous
                )
                .strokeBorder(accent.opacity(0.28), lineWidth: hairline)
            }
            .padding(.horizontal, 22)
            .frame(height: 10)
        }
        .frame(height: 16)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
