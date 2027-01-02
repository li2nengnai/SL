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
    let query: String
    let layout: SLKnowledgeLayout
    @State private var selectedNodeID: Int?
    @State private var listMode = false
    @State private var offset = CGSize.zero
    @State private var scale: CGFloat = 1
    @Environment(\.dynamicTypeSize) private var typeSize

    private var activeSubjectID: Int { layout.subjectID }
    private var requiresList: Bool { voiceOverEnabled || typeSize.isAccessibilitySize || !query.isEmpty }

    private var subjectCode: String {
        model.seed.subjectCode(activeSubjectID)
    }

    private var accentColor: Color {
        activeSubjectID == 0 ? SLStudyPalette.accent(for: scheme) : SLStudyPalette.subjectColor(id: activeSubjectID)
    }

    var body: some View {
        VStack(spacing: 10) {
            subjectToolbar
            if listMode || requiresList {
                accessibleList
            } else {
                GeometryReader { geo in
                    VStack(spacing: 8) {
                        SLKnowledgeCanvas(layout: layout, selectedNodeID: $selectedNodeID,
                                          offset: $offset, scale: $scale)
                            .id(activeSubjectID)
                        if let focused = layout.nodes.first(where: { $0.id == selectedNodeID }) {
                            ScrollView {
                                detailCard(for: focused)
                            }
                            .id(focused.id)
                            .frame(maxHeight: geo.size.height * 0.44)
                            .transition(.opacity)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("knowledge-map")
        .onChange(of: activeSubjectID) { _, _ in
            selectedNodeID = nil
            offset = .zero
            scale = 1
        }
        .onChange(of: query) { _, _ in selectedNodeID = nil }
    }

    private var subjectToolbar: some View {
        VStack(spacing: 10) {
            if typeSize.isAccessibilitySize {
                SubjectMenu(value: $subject, all: true)
            } else {
                SLHallLens(titles: SLStudyHallSnapshot.subjectFilterOptions.map { $0.id == 0 ? "全部" : $0.title },
                           selection: $subject)
                    .buttonStyle(.plain)
                    .background(SLArchiveOpticalPalette.voidTop, in: Capsule())
                    .environment(\.colorScheme, .dark)
                    .accessibilityIdentifier("map-subject-filter")
            }

            HStack(spacing: 10) {
                if activeSubjectID == 0 {
                    Image(systemName: "point.3.connected.trianglepath.dotted").frame(width: 28, height: 28)
                } else {
                    SLSubjectGlyph(subjectCode: subjectCode, size: 28, tint: accentColor)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(layout.nodes.count) 节点 · \(layout.edges.count) 关联")
                        .font(.caption.monospacedDigit().weight(.medium))
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : SLStudyMotion.settle, value: activeSubjectID)
                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                    Text(requiresList || listMode ? "轻点节点查看详情" : "拖动画布，双指缩放，轻点查看")
                        .font(.caption2)
                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                }
                Spacer(minLength: 4)
                if !requiresList {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            listMode.toggle()
                        }
                    } label: {
                        Image(systemName: listMode ? "point.3.connected.trianglepath.dotted" : "list.bullet")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                            .frame(width: 44, height: 44)
                            .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(listMode ? "切换图谱画布" : "切换节点列表")
                    .accessibilityIdentifier("knowledge-map-mode")
                }
            }
        }
    }

    private var accessibleList: some View {
        let matches = query.isEmpty ? layout.nodes : layout.nodes.filter {
            $0.title.localizedCaseInsensitiveContains(query) || $0.summary_md.localizedCaseInsensitiveContains(query)
        }
        let counts = model.questions.reduce(into: [Int: Int]()) { result, question in
            result[question.node, default: 0] += 1
        }
        return ScrollView {
            LazyVStack(spacing: 8) {
                if matches.isEmpty {
                    ContentUnavailableView("没有匹配的节点", systemImage: "text.magnifyingglass")
                }
                ForEach(matches) { node in
                    let selected = selectedNodeID == node.id
                    let degree = layout.edges.filter { $0.source_node_id == node.id || $0.target_node_id == node.id }.count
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
                                    Text("关联 \(degree) 条 · \(counts[node.id, default: 0]) 题")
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
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    if selected { detailCard(for: node) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .id(activeSubjectID)
    }

    private func detailCard(for node: Topic) -> some View {
        let linkedQuestionIDs = model.questions.filter { $0.node == node.id }.map(\.id)
        let linkedArticles = model.articles.filter { $0.node_id == node.id }
        let relatedEdges = layout.edges.filter { $0.source_node_id == node.id || $0.target_node_id == node.id }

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
                            .frame(width: 44, height: 44)
                            .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭节点详情")
                }

                if !node.summary_md.isEmpty {
                    StudyText(node.summary_md)
                }

                if !listMode && !requiresList && !relatedEdges.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(relatedEdges) { edge in
                                let peerID = edge.source_node_id == node.id ? edge.target_node_id : edge.source_node_id
                                if let peer = layout.nodes.first(where: { $0.id == peerID }) {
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
                                            .frame(minHeight: 44)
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
                                .frame(minHeight: 44)
                                .background(SLStudyPalette.primaryFill(for: scheme), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    if let first = linkedArticles.first {
                        NavigationLink {
                            if linkedArticles.count == 1 {
                                SLArticleReader(id: first.id, isTopic: false)
                            } else {
                                List(linkedArticles) { article in
                                    NavigationLink(article.title) {
                                        SLArticleReader(id: article.id, isTopic: false)
                                    }
                                }
                                .navigationTitle("关联笔记")
                            }
                        } label: {
                            Label("笔记 · \(linkedArticles.count)", systemImage: "doc.text")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                                .background(scheme == .dark ? Color.white.opacity(0.08) : SLMistPalette.ceramicGrey, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

private struct SLKnowledgeCanvas: View {
    let layout: SLKnowledgeLayout
    @Binding var selectedNodeID: Int?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var offset: CGSize
    @Binding var scale: CGFloat
    @GestureState private var dragDelta = CGSize.zero
    @GestureState private var pinch: MagnifyGesture.Value? = nil

    private var neighborIDs: Set<Int> {
        guard let id = selectedNodeID else { return [] }
        var result: Set<Int> = [id]
        for edge in layout.edges {
            if edge.source_node_id == id { result.insert(edge.target_node_id) }
            if edge.target_node_id == id { result.insert(edge.source_node_id) }
        }
        for (parent, child) in layout.parents {
            if parent == id { result.insert(child) }
            if child == id { result.insert(parent) }
        }
        return result
    }

    var body: some View {
        let focusSet = neighborIDs
        return SLStudyCard(cornerRadius: 24, padding: 0) {
            GeometryReader { proxy in
                let size = proxy.size
                let effectiveScale = SLKnowledgeLayout.zoom(scale * (pinch?.magnification ?? 1))
                let delta = pinch == nil ? dragDelta : .zero
                let origin = layout.origin(in: size, offset: offset, scale: scale, zoom: effectiveScale,
                                           anchor: pinch?.startAnchor ?? .center, drag: delta)
                let baseOrigin = CGPoint(x: origin.width, y: origin.height)
                drawing(at: baseOrigin, size: size, scale: effectiveScale, focusSet: focusSet)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 8)
                            .updating($dragDelta) { value, state, _ in state = value.translation }
                            .onEnded { value in
                                guard pinch == nil else { return }
                                offset = layout.bounded(offset: CGSize(width: offset.width + value.translation.width,
                                                                      height: offset.height + value.translation.height),
                                                        in: size, scale: scale)
                            }
                    )
                    .simultaneousGesture(
                        MagnifyGesture()
                            .updating($pinch) { value, state, _ in state = value }
                            .onEnded { value in
                                zoom(to: scale * value.magnification, anchor: value.startAnchor, size: size)
                            }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .contentShape(Rectangle())
                    .onChange(of: selectedNodeID) { _, _ in
                        withAnimation(reduceMotion ? nil : SLStudyMotion.settle) { centerSelected(in: size) }
                    }
                    .onChange(of: size) { _, size in centerSelected(in: size) }
                    .onAppear { centerSelected(in: size) }
                    .overlay(alignment: .bottomTrailing) {
                        HStack(spacing: 4) {
                            mapControlButton("minus", label: "缩小图谱") {
                                zoom(to: scale - 0.2, anchor: .center, size: size)
                            }
                            .disabled(scale <= 0.7)
                            mapControlButton("plus", label: "放大图谱") {
                                zoom(to: scale + 0.2, anchor: .center, size: size)
                            }
                            .disabled(scale >= 2.2)
                            mapControlButton("arrow.counterclockwise", label: "重置视图") {
                                scale = 1
                                offset = .zero
                                selectedNodeID = nil
                            }
                        }
                        .padding(8)
                    }
            }
        }
    }

    private func drawing(at baseOrigin: CGPoint, size: CGSize, scale effectiveScale: CGFloat, focusSet: Set<Int>) -> some View {
        ZStack(alignment: .topLeading) {
            // Layer 1: Edges (Canvas, zero timers)
            Canvas { context, _ in
                // Derived parent-child hierarchy lines (visual only)
                for (parentID, childID) in layout.parents {
                    guard let p1 = layout.positions[parentID], let p2 = layout.positions[childID] else { continue }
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
                for edge in layout.edges {
                    guard let p1 = layout.positions[edge.source_node_id], let p2 = layout.positions[edge.target_node_id] else { continue }
                    let a = CGPoint(x: baseOrigin.x + p1.x * effectiveScale, y: baseOrigin.y + p1.y * effectiveScale)
                    let b = CGPoint(x: baseOrigin.x + p2.x * effectiveScale, y: baseOrigin.y + p2.y * effectiveScale)
                    let bend = abs(b.x - a.x) * 0.08
                    guard max(a.y, b.y) + bend >= 0, min(a.y, b.y) - bend <= size.height else { continue }
                    let isFocused = selectedNodeID == edge.source_node_id || selectedNodeID == edge.target_node_id
                    let dimmed = selectedNodeID != nil && !isFocused
                    var path = Path()
                    path.move(to: a)
                    let dx = b.x - a.x
                    let dy = b.y - a.y
                    let control = CGPoint(x: (a.x + b.x) * 0.5 - dy * 0.08, y: (a.y + b.y) * 0.5 + dx * 0.08)
                    path.addQuadCurve(to: b, control: control)
                    let color = SLStudyPalette.subjectColor(id: edge.subject_id)
                    let lineColor = isFocused ? color : color.opacity(dimmed ? 0.14 : 0.55)
                    let style = edge.relation_type == "contrasts"
                        ? StrokeStyle(lineWidth: isFocused ? 2 : 1.25, dash: [6, 3])
                        : StrokeStyle(lineWidth: isFocused ? 2 : 1.25)
                    context.stroke(path, with: .color(lineColor), style: style)
                }
            }
            .allowsHitTesting(false)

            // Layer 2: Interactive Nodes
            ForEach(layout.nodes) { node in
                if let pos = layout.positions[node.id],
                   (-64 ... size.height + 64).contains(baseOrigin.y + pos.y * effectiveScale),
                   (-90 ... size.width + 90).contains(baseOrigin.x + pos.x * effectiveScale) {
                    let accentColor = SLStudyPalette.subjectColor(id: node.subject_id)
                    let screenX = baseOrigin.x + pos.x * effectiveScale
                    let screenY = baseOrigin.y + pos.y * effectiveScale
                    let isSelected = selectedNodeID == node.id
                    let isNeighbor = focusSet.contains(node.id)
                    let dimmed = selectedNodeID != nil && !isNeighbor
                    let isRoot = (node.level ?? (node.parent_id == nil ? 1 : 2)) <= 1

                    Button {
                        withAnimation(reduceMotion ? nil : SLStudyMotion.settle) {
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
                        .frame(width: (isRoot ? 124 : 110) * min(1, effectiveScale), alignment: .center)
                        .frame(minHeight: 44)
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
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    private func zoom(to value: CGFloat, anchor: UnitPoint, size: CGSize) {
        let next = SLKnowledgeLayout.zoom(value)
        offset = layout.zoomOffset(in: size, offset: offset, scale: scale, zoom: next, anchor: anchor)
        scale = next
    }

    private func centerSelected(in size: CGSize) {
        guard let id = selectedNodeID, let point = layout.positions[id] else { return }
        let centered = CGSize(width: (layout.contentSize.width / 2 - point.x) * scale,
                              height: size.height / 2 - 22 - point.y * scale)
        offset = layout.bounded(offset: centered, in: size, scale: scale)
    }

    private func mapControlButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { action() }
        } label: {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
                .frame(width: 40, height: 40)
                .background(scheme == .dark ? Color.black.opacity(0.55) : Color.white.opacity(0.86), in: Circle())
                .overlay(Circle().strokeBorder(SLStudyPalette.secondaryInk(for: scheme).opacity(0.22), lineWidth: 0.75))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Deterministic layered graph placement (zero force simulation, zero timers).
struct SLKnowledgeLayout {
    let subjectID: Int
    let nodes: [Topic]
    let edges: [KnowledgeEdge]
    let parents: [(Int, Int)]
    let positions: [Int: CGPoint]
    let contentSize: CGSize

    init(seed: Seed, subjectID: Int) {
        self.subjectID = subjectID
        let nodes = seed.knowledge_nodes
            .filter { subjectID == 0 || $0.subject_id == subjectID }
            .sorted { lhs, rhs in
                if lhs.subject_id != rhs.subject_id { return lhs.subject_id < rhs.subject_id }
                let l1 = lhs.level ?? (lhs.parent_id == nil ? 1 : 2)
                let l2 = rhs.level ?? (rhs.parent_id == nil ? 1 : 2)
                if l1 != l2 { return l1 < l2 }
                let s1 = lhs.sort_order ?? lhs.id
                let s2 = rhs.sort_order ?? rhs.id
                if s1 != s2 { return s1 < s2 }
                return lhs.id < rhs.id
            }
        let valid = Set(nodes.map(\.id))
        let edges = seed.knowledge_edges.filter {
            (subjectID == 0 || $0.subject_id == subjectID) && valid.contains($0.source_node_id) && valid.contains($0.target_node_id)
        }
        self.nodes = nodes
        self.edges = edges
        parents = nodes.compactMap { node in
            guard let parent = node.parent_id, valid.contains(parent),
                  !edges.contains(where: { $0.source_node_id == parent && $0.target_node_id == node.id }) else { return nil }
            return (parent, node.id)
        }

        var levels = [[Topic]]()
        let sections = Dictionary(grouping: nodes, by: \.subject_id)
        for id in sections.keys.sorted() {
            let buckets = Dictionary(grouping: sections[id] ?? []) { node in
                max(1, node.level ?? (node.parent_id == nil ? 1 : 2))
            }
            levels += buckets.keys.sorted().compactMap { buckets[$0] }
        }
        let colSpacing: CGFloat = 132
        let rowSpacing: CGFloat = 86
        let maxCols = 4

        var map = [Int: CGPoint]()
        var cursorY: CGFloat = 34
        let columns = min(maxCols, levels.map(\.count).max() ?? 1)
        let maxWidth = max(300, CGFloat(columns - 1) * colSpacing + 140)

        for items in levels {
            var rowStart = 0
            while rowStart < items.count {
                let slice = Array(items[rowStart..<min(items.count, rowStart + maxCols)])
                let firstX = (maxWidth - CGFloat(slice.count - 1) * colSpacing) / 2
                for (i, item) in slice.enumerated() {
                    let x = firstX + CGFloat(i) * colSpacing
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

    static func zoom(_ value: CGFloat) -> CGFloat { min(2.2, max(0.7, value)) }

    func bounded(offset: CGSize, in size: CGSize, scale: CGFloat) -> CGSize {
        let reach = max(0, (contentSize.width * scale - size.width) / 2 + 12)
        let bottom = min(0, size.height - contentSize.height * scale - 56)
        return CGSize(width: min(reach, max(-reach, offset.width)),
                      height: min(0, max(bottom, offset.height)))
    }

    // The horizontal origin is centred, while the vertical origin is pinned to the top inset.
    func zoomOffset(in size: CGSize, offset: CGSize, scale: CGFloat, zoom: CGFloat, anchor: UnitPoint) -> CGSize {
        let ratio = zoom / scale
        let x = (anchor.x - 0.5) * size.width
        let y = anchor.y * size.height - 22
        return bounded(offset: CGSize(width: x + (offset.width - x) * ratio, height: y + (offset.height - y) * ratio),
                       in: size, scale: zoom)
    }

    func origin(in size: CGSize, offset: CGSize, scale: CGFloat, zoom: CGFloat, anchor: UnitPoint, drag: CGSize) -> CGSize {
        let shifted = CGSize(width: offset.width + drag.width, height: offset.height + drag.height)
        let position = zoomOffset(in: size, offset: shifted, scale: scale, zoom: zoom, anchor: anchor)
        return CGSize(width: (size.width - contentSize.width * zoom) / 2 + position.width, height: 22 + position.height)
    }
}
