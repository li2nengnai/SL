import SwiftUI
import PhotosUI

struct PinFace: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let item: Tool
    let size: Int
    @State private var photo: UIImage?
    @State private var photoMissing = false
    var body: some View {
        Group {
            if item.kind == .photo, let photo {
                GeometryReader { box in
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(width: box.size.width, height: box.size.height).clipped()
                }
            } else if photoMissing {
                Label("照片不可用", systemImage: "exclamationmark.triangle")
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 12)
            } else if size == 0 {
                Image(systemName: item.icon).font(.title3)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 9) {
                        Image(systemName: item.icon).font(.system(size: 17,weight: .medium))
                        if size == 2 || item.kind != .clock {
                            Text(item.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        }
                        if size == 1 {
                            if !textSize.isAccessibilitySize && (item.kind == .space || item.kind == .link) {
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            }
                            if [.clock,.counter,.countdown].contains(item.kind) { detail }
                        }
                    }
                    if size == 2 { detail }
                }
                .minimumScaleFactor(0.75).padding(.horizontal, textSize.isAccessibilitySize ? 10 : 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == 0 ? .center : .leading)
        .clipShape(RoundedRectangle(cornerRadius: size == 2 ? 26 : 25, style: .continuous))
        .slGlass(RoundedRectangle(cornerRadius: size == 2 ? 26 : 25, style: .continuous), interactive: item.kind != .photo)
        .task(id: item.date) {
            if item.kind == .photo {
                photo = UIImage(contentsOfFile: Desk.photo(item.id).path)
                photoMissing = photo == nil
            }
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
    var pinArea: CGSize? = nil
    var makePrimary = false
    @State private var noRoom = false
    @State private var selection: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var failed = false
    @State private var confirmDelete = false
    @State private var confirmDiscard = false
    @State private var clearedNote = ""
    @FocusState private var focus: Bool
    @State private var composing = false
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
        SLDetailLayout(key: "detail.tool-editor." + item.kind.rawValue, description: "保存前只有你能看见编辑内容。", icon: item.icon, composing: $composing) {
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
                        else if item.value.isEmpty && !clearedNote.isEmpty {
                            Button("撤销清空") { item.value = clearedNote; clearedNote = "" }
                        } else {
                            Button("清空") { clearedNote = item.value; item.value = "" }.disabled(item.value.isEmpty)
                        }
                    }
                }.padding(.horizontal, 20)
            } else {
                Form {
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
            }
        }
        }
        .navigationTitle(item.kind == .memo ? "随手记" : "编辑工具")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if composing {
                    Text("编排中").foregroundStyle(.secondary)
                } else {
                    Button("保存", action: save).disabled(!valid).accessibilityIdentifier("save-tool")
                }
            }
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") {
                    let original = desk.data.items.first { $0.id == item.id }
                    if item.kind == .memo && (item.value != (original?.value ?? "") ||
                        item.name != (original?.name ?? "") || !clearedNote.isEmpty) {
                        confirmDiscard = true
                    } else { dismiss() }
                }
            }
        }
        .interactiveDismissDisabled(item.kind == .memo && (saved || !item.value.isEmpty || !item.name.isEmpty || !clearedNote.isEmpty))
        .confirmationDialog("放弃未保存的随手记修改？", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("放弃修改", role: .destructive) { dismiss() }
            Button("继续编辑", role: .cancel) {}
        }
        .onAppear { focus = item.kind == .memo && item.value.isEmpty }
        .onChange(of: composing) { _, editing in if editing { focus = false } }
        .task(id: selection) {
            guard let selection else { return }
            guard let bytes = try? await selection.loadTransferable(type: Data.self),
                  let full = UIImage(data: bytes),
                  let small = await full.byPreparingThumbnail(ofSize: CGSize(width: 1200, height: 1200)) else { failed = true; return }
            image = small
        }
        .alert("无法存储照片，请重新选择。", isPresented: $failed) { Button("好") {} }
        .alert("已存到资料库", isPresented: $noRoom) {
            Button("知道了") { dismiss() }
        } message: { Text("桌面空间不足。腾出位置后，可从资料库再添加。") }
        .confirmationDialog("从所有空间删除这个项目？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                guard !composing else { return }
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
        guard !composing, valid else { return }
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
        var updated = desk.data
        updated.save(item)
        let placed = pinArea.map { updated.addPin(item, in: $0) } ?? true
        if makePrimary { updated.active.primary = item.id }
        if item.kind == .memo { updated.touch(item.id) }
        desk.data = updated
        if placed { dismiss() } else { noRoom = true }
    }
}

struct GraphLab: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("SL.slope") private var savedPoint = 0.7
    @GestureState private var movingPoint: Double? = nil
    private var point: Double { movingPoint ?? savedPoint }
    @AppStorage("SL.wave") private var wave = false
    private func value(_ x: Double) -> Double { wave ? sin(x) : x*x/2 }
    private var slope: Double { wave ? cos(point) : point }
    private func coordinate(_ x: CGFloat, width: CGFloat) -> Double {
        min(2.2, max(-2.2, Double(x / max(1, width)) * 6 - 3))
    }
    var body: some View {
        NavigationStack {
            SLDetailLayout(key: "lab.graph", description: "拖动切点，观察斜率。", icon: "waveform.path.ecg") {
            VStack(alignment: .leading, spacing: 24) {
                Picker("函数", selection: $wave) {
                    Text("y = x² / 2").tag(false)
                    Text("y = sin x").tag(true)
                }.pickerStyle(.segmented)
                Canvas { context, size in
                    let unit = size.width/6
                    func p(_ x: Double, _ y: Double) -> CGPoint {
                        CGPoint(x: size.width/2+x*unit, y: size.height*0.61-y*unit)
                    }
                    var lines = Path()
                    for i in -5...5 {
                        let n = Double(i)
                        lines.move(to: p(n,-5)); lines.addLine(to:p(n,5))
                        lines.move(to: p(-5,n)); lines.addLine(to:p(5,n))
                    }
                    context.stroke(lines, with:.color(.secondary.opacity(0.22)), lineWidth: 0.7)
                    var path = Path()
                    path.move(to:p(-3,value(-3)))
                    for i in -299...300 {
                        let x = Double(i)/100
                        path.addLine(to:p(x,value(x)))
                    }
                    context.stroke(path, with:.color(.primary), lineWidth: 2.5)
                    let y = value(point)
                    var line = Path()
                    line.move(to:p(-3,y + (-3-point)*slope))
                    line.addLine(to:p(3,y + (3-point)*slope))
                    context.stroke(line, with:.color(.teal), lineWidth: 2)
                    let dot = p(point,y)
                    context.fill(Path(ellipseIn:CGRect(x:dot.x-6,y:dot.y-6,width:12,height:12)), with:.color(.teal))
                }.clipped().overlay {
                    GeometryReader { plot in
                        Color.clear.contentShape(Rectangle())
                            .gesture(DragGesture(minimumDistance: 0)
                                .updating($movingPoint) { input, value, _ in
                                    value = coordinate(input.location.x, width: plot.size.width)
                                }
                                .onEnded { savedPoint = coordinate($0.location.x, width: plot.size.width) })
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("函数图像")
                .accessibilityHint("用下方滑块移动切点")
                .accessibilityIdentifier("graph-plot")
                let x = Text("x = " + String(format:"%.2f", point))
                let tangent = Text("斜率 " + String(format:"%.2f", slope)).foregroundStyle(Color.sea)
                ViewThatFits(in: .horizontal) {
                    HStack { x.fixedSize(); Spacer(); tangent.fixedSize() }
                    VStack(alignment: .leading, spacing: 4) { x; tangent }
                }
                .font(.title3.monospacedDigit().bold())
                Slider(value: $savedPoint, in: -2.2...2.2).tint(Color.sea).accessibilityLabel("移动切点")
                    .accessibilityValue(String(format: "x %.2f，斜率 %.2f", point, slope))
                    .accessibilityIdentifier("graph-point")
            }.padding(24)
            }.navigationTitle("函数实验室").toolbar {
                Button("完成") { dismiss() }.accessibilityIdentifier("close-graph")
            }
        }
    }
}
