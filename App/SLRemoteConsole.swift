import SwiftUI
import UIKit

struct SLRemoteConsole: View {
    @ObservedObject var viewer: SLPrivateRemoteViewerModel
    let large: Bool
    let fullscreen: Bool
    let covered: Bool
    @Binding var controlEnabled: Bool
    @Binding var draft: String
    let runOnDesktop: () -> Void
    let toggleFullscreen: () -> Void

    private enum Tool { case rightClick, wheel, keyboard, zoom }
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityShowButtonShapes) private var shapes
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scene
    @State private var tool: Tool?
    @State private var regular: SLRemotePreviewViewport?
    @State private var viewport = SLRemotePreviewViewport()
    @State private var beforeTyping: (view: SLRemotePreviewViewport, size: CGSize)?
    @State private var lastTap: CGPoint?
    @State private var confirmDesktop = false
    @GestureState private var moving: SLRemotePreviewViewport?
    @State private var wheelDistance: CGFloat = 0
    @State private var source = CGSize.zero
    @State private var aperture = CGSize.zero
    @State private var mark: CGPoint?
    @State private var click = 0
    @StateObject private var input = SLRemoteDraft.Focus()

    var body: some View {
        // Keep the inline viewport alive without a second renderer or hidden input targets.
        if covered, let image = viewer.image {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
                .accessibilityHidden(true).allowsHitTesting(false)
        } else {
            liveConsole
        }
    }

    private var liveConsole: some View {
        GeometryReader { bounds in
            VStack(spacing: fullscreen ? 2 : 6) {
                canvas
                    .frame(maxHeight: large || fullscreen || tool == .keyboard ? .infinity : bounds.size.height * 0.76)
                    .frame(maxHeight: .infinity)
                if tool == .keyboard {
                    keyboard
                } else {
                    accessory
                    dock
                }
            }
            .buttonStyle(SoftPress())
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: large) { _, expanded in
            if expanded {
                regular = viewport
                let fit = SLRemotePreviewViewport().frame(in: aperture, source: source)
                scale(to: max(viewport.zoom, min(2.2, aperture.height / max(fit.height, 1))))
            } else {
                viewport = regular ?? SLRemotePreviewViewport()
                regular = nil
            }
        }
        .onChange(of: scene) { _, phase in
            if phase != .active {
                wheelDistance = 0
                if tool == .rightClick { tool = nil }
            } else if tool == .keyboard {
                viewer.checkEditor()
            }
        }
        .onChange(of: viewer.hasFrame) { _, ready in
            if fullscreen && !ready { toggleFullscreen() }
        }
    }

    private var dock: some View {
        HStack(spacing: 2) {
            action(controlEnabled ? "操控" : "仅查看", controlEnabled ? "hand.tap" : "eye",
                   "control-toggle", selected: controlEnabled) {
                tool = nil
                withAnimation(SLMotion.press(reduced: reduced)) { controlEnabled.toggle() }
            }
            if controlEnabled {
                action("右键", "computermouse", "right", selected: tool == .rightClick) { toggle(.rightClick) }
                action("滚轮", "arrow.up.arrow.down", "wheel", selected: tool == .wheel) { toggle(.wheel) }
                action("键盘", "keyboard", "keyboard", selected: false) {
                    beforeTyping = (viewport, aperture)
                    tool = .keyboard
                }
            }
            action(percent, "magnifyingglass", "zoom", selected: tool == .zoom) { toggle(.zoom) }
            action(fullscreen ? "退出" : "横屏",
                   fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                   fullscreen ? "exit-fullscreen" : "landscape", selected: false) {
                tool = nil
                toggleFullscreen()
            }
        }
        .frame(maxWidth: 510)
        .padding(4)
        .background(.primary.opacity(fullscreen ? 0.12 : 0.045), in: RoundedRectangle(cornerRadius: 19))
        .padding(.horizontal, fullscreen ? 8 : 0)
    }

    private func action(_ name: String, _ icon: String, _ id: String, selected: Bool,
                        perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium))
                if !fullscreen && !typeSize.isAccessibilitySize {
                    Text(name).font(.caption2.weight(.medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: fullscreen ? 44 : 56)
            .foregroundStyle(selected ? Color.paper : Color.primary)
            .background(selected ? Color.primary : Color.clear, in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                if shapes && !selected {
                    RoundedRectangle(cornerRadius: 15).strokeBorder(.secondary.opacity(0.65))
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityLabel(id == "zoom" ? "缩放，\(name)" : name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("sl-private-view-" + id)
    }

    private var percent: String { "\(Int(((moving ?? viewport).zoom * 100).rounded()))%" }

    private func toggle(_ next: Tool) {
        wheelDistance = 0
        withAnimation(SLMotion.press(reduced: reduced)) { tool = tool == next ? nil : next }
    }

    @ViewBuilder private var accessory: some View {
        switch tool {
        case .zoom:
            HStack(spacing: 4) {
                Button { withAnimation(SLMotion.selection(reduced: reduced)) { scale(to: viewport.zoom / 1.3) } } label: {
                    Image(systemName: "minus").frame(width: 44, height: 44)
                }.accessibilityLabel("缩小画面").disabled(viewport.zoom <= SLRemotePreviewViewport.minimum)
                Slider(value: Binding(get: { viewport.zoom }, set: { scale(to: $0) }),
                       in: SLRemotePreviewViewport.minimum...SLRemotePreviewViewport.maximum)
                    .tint(.primary)
                    .accessibilityLabel("缩放进度").accessibilityValue(percent)
                    .accessibilityIdentifier("sl-private-view-slider")
                Button { withAnimation(SLMotion.selection(reduced: reduced)) { scale(to: viewport.zoom * 1.3) } } label: {
                    Image(systemName: "plus").frame(width: 44, height: 44)
                }.accessibilityLabel("放大画面").disabled(viewport.zoom >= SLRemotePreviewViewport.maximum)
                    .accessibilityIdentifier("sl-private-view-plus")
                Button("适屏") {
                    withAnimation(SLMotion.selection(reduced: reduced)) { viewport = SLRemotePreviewViewport() }
                }
                    .frame(minWidth: 48, minHeight: 44)
                    .accessibilityIdentifier("sl-private-view-fit")
            }.font(.subheadline.weight(.semibold)).frame(maxWidth: 500)
        case .rightClick:
            Text("轻点目标执行一次右键，再点右键可取消")
                .font(.footnote).foregroundStyle(.secondary)
        case .wheel:
            HStack {
                Button { viewer.sendWheel(3) } label: {
                    Image(systemName: "arrow.up").frame(width: 48, height: 44)
                }.accessibilityLabel("向上滚动")
                Text("上下滑动画面滚动").font(.footnote).foregroundStyle(.secondary)
                Button { viewer.sendWheel(-3) } label: {
                    Image(systemName: "arrow.down").frame(width: 48, height: 44)
                }.accessibilityLabel("向下滚动")
            }
        default:
            if !fullscreen && !large {
                Text(controlEnabled ? "轻点或双击操控，双指缩放" : "仅查看 · 双指缩放，放大后拖动画面")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var keyboard: some View {
        VStack(spacing: 2) {
            HStack(spacing: 2) {
                SLRemoteDraft(draft: $draft, focus: input)
                    .frame(minWidth: 68, maxWidth: .infinity)
                    .frame(height: 44)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 15))
                    .onAppear {
                        input.composing = false
                        viewer.checkEditor()
                    }
                if viewer.target != nil {
                    shortcut("填入", nil, "fill") { editWindow(submit: false) }
                        .disabled(!canEdit || viewer.filledText == draft)
                    shortcut("提交 ↵", nil, "submit") { editWindow(submit: true) }
                        .disabled(!canEdit || viewer.filledText != draft)
                    Menu {
                        Button("复制") { viewer.sendKey("Ctrl+C") }
                        Button("粘贴") { viewer.sendKey("Ctrl+V") }
                        Button("Win+R") { confirmDesktop = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel("电脑快捷键")
                } else {
                    shortcut("复制", "doc.on.doc", "copy") { viewer.sendKey("Ctrl+C") }
                    shortcut("粘贴", "doc.on.clipboard", "paste") { viewer.sendKey("Ctrl+V") }
                    shortcut("Win+R", nil, "run") { viewer.sendKey("Win+R") }
                }
                shortcut("收起键盘", "keyboard.chevron.compact.down", "hide-keyboard") {
                    input.view?.resignFirstResponder()
                    if let beforeTyping { viewport = beforeTyping.view }
                    beforeTyping = nil
                    tool = nil
                }
            }
            .alert("切到主屏幕并打开「运行」？", isPresented: $confirmDesktop) {
                Button("取消", role: .cancel) { input.view?.becomeFirstResponder() }
                Button("查看主屏幕并打开", action: runOnDesktop)
            } message: {
                Text("Win+R 会打开独立窗口。切换后将显示整个电脑桌面。")
            }
            Text(inputHint).font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("sl-private-view-input-status")
        }.padding(.horizontal, fullscreen ? 8 : 0)
    }

    private func shortcut(_ name: String, _ icon: String?, _ id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Group {
                if let icon { Image(systemName: icon).font(.system(size: 17, weight: .medium)) }
                else { Text(name).font(.system(size: 14, weight: .semibold)) }
            }
            .frame(width: icon == nil ? 56 : 44, height: 44)
            .background(.primary.opacity(shapes ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 13))
            .contentShape(Rectangle())
        }
        .accessibilityLabel(name)
        .accessibilityIdentifier("sl-private-view-" + id)
    }

    private var inputHint: String {
        if input.composing { return "请先选定输入法候选字" }
        if viewer.uncertainInput { return "上次结果未知，草稿已保留，请先核对电脑" }
        if draft.unicodeScalars.count > 512 { return "最多填入 512 个字符，请分段输入" }
        if viewer.target == nil { return "主屏幕仅保留草稿，请选择单个窗口再填入" }
        if let filled = viewer.filledText, draft != filled { return "草稿已改动。再次填入会在电脑光标处插入" }
        return viewer.inputHint
    }

    private var canEdit: Bool {
        controlEnabled && scene == .active && !input.composing && !draft.isEmpty &&
            draft.unicodeScalars.count <= 512 && !viewer.editor.isEmpty
    }

    private func editWindow(submit: Bool) {
        guard canEdit, let view = input.view, view.isFirstResponder,
              view.markedTextRange == nil, view.text == draft else { return }
        viewer.editWindow(draft, submit: submit)
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let area = proxy.size
            let shape = RoundedRectangle(cornerRadius: fullscreen || large ? 0 : 9, style: .continuous)
            let frame = (moving ?? viewport).frame(in: area, source: source)
            ZStack(alignment: .topLeading) {
                Color.clear
                if !fullscreen && !large {
                    shape.fill(.black.opacity(0.12))
                        .frame(width: min(area.width, frame.width), height: min(area.height, frame.height))
                        .position(x: area.width / 2, y: area.height / 2)
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
                }
                SLRemotePixels(frames: viewer.frames, viewport: moving ?? viewport, area: area,
                               shape: shape, source: $source)
                if let mark {
                    Circle().stroke(.white, lineWidth: 2)
                        .background(.black.opacity(0.3), in: Circle())
                        .frame(width: 26, height: 26).position(mark)
                }
            }
            .frame(width: area.width, height: area.height)
            .clipped()
            .contentShape(shape)
            .gesture(movement(in: area).exclusively(before: taps(in: area)))
            .sensoryFeedback(.impact(weight: .light), trigger: click)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(controlEnabled ? "电脑画面，可轻点操控" : "电脑画面，仅查看")
            .accessibilityValue(percent)
            .accessibilityIdentifier("sl-private-view-image")
            .accessibilityActions {
                if viewport.zoom > 1 {
                    Button("向左查看") { pan(0.3, 0) }
                    Button("向右查看") { pan(-0.3, 0) }
                    Button("向上查看") { pan(0, 0.3) }
                    Button("向下查看") { pan(0, -0.3) }
                }
            }
            .onChange(of: area, initial: true) { _, size in
                aperture = size
                if let beforeTyping {
                    viewport = beforeTyping.view.forKeyboard(from: beforeTyping.size, to: size,
                                                             source: source, focus: lastTap)
                }
            }
        }
    }

    private func scale(to zoom: CGFloat) {
        viewport = viewport.scaled(to: zoom, at: CGPoint(x: aperture.width / 2, y: aperture.height / 2),
                                   in: aperture, source: source)
    }

    private func pan(_ x: CGFloat, _ y: CGFloat) {
        viewport = viewport.panned(by: CGSize(width: x * aperture.width, height: y * aperture.height),
                                   in: aperture, source: source)
    }

    private func taps(in area: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2).exclusively(before: SpatialTapGesture())
            .onEnded { value in
                guard controlEnabled, tool != .wheel else { return }
                let point: CGPoint
                let double: Bool
                switch value {
                case .first(let tap): point = tap.location; double = true
                case .second(let tap): point = tap.location; double = false
                }
                guard let target = viewport.remotePoint(point, in: area, source: source) else { return }
                lastTap = target
                let x = Double(target.x), y = Double(target.y)
                if tool == .rightClick {
                    tool = nil
                    viewer.sendRightClick(x: x, y: y)
                } else if double {
                    viewer.sendDoubleTap(x: x, y: y)
                } else {
                    viewer.sendTap(x: x, y: y)
                }
                mark = point
                click += 1
                let current = click
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    if click == current { mark = nil }
                }
            }
    }

    private func movement(in area: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.015).simultaneously(with: DragGesture(minimumDistance: 8))
            .updating($moving) { value, interim, transaction in
                transaction.animation = nil
                interim = relative(value, area)
            }
            .onChanged { value in
                guard controlEnabled, tool == .wheel, value.first == nil, let drag = value.second,
                      abs(drag.translation.height) > abs(drag.translation.width),
                      viewport.remotePoint(drag.startLocation, in: area, source: source) != nil else { return }
                let steps = Int((drag.translation.height - wheelDistance) / 24)
                if steps != 0 {
                    wheelDistance += CGFloat(steps) * 24
                    viewer.sendWheel(steps)
                }
            }
            .onEnded { value in
                wheelDistance = 0
                lastTap = nil
                viewport = relative(value, area)
            }
    }

    private func relative(_ value: SimultaneousGesture<MagnifyGesture, DragGesture>.Value,
                          _ area: CGSize) -> SLRemotePreviewViewport {
        if let pinch = value.first {
            let point = CGPoint(x: pinch.startAnchor.x * area.width, y: pinch.startAnchor.y * area.height)
            return viewport.scaled(to: viewport.zoom * pinch.magnification, at: point, in: area, source: source)
        }
        if tool != .wheel, let drag = value.second, viewport.zoom > 1 {
            return viewport.panned(by: drag.translation, in: area, source: source)
        }
        return viewport
    }
}

/// Return edits the local draft. Only the two explicit actions can reach the PC.
private struct SLRemoteDraft: UIViewRepresentable {
    @Binding var draft: String
    let focus: Focus

    @MainActor final class Focus: NSObject, ObservableObject, UITextViewDelegate {
        weak var view: UITextView?
        @Published var composing = false
        var draft: Binding<String>?

        func textViewDidChange(_ textView: UITextView) {
            guard textView === view else { return }
            composing = textView.markedTextRange != nil
            if !composing { draft?.wrappedValue = textView.text }
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            if textView === view && (composing || textView.markedTextRange != nil) {
                textViewDidChange(textView)
            }
        }
    }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.text = draft
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.backgroundColor = .clear
        view.textContainerInset = UIEdgeInsets(top: 10, left: 5, bottom: 8, right: 5)
        view.autocapitalizationType = .none
        view.autocorrectionType = .no
        view.accessibilityIdentifier = "sl-private-view-input"
        view.accessibilityLabel = "手机草稿，回车换行"
        focus.view = view
        focus.draft = $draft
        view.delegate = focus
        DispatchQueue.main.async { [weak view] in
            guard let view else { return }
            view.becomeFirstResponder()
            view.selectedRange = NSRange(location: view.text.utf16.count, length: 0)
        }
        return view
    }

    func updateUIView(_ uiView: UITextView, context: Context) {}
}

/// Frame changes should never recompute the keyboard, controls or navigation.
private struct SLRemotePixels: View {
    @ObservedObject var frames: SLPrivateRemoteFrames
    let viewport: SLRemotePreviewViewport
    let area: CGSize
    let shape: RoundedRectangle
    @Binding var source: CGSize

    var body: some View {
        if let image = frames.image {
            let size = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
            let frame = viewport.frame(in: area, source: size)
            Image(decorative: image, scale: 1)
                .resizable()
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .mask {
                    shape.frame(width: min(area.width, frame.width), height: min(area.height, frame.height))
                }
                .onChange(of: size, initial: true) { _, next in source = next }
        }
    }
}
