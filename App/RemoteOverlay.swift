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

/// Primary one-hand switcher A: fixed-anchor liquid orb splitting along a thumb arc with >=16pt net clearance.
struct RemoteArcOrbSwitcher: View {
    static let orbDiameter: CGFloat = 48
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
    @State private var hoveredSlot: String?
    @State private var dragActive = false
    @State private var pulse = false

    private var visibleEntries: [RemoteAgentSlot] {
        let filtered = slots.filter { !($0.collapseWhenOffline && !$0.online) }
        let full = RemoteAgentSlot(slot: "full_screen", name: "全屏", online: true, manualOnly: false, activeOutput: false, collapseWhenOffline: false)
        return filtered + [full]
    }

    static func arcAngles(for total: Int, mirrored: Bool = false) -> (startDeg: Double, endDeg: Double) {
        let start = total <= 5 ? 188.0 : 195.0
        let end = 90.0
        return mirrored ? (180.0 - start, 180.0 - end) : (start, end)
    }

    static func fanRadius(for total: Int, containerWidth: CGFloat) -> CGFloat {
        // Guaranteed >=16pt net clearance (chord >= 64pt for 48pt orbs) within fixed-anchor horizontal reach
        let base: CGFloat = total <= 5 ? 156 : 180
        let anchorInset: CGFloat = 18 + anchorDiameter / 2 // 45pt
        let edgeSafe: CGFloat = 14 + orbDiameter / 2       // 38pt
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
        reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)
    }

    private var collapseAnimation: Animation? {
        // Critically damped (dampingFraction = 1.0) eliminates right-side overshoot tail on collapse
        reduceMotion ? nil : .spring(response: 0.20, dampingFraction: 1.0)
    }

    var body: some View {
        let entries = visibleEntries
        let arcR = Self.fanRadius(for: entries.count, containerWidth: containerWidth)
        let angles = Self.arcAngles(for: entries.count, mirrored: mirrored)
        let spanDeg = abs(angles.endDeg - angles.startDeg)

        // Outer ZStack stays strictly 54x54 so expanding never shifts the anchor center.
        SLGlassGroup(spacing: 2) {
            ZStack {
                if isExpanded {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { idx, item in
                        let off = Self.satelliteOffset(index: idx, total: entries.count, containerWidth: containerWidth, mirrored: mirrored)
                        let selected = hoveredSlot == item.slot || (!dragActive && currentSlot == item.slot)
                        Button {
                            withAnimation(collapseAnimation) {
                                isExpanded = false
                                hoveredSlot = nil
                            }
                            onSelectSlot(item.slot)
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                VStack(spacing: 2) {
                                    Image(systemName: item.symbolName)
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(item.name)
                                        .font(.system(size: 10, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(
                                    selected
                                        ? Color.black
                                        : (item.online || item.slot == "full_screen" ? Color.white : Color.white.opacity(0.55))
                                )
                                .frame(width: Self.orbDiameter, height: Self.orbDiameter)
                                .background(selected ? Color.white.opacity(0.92) : Color.clear, in: Circle())
                                .slGlass(in: Circle(), style: .remote, interactive: true)
                                .slGlassID("sat-" + item.slot, in: orbNS)

                                if item.activeOutput {
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 8, height: 8)
                                        .offset(x: 1, y: -1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .scaleEffect(selected ? 1.08 : 1.0, anchor: .center)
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
                                hoveredSlot = hit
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
            // Backdrop arc lives in .background so it never alters the 54x54 anchor layout frame
            if isExpanded {
                Group {
                    if mirrored {
                        Circle()
                            .trim(from: 0, to: spanDeg / 360.0)
                            .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 58, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    } else {
                        Circle()
                            .trim(from: (360.0 - angles.startDeg) / 360.0, to: (360.0 - angles.endDeg) / 360.0)
                            .stroke(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 58, lineCap: .round))
                    }
                }
                .frame(width: arcR * 2, height: arcR * 2)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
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
