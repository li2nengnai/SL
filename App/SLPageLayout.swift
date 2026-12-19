import SwiftUI
import UIKit

/// Synchronous gate also rejects callbacks already queued by a focused control.
@MainActor
final class SLPageEditGate: ObservableObject {
    @Published private(set) var blocksWrites = false

    func setEditing(_ value: Bool) {
        if value != blocksWrites { blocksWrites = value }
    }
}

@MainActor
final class SLPageLayouts: ObservableObject {
    @Published private(set) var value = SLPageLayoutFile()
    @Published private(set) var storageProblem: String?
    @Published var requestedEditor: String?
    private let file: URL
    private var canWrite = true

    init(file: URL = Desk.directory.appending(path: "PageLayouts-v1.json")) {
        self.file = file
        if FileManager.default.fileExists(atPath: file.path) {
            do {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
                guard (1...196_608).contains(size) else { throw CocoaError(.fileReadCorruptFile) }
                let data = try Data(contentsOf: file)
                guard (1...196_608).contains(data.count) else { throw CocoaError(.fileReadCorruptFile) }
                let saved = try JSONDecoder().decode(SLPageLayoutFile.self, from: data)
                guard SLPageLayoutFile.accepted(saved) else { throw CocoaError(.fileReadCorruptFile) }
                value = saved
            } catch {
                canWrite = false
                storageProblem = "布局文件无法读取，已暂用原样式，不覆盖以前的记录。"
            }
        }
    }

    func layout(_ key: String, _ parts: [SLRegion]) -> SLPageLayout {
        (value.pages[key] ?? .base(parts)).cleaned(for: parts)
    }

    @discardableResult
    func commit(_ layout: SLPageLayout, key: String, parts: [SLRegion]) -> Bool {
        guard canWrite else { return false }
        let clean = layout.cleaned(for: parts)
        var updated = value
        // Drop factory layouts without touching any other page.
        if clean.order == parts, clean.placements.values.allSatisfy({ $0 == .init() }) {
            updated.pages.removeValue(forKey: key)
        } else {
            updated.pages[key] = clean
        }
        guard SLPageLayoutFile.accepted(updated) else {
            storageProblem = "不能保存新布局，正在使用上次的版本。"
            return false
        }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(updated)
            guard data.count <= 196_608 else { throw CocoaError(.fileWriteOutOfSpace) }
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            value = updated
            storageProblem = nil
            return true
        } catch {
            storageProblem = "布局暂未保存；原页面和数据都还在。"
            return false
        }
    }
}

enum SLPageKey {
    static func home(_ space: String) -> String { "home." + space }
    static func study(_ route: String) -> String {
        Tool.builtins.contains(where: { $0.kind == .study && $0.id == route }) ? "study:" + route : "study:/"
    }
    static func panel(_ page: Page) -> String {
        switch page {
        case .recent: return "panel.recent"
        case .options: return "panel.settings"
        case .library: return "panel.library"
        case .spaces: return "panel.spaces"
        case .add: return "panel.add"
        case .primary: return "panel.primary"
        }
    }
}

// Actual SwiftUI regions stay mounted as their order changes. Editing never
// dispatches the functional controls. The original route owns business state.
@MainActor
struct SLComposedPage<Regions: View>: View {
    let key: String
    var titles: [SLRegion: String] = [.context: "引导", .main: "内容", .actions: "快捷入口"]
    var order: [SLRegion] = [.context, .main, .actions]
    var toolbarButton = true
    @Binding private var composing: Bool
    let region: (SLRegion) -> Regions

    init(key: String, titles: [SLRegion: String] = [.context: "引导", .main: "内容", .actions: "快捷入口"],
         order: [SLRegion] = [.context, .main, .actions], toolbarButton: Bool = true,
         composing: Binding<Bool> = .constant(false),
         @ViewBuilder region: @escaping (SLRegion) -> Regions) {
        self.key = key
        self.titles = titles
        self.order = order
        self.toolbarButton = toolbarButton
        self._composing = composing
        self.region = region
    }

    @EnvironmentObject private var layouts: SLPageLayouts
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @StateObject private var editGate = SLPageEditGate()
    @State private var draft: SLPageLayout?
    @State private var undoDraft: SLPageLayout?
    @State private var selected: SLRegion = .main
    @State private var dragging: SLRegion?
    @State private var dy: CGFloat = 0
    @State private var feedback = 0
    @State private var confirmRestore = false

    private var current: SLPageLayout { draft ?? layouts.layout(key, order) }
    private var editing: Bool { draft != nil }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                let layout = current
                ForEach(layout.order) { section in
                    let placement = layout.style(section)
                    let window = max(1, proxy.size.width)
                    let floor: CGFloat = section == .main ? 288 : 214
                    let possible = textSize.isAccessibilitySize ? window : min(window, max(floor, window * CGFloat(placement.size.fraction)))
                    sectionView(section, width: possible)
                        .frame(maxWidth: .infinity, alignment: alignment(placement.side))
                        .offset(y: dragging == section && !reduced ? dy : 0)
                        .zIndex(dragging == section ? 1 : 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: .zero) {
            if editing { editor }
        }
        .toolbar {
            if toolbarButton {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: editing ? discard : begin) {
                        Image(systemName: editing ? "xmark" : "rectangle.3.group")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(editing ? "取消编排" : "编排当前页面")
                    .accessibilityIdentifier("page-layout-start")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: feedback)
        .onChange(of: key) { _, _ in discard() }
        .onDisappear { if editing { discard() } }
        .onAppear {
            if layouts.requestedEditor == key { layouts.requestedEditor = nil; begin() }
        }
        .onChange(of: layouts.requestedEditor) { _, requested in
            if requested == key { layouts.requestedEditor = nil; begin() }
        }
        .confirmationDialog("恢复此页的默认布局？", isPresented: $confirmRestore) {
            Button("恢复为默认") { changeDraft { $0 = .base(order) } }
            Button("取消", role: .cancel) {}
        } message: { Text("原资料和其他页面不会改动，点完成后才保存。") }
    }

    private func alignment(_ side: SLRegionSide) -> Alignment {
        switch side { case .left: return .leading; case .center: return .center; case .right: return .trailing }
    }

    private func sectionView(_ part: SLRegion, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            if editing {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal")
                    Text(titles[part, default: "组件"]).font(.caption.weight(.semibold))
                    Spacer(minLength: 4)
                    if selected == part { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.sea) }
                }
                .padding(.horizontal, 12).frame(minHeight: 44)
                .contentShape(Rectangle())
                .background(Color.sea.opacity(selected == part ? 0.15 : 0.07))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("拖动可改变位置，也可使用下方的移动按钮")
                .accessibilityIdentifier("layout-select-\(part.rawValue)")
                .onTapGesture { selected = part }
                .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .onChanged { update in
                        dragging = part
                        selected = part
                        dy = min(57, max(-57, update.translation.height))
                    }
                    .onEnded { end in
                        move(part, SLPageLayout.destination(translation: Double(end.translation.height),
                                                           predicted: Double(end.predictedEndTranslation.height)))
                    })
                .accessibilityAction { selected = part }
                .accessibilityAction(named: Text("向上移动")) { move(part, -1) }
                .accessibilityAction(named: Text("向下移动")) { move(part, 1) }
            }
            region(part)
                .environmentObject(editGate)
                .disabled(editing)
                .allowsHitTesting(!editing)
                .accessibilityHidden(editing)
        }
        .frame(width: width)
        .overlay {
            if editing {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.sea.opacity(selected == part ? 0.45 : 0.12),
                              style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .allowsHitTesting(false)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let problem = layouts.storageProblem {
                Text(problem).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("layout-storage-error")
            }
            HStack {
                Button("取消", action: discard).frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("page-layout-cancel")
                Spacer(minLength: 4)
                Text("只编排此页").font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 4)
                Button("完成") {
                    if let draft, layouts.commit(draft, key: key, parts: order) { discard() }
                }.fontWeight(.semibold).frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("page-layout-save")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    Label(titles[selected, default: "组件"], systemImage: "square.dashed")
                        .font(.caption.weight(.semibold))
                    Button { move(selected, -1) } label: { Image(systemName: "arrow.up").frame(width: 44, height: 44) }
                        .accessibilityLabel("向上移动").accessibilityIdentifier("layout-move-up")
                    Button { move(selected, 1) } label: { Image(systemName: "arrow.down").frame(width: 44, height: 44) }
                        .accessibilityLabel("向下移动").accessibilityIdentifier("layout-move-down")
                    Menu {
                        ForEach(SLRegionSize.allCases, id: \.self) { size in
                            Button(size.title) {
                                changeDraft { $0.resize(selected, size) }
                            }.accessibilityIdentifier("layout-size-\(size.rawValue)")
                        }
                        Divider()
                        ForEach(SLRegionSide.allCases, id: \.self) { side in
                            Button(side.title) { changeDraft { $0.align(selected, side) } }
                        }
                    } label: {
                        Label("尺寸", systemImage: "arrow.up.left.and.arrow.down.right").padding(.horizontal, 8)
                            .frame(minHeight: 44)
                    }.accessibilityIdentifier("layout-size")
                    Button("撤销上一步") { undo() }.frame(minHeight: 44)
                        .disabled(undoDraft == nil).accessibilityIdentifier("layout-undo")
                    Button("复原") { confirmRestore = true }.frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("layout-reset")
                }.padding(.horizontal, 2)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 15).padding(.top, 3).padding(.bottom, 6)
        .background(Color.paper)
        .overlay(alignment: .top) { Rectangle().fill(.primary.opacity(0.09)).frame(height: 1).allowsHitTesting(false) }
    }

    private func move(_ region: SLRegion, _ amount: Int) {
        withAnimation(SLMotion.settle(reduced: reduced)) {
            dragging = nil
            dy = 0
        }
        if amount != 0 {
            changeDraft { $0.move(region, by: amount) }
        }
    }

    private func changeDraft(_ apply: (inout SLPageLayout) -> Void) {
        guard let before = draft else { return }
        var next = before
        apply(&next)
        guard next != before else { return }
        withAnimation(SLMotion.settle(reduced: reduced)) {
            undoDraft = before
            draft = next
            feedback &+= 1
        }
    }

    private func undo() {
        guard let restore = undoDraft else { return }
        withAnimation(SLMotion.settle(reduced: reduced)) {
            draft = restore
            undoDraft = nil
            feedback &+= 1
        }
    }

    private func begin() {
        guard draft == nil else { return }
        selected = order.contains(.main) ? .main : (order.first ?? .context)
        undoDraft = nil
        composing = true
        editGate.setEditing(true)
        // Resign the current editor's keyboard before showing the layout desk.
        // Text already entered stays in its original draft; no Save is dispatched.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        withAnimation(SLMotion.selection(reduced: reduced)) { draft = layouts.layout(key, order) }
    }
    private func discard() {
        withAnimation(SLMotion.selection(reduced: reduced)) { draft = nil; undoDraft = nil; dragging = nil; dy = 0 }
        editGate.setEditing(false)
        composing = false
    }
}

struct SLRouteStrip: View {
    var label: String
    var icon: String
    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(Color.sea).accessibilityHidden(true)
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }.padding(.horizontal, 20).frame(minHeight: 42)
    }
}

struct SLBoardLink: View {
    var title: String
    var to: String
    var icon: String
    var body: some View {
        NavigationLink(value: to) {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 15).frame(minHeight: 44)
                .slGlass(Capsule(), interactive: true)
        }.buttonStyle(SoftPress())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 17).padding(.vertical, 5)
    }
}


/// Detail/editor variant uses the same store and never changes how a note,
/// answer or report is loaded/saved. Each real record can keep its own layout.
@MainActor
struct SLDetailLayout<DetailContent: View>: View {
    let key: String
    let description: String
    let icon: String
    let detail: () -> DetailContent
    @Binding private var composing: Bool
    @EnvironmentObject private var layouts: SLPageLayouts

    init(key: String, description: String, icon: String, composing: Binding<Bool> = .constant(false),
         @ViewBuilder detail: @escaping () -> DetailContent) {
        self.key = key
        self.description = description
        self.icon = icon
        self._composing = composing
        self.detail = detail
    }

    var body: some View {
        SLComposedPage(key: key, titles: [.context: "说明", .main: "本页内容", .actions: "页面操作"], composing: $composing) { region in
            switch region {
            case .context: SLRouteStrip(label: description, icon: icon)
            case .main: detail()
            case .actions:
                Button { layouts.requestedEditor = key } label: {
                    Label("编排此页", systemImage: "rectangle.3.group")
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44)
                        .slGlass(Capsule(), interactive: true)
                }.buttonStyle(SoftPress())
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 17).padding(.vertical, 5)
            }
        }
    }
}
