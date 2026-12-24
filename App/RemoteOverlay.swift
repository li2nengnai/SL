import SwiftUI

struct RemoteAgentSlot: Identifiable, Codable, Equatable {
    let slot: String
    let name: String
    let online: Bool
    let manualOnly: Bool
    let activeOutput: Bool
    let collapseWhenOffline: Bool

    var id: String { slot }

    var symbolName: String {
        switch slot {
        case "antigravity": return "sparkles"
        case "gemini": return "wand.and.stars"
        case "dsh": return "bolt"
        case "doubao": return "bubble.left.and.bubble.right"
        case "codex": return "terminal"
        default: return "rectangle.dashed"
        }
    }

    static let defaults: [RemoteAgentSlot] = [
        RemoteAgentSlot(slot: "antigravity", name: "反重力", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "gemini", name: "Gemini", online: false, manualOnly: true, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "dsh", name: "DSH", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "doubao", name: "豆包", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: false),
        RemoteAgentSlot(slot: "codex", name: "Codex", online: false, manualOnly: false, activeOutput: false, collapseWhenOffline: true),
    ]
}

struct RemoteClipboardPayload: Equatable {
    let text: String
    let sha256: String
    let utf8Bytes: Int
    let charCount: Int
    let preview: String
}

/// Top liquid droplet banner emerging cleanly below the Dynamic Island for ~0.8s on Agent switches.
struct RemoteIslandDroplet: View {
    let text: String?
    let reduceMotion: Bool

    var body: some View {
        ZStack {
            if let text, !text.isEmpty {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text(text)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .frame(height: 30)
                .slGlass(in: Capsule(), style: .clear, interactive: false)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .scale(scale: 0.45, anchor: .top).combined(with: .offset(y: -18)).combined(with: .opacity),
                            removal: .scale(scale: 0.55, anchor: .top).combined(with: .offset(y: -16)).combined(with: .opacity)
                        )
                )
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.72), value: text)
        .allowsHitTesting(false)
    }
}

/// Single-finger light-curtain (Before / Live) overlay for UI review and diff verification.
struct RemoteGhostCompareOverlay: View {
    let snapshot: UIImage
    @Binding var splitRatio: CGFloat
    let onDismiss: () -> Void

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let splitX = max(24, min(w - 24, w * splitRatio))

            ZStack(alignment: .leading) {
                Image(uiImage: snapshot)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: w, height: h)
                    .mask(
                        HStack(spacing: 0) {
                            Rectangle().frame(width: splitX)
                            Spacer(minLength: 0)
                        }
                    )
                    .allowsHitTesting(false)

                // Luminous vertical curtain line
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(0.15), .white.opacity(0.92), .white.opacity(0.15)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 2, height: h)
                    .shadow(color: .white.opacity(0.65), radius: 6, x: 0, y: 0)
                    .position(x: splitX, y: h / 2)
                    .allowsHitTesting(false)

                // Draggable glass handle
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .slGlass(in: Circle(), style: .clear, interactive: true)
                .position(x: splitX, y: h * 0.5)
                .allowsHitTesting(false)

                // Subtle top tags
                VStack {
                    HStack {
                        Text("定格快照")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .slGlass(in: Capsule(), style: .clear)
                        Spacer()
                        Button(action: onDismiss) {
                            Label("退出对比", systemImage: "xmark")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .slGlass(in: Capsule(), style: .clear, interactive: true)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 56)
                    Spacer()
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        splitRatio = max(0.06, min(0.94, val.location.x / w))
                    }
            )
            .accessibilityLabel("单指光幕对比，左右拖动查看差异")
        }
    }
}

/// Curved Liquid Glass rail shape whose rounded caps sit concentrically around the arc slots.
struct ArcTrackShape: InsettableShape {
    let radius: CGFloat
    let startDeg: Double
    let endDeg: Double
    let trackWidth: CGFloat
    let mirrored: Bool
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var arc = Path()
        arc.addArc(
            center: center,
            radius: radius,
            startAngle: .degrees(-startDeg),
            endAngle: .degrees(-endDeg),
            clockwise: mirrored
        )
        let effectiveWidth = max(2, trackWidth - insetAmount * 2)
        return arc.strokedPath(StrokeStyle(lineWidth: effectiveWidth, lineCap: .round))
    }

    func inset(by amount: CGFloat) -> ArcTrackShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}

/// Primary one-hand switcher A: fixed-anchor liquid orb opening into a native Liquid Glass arc track
/// with flush-fitted obsidian slots, a full-bleed white selection puck, and spring physics.
struct RemoteArcOrbSwitcher: View {
    static let orbDiameter: CGFloat = 44
    static let trackWidth: CGFloat = 56
    static let anchorDiameter: CGFloat = 54
    static let deadzoneRadius: CGFloat = 34

    let slots: [RemoteAgentSlot]
    let currentSlot: String
    let isAnyOutputting: Bool
    let reduceMotion: Bool
    var containerWidth: CGFloat = 393
    var mirrored: Bool = false
    @Binding var isExpanded: Bool
    let onSelectSlot: (String) -> Void

    @Namespace private var orbNS
    @Namespace private var selectionNS
    @State private var hoveredSlot: String?
    @State private var dragActive = false
    @State private var pulse = false

    private var visibleEntries: [RemoteAgentSlot] {
        let filtered = slots.filter { !($0.collapseWhenOffline && !$0.online) }
        let full = RemoteAgentSlot(slot: "full_screen", name: "全屏", online: true, manualOnly: false, activeOutput: false, collapseWhenOffline: false)
        return filtered + [full]
    }

    static func arcAngles(for total: Int, mirrored: Bool = false) -> (startDeg: Double, endDeg: Double) {
        let start = total <= 5 ? 178.0 : 180.0
        let end = total <= 5 ? 90.0 : 88.0
        return mirrored ? (180.0 - start, 180.0 - end) : (start, end)
    }

    static func fanRadius(for total: Int, containerWidth: CGFloat) -> CGFloat {
        // Guaranteed >=16pt net clearance (chord >= 61pt for a 46pt selection beside a 44pt orb) without dropping below anchor centerline
        let base: CGFloat = total <= 5 ? 161 : 192
        let anchorInset: CGFloat = 18 + anchorDiameter / 2 // 45pt
        let edgeSafe: CGFloat = 14 + orbDiameter / 2       // 36pt
        let maxReach = max(96, containerWidth - anchorInset - edgeSafe)
        return min(base, maxReach)
    }

    static func satelliteOffset(index: Int, total: Int, containerWidth: CGFloat, mirrored: Bool = false) -> CGSize {
        let radius = fanRadius(for: total, containerWidth: containerWidth)
        let (startDeg, endDeg) = arcAngles(for: total, mirrored: mirrored)
        guard total > 1 else {
            return CGSize(width: mirrored ? radius : -radius, height: 0)
        }
        let t = Double(index) / Double(max(1, total - 1))
        let rad = (startDeg + (endDeg - startDeg) * t) * .pi / 180.0
        return CGSize(width: CGFloat(cos(rad)) * radius, height: CGFloat(-sin(rad)) * radius)
    }

    static func hitTestSlot(translation: CGSize, entries: [RemoteAgentSlot], containerWidth: CGFloat, mirrored: Bool = false) -> String? {
        let dist = hypot(translation.width, translation.height)
        guard dist >= deadzoneRadius, !entries.isEmpty else { return nil }
        let (startDeg, endDeg) = arcAngles(for: entries.count, mirrored: mirrored)
        var deg = atan2(Double(-translation.height), Double(translation.width)) * 180.0 / .pi
        if !mirrored && deg < -90 { deg += 360 }
        let lo = min(startDeg, endDeg) - 16.0
        let hi = max(startDeg, endDeg) + 16.0
        guard deg >= lo && deg <= hi else { return nil }
        var best: (String, Double)?
        for (idx, item) in entries.enumerated() {
            let t = entries.count > 1 ? Double(idx) / Double(entries.count - 1) : 0
            let slotDeg = startDeg + (endDeg - startDeg) * t
            let diff = abs(deg - slotDeg)
            if best == nil || diff < best!.1 {
                best = (item.slot, diff)
            }
        }
        return best?.0
    }

    private var expandAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.74, blendDuration: 0.08)
    }

    private var selectionAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.74)
    }

    private var collapseAnimation: Animation? {
        // Critically damped spring prevents off-screen overshoot on collapse
        reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.96)
    }

    private func activeSlotID(in entries: [RemoteAgentSlot]) -> String? {
        if let hoveredSlot { return hoveredSlot }
        if !dragActive, entries.contains(where: { $0.slot == currentSlot }) {
            return currentSlot
        }
        return nil
    }

    var body: some View {
        let entries = visibleEntries
        let arcR = Self.fanRadius(for: entries.count, containerWidth: containerWidth)
        let angles = Self.arcAngles(for: entries.count, mirrored: mirrored)
        let activeID = activeSlotID(in: entries)
        let trackShape = ArcTrackShape(
            radius: arcR,
            startDeg: angles.startDeg,
            endDeg: angles.endDeg,
            trackWidth: Self.trackWidth,
            mirrored: mirrored
        )

        // Outer ZStack stays strictly 54x54 so expanding never shifts the anchor center.
        SLGlassGroup(spacing: 4) {
            ZStack {
                if isExpanded {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { idx, item in
                        let off = Self.satelliteOffset(index: idx, total: entries.count, containerWidth: containerWidth, mirrored: mirrored)
                        let selected = activeID == item.slot
                        let online = item.online || item.slot == "full_screen"
                        Button {
                            withAnimation(collapseAnimation) {
                                isExpanded = false
                                hoveredSlot = nil
                            }
                            onSelectSlot(item.slot)
                        } label: {
                            ZStack {
                                // Flush obsidian slot bed fitting snugly inside the 52pt Liquid Glass track
                                Circle()
                                    .fill(Color(red: 0.045, green: 0.055, blue: 0.072).opacity(online ? 0.90 : 0.62))
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white.opacity(online ? 0.12 : 0.06), lineWidth: 0.75)
                                    )
                                    .frame(width: Self.orbDiameter, height: Self.orbDiameter)

                                // Full-bleed white selection puck spring-gliding along the track
                                if selected {
                                    Circle()
                                        .fill(Color.white)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.75)
                                        )
                                        .shadow(color: Color.white.opacity(0.32), radius: 6, y: 0)
                                        .frame(width: Self.orbDiameter + 2, height: Self.orbDiameter + 2)
                                        .matchedGeometryEffect(id: "arc-active-slot", in: selectionNS)
                                }

                                VStack(spacing: 2) {
                                    Image(systemName: item.symbolName)
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(item.name)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .foregroundStyle(
                                    selected
                                        ? Color.black
                                        : (online ? Color.white : Color.white.opacity(0.55))
                                )
                                .frame(width: Self.orbDiameter, height: Self.orbDiameter)

                                if item.activeOutput {
                                    Circle()
                                        .fill(Color(red: 0.204, green: 0.780, blue: 0.349))
                                        .overlay(Circle().strokeBorder(selected ? Color.white : Color.black, lineWidth: 1))
                                        .frame(width: 7, height: 7)
                                        .frame(width: Self.orbDiameter, height: Self.orbDiameter, alignment: .topTrailing)
                                        .offset(x: -5, y: 5)
                                }
                            }
                            .frame(width: Self.orbDiameter, height: Self.orbDiameter)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .scaleEffect(selected ? 1.03 : 1.0, anchor: .center)
                        .animation(selectionAnimation, value: selected)
                        .offset(off)
                        .zIndex(selected ? 1.5 : 1.0)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .offset(x: -off.width, y: -off.height)
                                        .combined(with: .scale(scale: 0.25, anchor: .center))
                                        .combined(with: .opacity),
                                    removal: .offset(x: -off.width, y: -off.height)
                                        .combined(with: .scale(scale: 0.20, anchor: .center))
                                        .combined(with: .opacity)
                                )
                        )
                        .accessibilityLabel(item.name)
                    }
                }

                // Anchor cloud-core liquid orb (fixed 54x54 layout box)
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.white.opacity(isAnyOutputting ? (pulse ? 0.42 : 0.18) : 0.16),
                                    Color.white.opacity(0.02),
                                ],
                                center: .center,
                                startRadius: 2,
                                endRadius: 22
                            )
                        )
                        .frame(width: 42, height: 42)
                    Image(systemName: isExpanded ? "xmark" : "cloud.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: Self.anchorDiameter, height: Self.anchorDiameter)
                .slGlass(in: Circle(), style: .remote, interactive: true)
                .slGlassID("orb-anchor", in: orbNS)
                .contentShape(Circle())
                .zIndex(2)
                .onTapGesture {
                    withAnimation(isExpanded ? collapseAnimation : expandAnimation) {
                        isExpanded.toggle()
                        hoveredSlot = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { val in
                            if !isExpanded {
                                withAnimation(expandAnimation) {
                                    isExpanded = true
                                }
                            }
                            dragActive = true
                            let hit = Self.hitTestSlot(translation: val.translation, entries: entries, containerWidth: containerWidth, mirrored: mirrored)
                            if hit != hoveredSlot {
                                withAnimation(selectionAnimation) {
                                    hoveredSlot = hit
                                }
                            }
                        }
                        .onEnded { val in
                            let hit = Self.hitTestSlot(translation: val.translation, entries: entries, containerWidth: containerWidth, mirrored: mirrored)
                            dragActive = false
                            withAnimation(collapseAnimation) {
                                isExpanded = false
                                hoveredSlot = nil
                            }
                            if let hit {
                                onSelectSlot(hit)
                            }
                        }
                )
                .sensoryFeedback(.selection, trigger: hoveredSlot)
                .accessibilityLabel("切换 Agent 窗口")
                .accessibilityHint("按住并向左上滑动选择 Agent，或轻点展开")
            }
        }
        .frame(width: Self.anchorDiameter, height: Self.anchorDiameter)
        .background {
            // Native Liquid Glass curved arc track in .background so it never shifts the 54x54 anchor frame
            if isExpanded {
                Color.clear
                    .frame(width: arcR * 2 + Self.trackWidth, height: arcR * 2 + Self.trackWidth)
                    .slGlass(in: trackShape, style: .clear, tint: Color.black.opacity(0.28), interactive: false)
                    .overlay {
                        trackShape
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.32), Color.white.opacity(0.10), Color.white.opacity(0.22)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.75
                            )
                    }
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.84, anchor: .center).combined(with: .opacity))
            }
        }
        .animation(isExpanded ? expandAnimation : collapseAnimation, value: isExpanded)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

/// Compact quick-tool strip above the single persistent bottom input capsule.
struct RemoteCommandComposerBar: View {
    var manualOnly: Bool = false
    var hasDraft: Bool = false
    var canGhostCompare: Bool = false
    let onPasteOnly: () -> Void
    let onSafeKey: (String) -> Void
    let onScroll: (Int) -> Void
    let onGhostCompare: () -> Void
    let onClose: () -> Void

    private var keys: [(label: String, key: String)] {
        let base: [(label: String, key: String)] = [
            ("回车 ↵", "enter"),
            ("Esc", "esc"),
            ("全选", "select_all"),
            ("复制", "copy"),
            ("退格", "backspace"),
        ]
        return manualOnly ? base.filter { $0.key != "enter" } : base
    }

    var body: some View {
        SLGlassGroup(spacing: 8) {
            HStack(spacing: 4) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button { onScroll(360) } label: {
                            Label("上滚", systemImage: "arrow.up")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .slGlass(in: Capsule(), style: .clear, interactive: true)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false))

                        Button { onScroll(-360) } label: {
                            Label("下滚", systemImage: "arrow.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .slGlass(in: Capsule(), style: .clear, interactive: true)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false))

                        if !manualOnly {
                            Button(action: onPasteOnly) {
                                Text("仅粘贴")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(hasDraft ? .white : .white.opacity(0.55))
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .slGlass(in: Capsule(), style: .clear, interactive: true)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(SoftPress(fade: false))
                            .disabled(!hasDraft)
                            .accessibilityLabel("仅粘贴草稿不回车")
                        }

                        Button(action: onGhostCompare) {
                            Label("定格对比", systemImage: "rectangle.lefthalf.inset.filled.arrow.left")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(canGhostCompare ? .white : .white.opacity(0.55))
                                .padding(.horizontal, 10)
                                .frame(height: 32)
                                .slGlass(in: Capsule(), style: .clear, interactive: true)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false))
                        .disabled(!canGhostCompare)

                        ForEach(keys, id: \.key) { item in
                            Button { onSafeKey(item.key) } label: {
                                Text(item.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .frame(height: 32)
                                    .slGlass(in: Capsule(), style: .clear, interactive: true)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(SoftPress(fade: false))
                        }
                    }
                }

                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .slGlass(in: Circle(), style: .clear, interactive: true)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(fade: false))
                .accessibilityLabel("收起快捷工具带")
            }
            .padding(.horizontal, 12)
        }
    }
}
