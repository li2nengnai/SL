import SwiftUI
import PhotosUI

struct PinFace: View {
    let item: Tool
    let size: Int
    @State private var photo: UIImage?
    var body: some View {
        let corner: CGFloat = size == 2 ? 26 : 25
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return Group {
            if item.kind == .photo, let photo {
                GeometryReader { box in
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: box.size.width, height: box.size.height).clipped()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .secondarySystemBackground))
                .clipShape(shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08)))
            } else {
                Group {
                    if size == 0 {
                        Image(systemName: item.icon).font(.title3)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 9) {
                                Image(systemName: item.icon).font(.system(size: 17,weight: .medium))
                                if size == 2 || item.kind != .clock {
                                    Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                }
                                if size == 1 {
                                    if item.kind == .space || item.kind == .link { Spacer(minLength: 0); Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.secondary) }
                                    if [.clock,.counter,.countdown].contains(item.kind) { detail }
                                }
                            }
                            if size == 2 { detail }
                        }
                        .minimumScaleFactor(0.75).padding(.horizontal, 16)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == 0 ? .center : .leading)
                .shadow(color: .black.opacity(0.4), radius: 2.5, y: 1)
                .slGlass(in: shape, style: .clear, interactive: true)
            }
        }
        .task(id: item.date) {
            if item.kind == .photo { photo = UIImage(contentsOfFile: Desk.photo(item.id).path) }
        }
    }

    @ViewBuilder private var detail: some View {
        switch item.kind {
        case .clock:
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(ctx.date, format: .dateTime.hour().minute().second())
                    .monospacedDigit().lineLimit(1).font(size == 2 ? .largeTitle : .subheadline)
            }
        case .countdown:
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                let cal = Calendar.current
                let days = cal.dateComponents([.day], from: cal.startOfDay(for: ctx.date), to: cal.startOfDay(for: item.date)).day ?? 0
                Text(days == 0 ? "今天" : (days > 0 ? "还有 " : "已过 ") + "\(abs(days)) 天")
                    .font(size == 2 ? .title.bold() : .caption).lineLimit(1).monospacedDigit()
            }
        case .counter: Text(item.value).font(size == 2 ? .title.bold() : .body.bold()).contentTransition(.numericText())
        case .memo, .link, .shortcut: Text(item.value).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
        default: Image(systemName: item.icon).font(.largeTitle.weight(.light)).foregroundStyle(.secondary)
        }
    }
}

struct ToolEditor: View {
    @EnvironmentObject private var desk: Desk
    @Environment(\.dismiss) private var dismiss
    @State var item: Tool
    let pinNew: Bool
    var onPinNew: ((Tool) -> Void)? = nil
    var didSave: ((Tool) -> Void)? = nil
    @State private var selection: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var confirmDelete = false
    @FocusState private var focus: Bool
    private var saved: Bool { desk.data.items.contains { $0.id == item.id } }
    private var valid: Bool {
        if item.kind == .memo { return !item.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch item.kind {
        case .link: return item.url != nil
        case .shortcut: return !item.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .photo: return image != nil || saved
        default: return true
        }
    }

    var body: some View {
        Group {
            if item.kind == .memo {
                VStack(spacing: 12) {
                    TextField("标题（可选）", text: $item.name).font(.title2.bold()).padding(.horizontal, 4)
                    TextEditor(text: $item.value).font(.body).lineSpacing(6).focused($focus)
                        .accessibilityIdentifier("note-editor")
                        .overlay(alignment: .topLeading) {
                            if item.value.isEmpty {
                                Text("想法、项目进展，或下一条指令…").foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5).allowsHitTesting(false)
                            }
                        }
                    HStack {
                        ShareLink(item: item.value) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                        Spacer()
                        Text("\(item.value.count) 字").font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        if saved { deleteButton }
                        else { Button("清空") { item.value = "" }.disabled(item.value.isEmpty) }
                    }
                }.padding(.horizontal, 20)
            } else {
                Form {
                    Group {
                        Section("名称") {
                            TextField("在桌面上显示的名字", text: $item.name)
                        }
                        switch item.kind {
                        case .link:
                            Section("网址") {
                                TextField("https://", text: $item.value).keyboardType(.URL)
                                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                            }
                        case .shortcut:
                            Section {
                                TextField("快捷指令的完整名称", text: $item.value)
                            } footer: { Text("轻点入口后，在「快捷指令」中运行你已有的同名指令。") }
                        case .counter:
                            Section {
                                Stepper("当前计数  " + item.value, onIncrement: { item.value = String((Int(item.value) ?? 0) + 1) },
                                        onDecrement: { item.value = String((Int(item.value) ?? 0) - 1) })
                                Button("归零") { item.value = "0" }
                            } footer: { Text("每次轻点桌面上的计数器，数值加一。") }
                        case .countdown:
                            DatePicker("目标日", selection: $item.date, displayedComponents: [.date])
                        case .photo:
                            PhotosPicker(selection: $selection, matching: .images) { Label("选择照片", systemImage: "photo") }
                            if let preview = image ?? UIImage(contentsOfFile: Desk.photo(item.id).path) {
                                Image(uiImage: preview).resizable().scaledToFit()
                            }
                        default: EmptyView()
                        }
                        if saved { deleteButton }
                    }
                    .listRowBackground(
                        Color.clear.slGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), style: .sheetCard)
                    )
                }
            }
        }
        .navigationTitle(item.kind == .memo ? "随手记" : "编辑工具")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: save).disabled(!valid).accessibilityIdentifier("save-tool")
            }
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
        }
        .interactiveDismissDisabled(valid && item.kind == .memo)
        .onAppear { focus = item.kind == .memo && item.value.isEmpty }
        .task(id: selection) {
            guard let selection else { return }
            guard let bytes = try? await selection.loadTransferable(type: Data.self),
                  let full = UIImage(data: bytes),
                  let small = await full.byPreparingThumbnail(ofSize: CGSize(width: 1200, height: 1200)) else { failed = true; return }
            image = small
        }
        .alert("无法存储照片，请重新选择。", isPresented: $failed) { Button("好") {} }
        .confirmationDialog("从所有空间删除这个项目？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                desk.data.remove(item.id)
                if item.kind == .photo { try? FileManager.default.removeItem(at: Desk.photo(item.id)) }
                dismiss()
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) { confirmDelete = true } label: {
            Label("删除", systemImage: "trash").frame(minHeight: 44)
        }
    }

    private func save() {
        if item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            item.name = String(item.value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(18))
        }
        if let image {
            do {
                guard let jpeg = image.jpegData(compressionQuality: 0.9) else { failed = true; return }
                try jpeg.write(to: Desk.photo(item.id), options: .atomic)
                item.date = .now
            } catch { failed = true; return }
        }
        let isNew = !saved
        desk.data.save(item)
        if item.kind == .memo { desk.data.touch(item.id) }
        dismiss()
        if pinNew && isNew {
            if let onPinNew { onPinNew(item) }
            else { desk.addPin(item) }
        }
        didSave?(item)
    }
}

enum SLGraphCurve: Int, CaseIterable, Identifiable {
    case halfSquare = 0
    case square = 1
    case sine = 2

    var id: Int { rawValue }

    var formulaLabel: String {
        switch self {
        case .halfSquare: return "y = x² / 2"
        case .square: return "y = x²"
        case .sine: return "y = sin x"
        }
    }

    var derivativeLabel: String {
        switch self {
        case .halfSquare: return "y' = x"
        case .square: return "y' = 2x"
        case .sine: return "y' = cos x"
        }
    }

    func value(_ x: Double) -> Double {
        switch self {
        case .halfSquare: return x * x / 2.0
        case .square: return x * x
        case .sine: return sin(x)
        }
    }

    func derivative(_ x: Double) -> Double {
        switch self {
        case .halfSquare: return x
        case .square: return 2.0 * x
        case .sine: return cos(x)
        }
    }
}

struct GraphLab: View {
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @AppStorage("SL.slope") private var point = 0.7
    @AppStorage("SL.wave") private var wave = false
    @AppStorage("SL.graphCurve") private var storedCurve = -1

    private var activeCurve: SLGraphCurve {
        if storedCurve >= 0, let parsed = SLGraphCurve(rawValue: storedCurve) {
            return parsed
        }
        return wave ? .sine : .halfSquare
    }

    private var curveBinding: Binding<SLGraphCurve> {
        Binding(
            get: { activeCurve },
            set: { next in
                storedCurve = next.rawValue
                wave = (next == .sine)
            }
        )
    }

    private var yValue: Double { activeCurve.value(point) }
    private var slope: Double { activeCurve.derivative(point) }
    private var accent: Color { SLStudyPalette.math1 }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    SLMathGlyph(size: 38, tint: accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(activeCurve.formulaLabel)
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(SLStudyPalette.ink(for: scheme))
                        Text("导函数 \(activeCurve.derivativeLabel)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                    }
                    Spacer()
                }

                Picker("函数", selection: curveBinding) {
                    ForEach(SLGraphCurve.allCases) { curve in
                        Text(curve.formulaLabel).tag(curve)
                    }
                }
                .pickerStyle(.segmented)

                SLStudyCard(cornerRadius: 24, padding: 14) {
                    Canvas { context, size in
                        let unit = min(size.width / 6.0, size.height / 5.4)
                        func p(_ x: Double, _ y: Double) -> CGPoint {
                            CGPoint(x: size.width * 0.5 + x * unit, y: size.height * 0.64 - y * unit)
                        }
                        var grid = Path()
                        for i in -5...5 {
                            let n = Double(i)
                            grid.move(to: p(n, -5)); grid.addLine(to: p(n, 5))
                            grid.move(to: p(-5, n)); grid.addLine(to: p(5, n))
                        }
                        context.stroke(
                            grid,
                            with: .color(SLStudyPalette.secondaryInk(for: scheme).opacity(0.18)),
                            lineWidth: 0.65
                        )

                        var axes = Path()
                        axes.move(to: p(-5, 0)); axes.addLine(to: p(5, 0))
                        axes.move(to: p(0, -5)); axes.addLine(to: p(0, 5))
                        context.stroke(
                            axes,
                            with: .color(SLStudyPalette.secondaryInk(for: scheme).opacity(0.45)),
                            lineWidth: 1.0
                        )

                        var curvePath = Path()
                        curvePath.move(to: p(-3, activeCurve.value(-3)))
                        for i in -299...300 {
                            let x = Double(i) / 100.0
                            curvePath.addLine(to: p(x, activeCurve.value(x)))
                        }
                        context.stroke(
                            curvePath,
                            with: .color(SLStudyPalette.ink(for: scheme)),
                            lineWidth: 2.3
                        )

                        let y = yValue
                        var tangent = Path()
                        tangent.move(to: p(-3, y + (-3 - point) * slope))
                        tangent.addLine(to: p(3, y + (3 - point) * slope))
                        context.stroke(tangent, with: .color(accent), lineWidth: 2.0)

                        let dot = p(point, y)
                        context.fill(
                            Path(ellipseIn: CGRect(x: dot.x - 6, y: dot.y - 6, width: 12, height: 12)),
                            with: .color(accent)
                        )
                        context.stroke(
                            Path(ellipseIn: CGRect(x: dot.x - 6, y: dot.y - 6, width: 12, height: 12)),
                            with: .color(SLStudyPalette.primaryText(for: scheme)),
                            lineWidth: 1.5
                        )
                    }
                    .frame(height: 270)
                    .clipped()
                    .accessibilityIdentifier("graph-canvas")
                }

                SLStudyCard(cornerRadius: 22, padding: 16) {
                    VStack(spacing: 12) {
                        SLStudyInset(cornerRadius: 16, padding: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("切点 (x, y)")
                                        .font(.caption)
                                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                    Text(String(format: "(%.2f, %.2f)", point, yValue))
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(SLStudyPalette.ink(for: scheme))
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("切线斜率 k = \(activeCurve.derivativeLabel)")
                                        .font(.caption)
                                        .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
                                    Text(String(format: "%.2f", slope))
                                        .font(.title3.monospacedDigit().bold())
                                        .foregroundStyle(accent)
                                }
                            }
                        }

                        Slider(value: $point, in: -2.2...2.2)
                            .tint(accent)
                            .accessibilityLabel("移动切点")
                    }
                }
            }
            .padding(20)
        }
        .slStudyBackdrop(.studioPaper)
        .navigationTitle("函数实验室")
        .navigationBarTitleDisplayMode(.inline)
    }

    var body: some View {
        if embedded {
            content
                .accessibilityIdentifier("graph-lab")
        } else {
            NavigationStack {
                content
                    .toolbar {
                        Button("完成") { dismiss() }
                    }
            }
            .accessibilityIdentifier("graph-lab")
        }
    }
}
