import SwiftUI

/// M2: Interactive 2D Knowledge Map driven directly by `Study.json`'s 88 nodes & 153 persisted edges.
/// Deterministic layered layout with pan/zoom, tap-to-focus neighbor highlighting, derived parent-child
/// visual guides (never written back to Study.json), and full VoiceOver list equivalence.
struct SLKnowledgeMap: View {
    @EnvironmentObject private var model: Learning
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    @Binding var subject: Int
    @State private var selectedNodeID: Int?
    @State private var offset: CGSize = .zero
    @State private var dragDelta: CGSize = .zero
    @State private var scale: CGFloat = 1.0
    @State private var pinchScale: CGFloat = 1.0
    @State private var listMode = false

    private var activeSubjectID: Int {
        if subject > 0, model.seed.subjects.contains(where: { $0.id == subject }) {
            return subject
        }
        return model.seed.subjects.first?.id ?? 1
    }

    private var subjectCode: String {
        model.seed.subjectCode(activeSubjectID)
    }

    private var accentColor: Color {
        SLStudyPalette.subjectColor(id: activeSubjectID)
    }

    private var nodes: [Topic] {
        model.seed.knowledge_nodes
            .filter { $0.subject_id == activeSubjectID }
            .sorted { lhs, rhs in
                let l1 = lhs.level ?? (lhs.parent_id == nil ? 1 : 2)
                let l2 = rhs.level ?? (rhs.parent_id == nil ? 1 : 2)
                if l1 != l2 { return l1 < l2 }
                let s1 = lhs.sort_order ?? lhs.id
                let s2 = rhs.sort_order ?? rhs.id
                if s1 != s2 { return s1 < s2 }
                return lhs.id < rhs.id
            }
    }

    private var nodeIDSet: Set<Int> {
        Set(nodes.map(\.id))
    }

    private var persistedEdges: [KnowledgeEdge] {
        let valid = nodeIDSet
        return model.seed.knowledge_edges.filter {
            $0.subject_id == activeSubjectID && valid.contains($0.source_node_id) && valid.contains($0.target_node_id)
        }
    }

    private var derivedParentPairs: [(Int, Int)] {
        let valid = nodeIDSet
        let persistedPairs = Set(persistedEdges.map { "\($0.source_node_id)->\($0.target_node_id)" })
        return nodes.compactMap { node in
            guard let parent = node.parent_id, valid.contains(parent),
                  !persistedPairs.contains("\(parent)->\(node.id)") else { return nil }
            return (parent, node.id)
        }
    }

    private var selectedNode: Topic? {
        guard let id = selectedNodeID else { return nil }
        return nodes.first { $0.id == id }
    }

    private var neighborIDs: Set<Int> {
        guard let id = selectedNodeID else { return [] }
        var result: Set<Int> = [id]
        for edge in persistedEdges {
            if edge.source_node_id == id { result.insert(edge.target_node_id) }
            if edge.target_node_id == id { result.insert(edge.source_node_id) }
        }
        for (parent, child) in derivedParentPairs {
            if parent == id { result.insert(child) }
            if child == id { result.insert(parent) }
        }
        return result
    }

    private var layout: SLKnowledgeLayout {
        SLKnowledgeLayout(nodes: nodes)
    }

    var body: some View {
        VStack(spacing: 12) {
            subjectToolbar

            if listMode || voiceOverEnabled {
                accessibleList
            } else {
                interactiveCanvas
            }

            if let focused = selectedNode {
                detailCard(for: focused)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .accessibilityIdentifier("knowledge-map")
        .onChange(of: activeSubjectID) { _, _ in
            selectedNodeID = nil
            resetViewport()
        }
    }

    private var subjectToolbar: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.seed.subjects) { item in
                        let selected = item.id == activeSubjectID
                        let color = SLStudyPalette.subjectColor(code: item.code)
                        Button {
                            subject = item.id
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(color)
                                    .frame(width: 7, height: 7)
                                Text(item.name)
                                    .font(.caption.weight(selected ? .semibold : .medium))
                            }
                            .foregroundStyle(selected ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background {
                                Capsule()
                                    .fill(selected ? SLStudyPalette.primaryFill(for: scheme) : (scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey))
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 2)
            }

            HStack(spacing: 10) {
                SLSubjectGlyph(subjectCode: subjectCode, size: 28, tint: accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(nodes.count) 节点 · \(persistedEdges.count) 关联边")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    Text("实线为语义关联，虚线为章节层级")
                        .font(.caption2)
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }
                Spacer(minLength: 4)
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        listMode.toggle()
                    }
                } label: {
                    Image(systemName: listMode ? "point.3.connected.trianglepath.dotted" : "list.bullet")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                        .frame(width: 38, height: 38)
                        .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(listMode ? "切换图谱画布" : "切换无障碍列表")
            }
        }
    }

    private var interactiveCanvas: some View {
        let computed = layout
        let effectiveScale = min(2.2, max(0.55, scale * pinchScale))
        let totalOffset = CGSize(width: offset.width + dragDelta.width, height: offset.height + dragDelta.height)
        let focusSet = neighborIDs

        return SLStudyCard(cornerRadius: 24, padding: 0) {
            ZStack(alignment: .bottomTrailing) {
                GeometryReader { proxy in
                    let baseOrigin = CGPoint(
                        x: (proxy.size.width - computed.contentSize.width * effectiveScale) * 0.5 + totalOffset.width,
                        y: 22 + totalOffset.height
                    )

                    ZStack(alignment: .topLeading) {
                        // Layer 1: Edges (Canvas, zero timers)
                        Canvas { context, _ in
                            // Derived parent-child hierarchy lines (visual only)
                            for (parentID, childID) in derivedParentPairs {
                                guard let p1 = computed.positions[parentID], let p2 = computed.positions[childID] else { continue }
                                let a = CGPoint(x: baseOrigin.x + p1.x * effectiveScale, y: baseOrigin.y + p1.y * effectiveScale)
                                let b = CGPoint(x: baseOrigin.x + p2.x * effectiveScale, y: baseOrigin.y + p2.y * effectiveScale)
                                let active = selectedNodeID == nil || (focusSet.contains(parentID) && focusSet.contains(childID))
                                var path = Path()
                                path.move(to: a)
                                let midY = (a.y + b.y) * 0.5
                                path.addCurve(to: b, control1: CGPoint(x: a.x, y: midY), control2: CGPoint(x: b.x, y: midY))
                                context.stroke(
                                    path,
                                    with: .color(SLStudyPalette.secondaryInk(for: scheme).opacity(active ? 0.30 : 0.08)),
                                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                                )
                            }

                            // Persisted semantic edges from Study.json
                            for edge in persistedEdges {
                                guard let p1 = computed.positions[edge.source_node_id], let p2 = computed.positions[edge.target_node_id] else { continue }
                                let a = CGPoint(x: baseOrigin.x + p1.x * effectiveScale, y: baseOrigin.y + p1.y * effectiveScale)
                                let b = CGPoint(x: baseOrigin.x + p2.x * effectiveScale, y: baseOrigin.y + p2.y * effectiveScale)
                                let isFocused = selectedNodeID == edge.source_node_id || selectedNodeID == edge.target_node_id
                                let dimmed = selectedNodeID != nil && !isFocused
                                var path = Path()
                                path.move(to: a)
                                let dx = b.x - a.x
                                let dy = b.y - a.y
                                let control = CGPoint(x: (a.x + b.x) * 0.5 - dy * 0.08, y: (a.y + b.y) * 0.5 + dx * 0.08)
                                path.addQuadCurve(to: b, control: control)
                                let lineColor = isFocused ? accentColor : accentColor.opacity(dimmed ? 0.14 : 0.55)
                                let style = edge.relation_type == "contrasts"
                                    ? StrokeStyle(lineWidth: isFocused ? 2 : 1.25, dash: [6, 3])
                                    : StrokeStyle(lineWidth: isFocused ? 2 : 1.25)
                                context.stroke(path, with: .color(lineColor), style: style)
                            }
                        }
                        .allowsHitTesting(false)

                        // Layer 2: Interactive Nodes
                        ForEach(nodes) { node in
                            if let pos = computed.positions[node.id] {
                                let screenX = baseOrigin.x + pos.x * effectiveScale
                                let screenY = baseOrigin.y + pos.y * effectiveScale
                                let isSelected = selectedNodeID == node.id
                                let isNeighbor = focusSet.contains(node.id)
                                let dimmed = selectedNodeID != nil && !isNeighbor
                                let isRoot = (node.level ?? (node.parent_id == nil ? 1 : 2)) <= 1

                                Button {
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.84)) {
                                        selectedNodeID = (selectedNodeID == node.id) ? nil : node.id
                                    }
                                } label: {
                                    VStack(spacing: 2) {
                                        Text(node.title)
                                            .font(isRoot ? .caption.weight(.semibold) : .caption2.weight(.medium))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                            .foregroundStyle(isSelected ? SLStudyPalette.primaryText(for: scheme) : SLStudyPalette.ink(for: scheme))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .frame(width: isRoot ? 124 : 110, alignment: .center)
                                    .background {
                                        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        shape
                                            .fill(
                                                isSelected
                                                    ? SLStudyPalette.primaryFill(for: scheme)
                                                    : (scheme == .dark ? Color(red: 36/255, green: 36/255, blue: 35/255) : Color.white.opacity(0.92))
                                            )
                                            .overlay {
                                                shape.strokeBorder(
                                                    isSelected ? accentColor : accentColor.opacity(isNeighbor ? 0.72 : 0.28),
                                                    lineWidth: isSelected ? 1.6 : (isRoot ? 1.2 : 0.8)
                                                )
                                            }
                                            .shadow(color: Color.black.opacity(scheme == .dark ? 0.28 : 0.07), radius: 5, y: 2)
                                    }
                                    .opacity(dimmed ? 0.30 : 1.0)
                                }
                                .buttonStyle(.plain)
                                .position(x: screenX, y: screenY)
                                .accessibilityIdentifier("knowledge-node-\(node.id)")
                                .accessibilityLabel(node.title)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .onChanged { value in dragDelta = value.translation }
                            .onEnded { value in
                                offset.width += value.translation.width
                                offset.height += value.translation.height
                                dragDelta = .zero
                            }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .onChanged { value in pinchScale = value.magnification }
                            .onEnded { value in
                                scale = min(2.2, max(0.55, scale * value.magnification))
                                pinchScale = 1.0
                            }
                    )
                }
                .frame(height: 360)
                .clipped()

                // Viewport zoom/reset controls
                HStack(spacing: 6) {
                    mapControlButton("minus", label: "缩小图谱") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                            scale = max(0.55, scale - 0.2)
                        }
                    }
                    mapControlButton("plus", label: "放大图谱") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                            scale = min(2.2, scale + 0.2)
                        }
                    }
                    mapControlButton("arrow.counterclockwise", label: "重置视图") {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                            resetViewport()
                        }
                    }
                }
                .padding(12)
            }
        }
    }

    private var accessibleList: some View {
        VStack(spacing: 8) {
            ForEach(nodes) { node in
                let selected = selectedNodeID == node.id
                let degree = persistedEdges.filter { $0.source_node_id == node.id || $0.target_node_id == node.id }.count
                Button {
                    selectedNodeID = (selectedNodeID == node.id) ? nil : node.id
                } label: {
                    SLStudyInset(cornerRadius: 16, padding: 12) {
                        HStack(spacing: 10) {
                            Circle()
                                .fill(selected ? accentColor : accentColor.opacity(0.45))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(node.title)
                                    .font(.subheadline.weight(selected ? .semibold : .medium))
                                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                Text("关联 \(degree) 条 · \(model.questions.filter { $0.node == node.id }.count) 题")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            }
                            Spacer()
                            Image(systemName: selected ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("knowledge-node-\(node.id)")
            }
        }
    }

    private func detailCard(for node: Topic) -> some View {
        let linkedQuestionIDs = model.questions.filter { $0.node == node.id }.map(\.id)
        let linkedArticles = model.articles.filter { $0.node_id == node.id }
        let relatedEdges = persistedEdges.filter { $0.source_node_id == node.id || $0.target_node_id == node.id }

        return SLStudyCard(cornerRadius: 22, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.seed.subject(node.subject_id))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentColor)
                        Text(node.title)
                            .font(.headline)
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    }
                    Spacer()
                    Button {
                        selectedNodeID = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                            .frame(width: 32, height: 32)
                            .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭节点详情")
                }

                if !node.summary_md.isEmpty {
                    StudyText(node.summary_md)
                }

                if !relatedEdges.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(relatedEdges.prefix(6)) { edge in
                                let peerID = edge.source_node_id == node.id ? edge.target_node_id : edge.source_node_id
                                if let peer = nodes.first(where: { $0.id == peerID }) {
                                    Button {
                                        selectedNodeID = peer.id
                                    } label: {
                                        Text("\(edge.label)：\(peer.title)")
                                            .font(.caption2)
                                            .lineLimit(1)
                                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(accentColor.opacity(0.14), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                HStack(spacing: 10) {
                    if !linkedQuestionIDs.isEmpty {
                        NavigationLink {
                            Practice(fixed: linkedQuestionIDs)
                        } label: {
                            Label("练习关联题目 · \(linkedQuestionIDs.count)", systemImage: "pencil.line")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(SLStudyPalette.primaryText(for: scheme))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 40)
                                .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if let firstArticle = linkedArticles.first {
                        NavigationLink {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 18) {
                                    Text(firstArticle.title).font(.title2.bold())
                                    StudyText(firstArticle.raw_text_md.replacingOccurrences(of: "## ", with: "").replacingOccurrences(of: "# ", with: ""))
                                }
                                .padding(20)
                            }
                            .slStudyBackdrop()
                            .navigationTitle(model.seed.subject(firstArticle.subject_id))
                        } label: {
                            Label("笔记 · \(linkedArticles.count)", systemImage: "doc.text")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 40)
                                .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func mapControlButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                .frame(width: 34, height: 34)
                .background(scheme == .dark ? Color.black.opacity(0.55) : Color.white.opacity(0.86), in: Circle())
                .overlay(Circle().strokeBorder(SLStudyPalette.secondaryInk(for: scheme).opacity(0.22), lineWidth: 0.75))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func resetViewport() {
        offset = .zero
        dragDelta = .zero
        scale = 1.0
        pinchScale = 1.0
    }
}

/// Deterministic layered graph placement (zero force simulation, zero timers).
private struct SLKnowledgeLayout {
    let positions: [Int: CGPoint]
    let contentSize: CGSize

    init(nodes: [Topic]) {
        var buckets = [Int: [Topic]]()
        for node in nodes {
            let depth = max(1, node.level ?? (node.parent_id == nil ? 1 : 2))
            buckets[depth, default: []].append(node)
        }
        let sortedLevels = buckets.keys.sorted()
        let colSpacing: CGFloat = 132
        let rowSpacing: CGFloat = 86
        let maxCols = 4

        var map = [Int: CGPoint]()
        var cursorY: CGFloat = 34
        var maxWidth: CGFloat = 300

        for level in sortedLevels {
            let items = buckets[level] ?? []
            var rowStart = 0
            while rowStart < items.count {
                let slice = Array(items[rowStart..<min(items.count, rowStart + maxCols)])
                let rowWidth = CGFloat(max(1, slice.count - 1)) * colSpacing + 140
                maxWidth = max(maxWidth, rowWidth)
                for (i, item) in slice.enumerated() {
                    let x = 70 + CGFloat(i) * colSpacing
                    let staggerY: CGFloat = (i % 2 == 1 && slice.count > 2) ? 10 : 0
                    map[item.id] = CGPoint(x: x, y: cursorY + staggerY)
                }
                cursorY += rowSpacing
                rowStart += maxCols
            }
            cursorY += 16
        }

        self.positions = map
        self.contentSize = CGSize(width: maxWidth, height: max(220, cursorY))
    }
}
