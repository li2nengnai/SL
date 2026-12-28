import SwiftUI

struct RemoteVideoCanvas: View {
    @ObservedObject var client: RemoteClient
    let trackpad: Bool
    @Binding var cursor: CGPoint
    var showCursor: Bool = false
    let toggleControls: () -> Void
    @State private var zoom: CGFloat = 1
    @State private var offset = CGSize.zero

    var body: some View {
        GeometryReader { proxy in
            let viewport = proxy.size
            let source = client.videoSize
            if source.width > 0 && source.height > 0 && viewport.width > 0 && viewport.height > 0 {
                let fit = min(viewport.width / source.width, viewport.height / source.height)
                let width = source.width * fit * zoom
                let height = source.height * fit * zoom
                let padWidth = min(width, viewport.width)
                let padHeight = min(height, viewport.height)
                let pointer = CGPoint(x: width / 2 - offset.width + (cursor.x - 0.5) * padWidth,
                                      y: height / 2 - offset.height + (cursor.y - 0.5) * padHeight)
                ZStack {
                    Group {
                        if let image = client.videoJPEG {
                            Image(uiImage: image).resizable()
                        } else if let decoder = client.videoDecoder {
                            SLVideoView(decoder: decoder)
                        }
                    }
                    .frame(width: width, height: height)
                    .accessibilityLabel("远程电脑画面")
                    .accessibilityIdentifier("remote-video")
                    if trackpad || showCursor {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3).foregroundStyle(.white, .black)
                            .shadow(color: .black.opacity(0.35), radius: 2)
                            .position(pointer)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: width, height: height)
                .position(x: viewport.width / 2 + offset.width, y: viewport.height / 2 + offset.height)

                RemoteCanvasGestures(trackpad: trackpad, zoom: zoom) { scale, anchor, delta in
                    let next = min(5, max(1, zoom * scale))
                    func axis(_ value: CGFloat, _ size: CGFloat, _ view: CGFloat, _ origin: CGFloat, _ pan: CGFloat) -> CGFloat {
                        let limit = max(0, (size * next / zoom - view) / 2)
                        let shifted = value + (origin - view / 2 - value) * (1 - next / zoom) + pan
                        return min(limit, max(-limit, shifted))
                    }
                    offset = CGSize(width: axis(offset.width, width, viewport.width, anchor.x, delta.x),
                                    height: axis(offset.height, height, viewport.height, anchor.y, delta.y))
                    zoom = next
                } move: { delta in
                    cursor.x = min(1, max(0, cursor.x + delta.x / padWidth))
                    cursor.y = min(1, max(0, cursor.y + delta.y / padHeight))
                } pointerEvent: { action, location, wheel in
                    let x = location.x - (viewport.width - width) / 2 - offset.width
                    let y = location.y - (viewport.height - height) / 2 - offset.height
                    guard client.canPoint, x >= 0, x < width, y >= 0, y < height else {
                        if action == "click" { toggleControls() }
                        return
                    }
                    let point = trackpad ? pointer : CGPoint(x: x, y: y)
                    client.sendPointer(action, at: CGPoint(x: point.x / width, y: point.y / height), wheel: wheel)
                }
                .frame(width: viewport.width, height: viewport.height)
                .onChange(of: viewport) { old, new in
                    guard old.width > 0, old.height > 0 else { return }
                    let ratio = fit / min(old.width / source.width, old.height / source.height)
                    let dx = max(0, (width - new.width) / 2)
                    let dy = max(0, (height - new.height) / 2)
                    offset = CGSize(width: min(dx, max(-dx, offset.width * ratio)),
                                    height: min(dy, max(-dy, offset.height * ratio)))
                }
                .overlay(alignment: .topTrailing) {
                    if zoom > 1 {
                        Button {
                            zoom = 1
                            offset = .zero
                        } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.7), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("还原画面大小")
                    }
                }
            } else {
                ProgressView(client.isSilentReconnecting ? "正在恢复远程画面…" : "正在接收远程画面…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: toggleControls)
            }
        }
        .clipped()
    }
}

private struct RemoteCanvasGestures: UIViewRepresentable {
    let trackpad: Bool
    let zoom: CGFloat
    let transform: (CGFloat, CGPoint, CGPoint) -> Void
    let move: (CGPoint) -> Void
    let pointerEvent: (String, CGPoint, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        let target = context.coordinator
        let pinch = UIPinchGestureRecognizer(target: target, action: #selector(Coordinator.pinch))
        let pan = UIPanGestureRecognizer(target: target, action: #selector(Coordinator.pan))
        pinch.delegate = target
        pan.delegate = target
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(pan)
        let tap = UITapGestureRecognizer(target: target, action: #selector(Coordinator.tap))
        let zoomTap = UITapGestureRecognizer(target: target, action: #selector(Coordinator.toggleZoom))
        zoomTap.numberOfTouchesRequired = 2
        let press = UILongPressGestureRecognizer(target: target, action: #selector(Coordinator.rightClick))
        press.minimumPressDuration = 0.45
        tap.require(toFail: press)
        view.addGestureRecognizer(press)
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(zoomTap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.input = self }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var input: RemoteCanvasGestures
        private var panning = false
        private var scrollOrigin = CGPoint.zero
        init(_ input: RemoteCanvasGestures) { self.input = input }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            gestureRecognizer.view === other.view && (other is UIPanGestureRecognizer || other is UIPinchGestureRecognizer)
        }

        @objc func pinch(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.state == .changed else { return }
            input.transform(gesture.scale, gesture.location(in: gesture.view), .zero)
            gesture.scale = 1
        }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .began || gesture.state == .changed else { return }
            if gesture.state == .began {
                panning = !input.trackpad && input.zoom > 1
                scrollOrigin = gesture.location(in: gesture.view)
            }
            if gesture.numberOfTouches > 1 { panning = true }
            let delta = gesture.translation(in: gesture.view)
            if panning {
                input.transform(1, .zero, delta)
            } else if input.trackpad {
                input.move(delta)
            } else {
                // Keep the fractional wheel movement between callbacks.
                let steps = Int(delta.y / 32)
                guard steps != 0 else { return }
                input.pointerEvent("scroll", scrollOrigin, steps * 120)
                gesture.setTranslation(CGPoint(x: 0, y: delta.y - CGFloat(steps * 32)), in: gesture.view)
                return
            }
            gesture.setTranslation(.zero, in: gesture.view)
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            input.pointerEvent("click", gesture.location(in: gesture.view), 0)
        }

        @objc func rightClick(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began {
                input.pointerEvent("right_click", gesture.location(in: gesture.view), 0)
            }
        }

        @objc func toggleZoom(_ gesture: UITapGestureRecognizer) {
            input.transform(input.zoom > 1 ? 1 / input.zoom : 2, gesture.location(in: gesture.view), .zero)
        }
    }
}

struct RemoteVideoBar: View {
    @ObservedObject var client: RemoteClient
    @Binding var trackpad: Bool
    let landscape: Bool
    let onRotate: () -> Void
    let onDraft: () -> Void
    let onHide: () -> Void

    private var status: String {
        if client.isSilentReconnecting { return "重连中" }
        if client.isSelectingWindow { return "切换中" }
        if !client.isViewReady { return "同步中" }
        if client.lockedSlot == "full_screen" && client.isInputReady { return "切窗可控" }
        return client.canPoint ? "可控" : "只读"
    }

    private func tool(_ title: String, _ icon: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(height: 21)
            Text(title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 46)
        .contentShape(Rectangle())
    }

    private var statusBar: some View {
        Button(action: onHide) {
            HStack(spacing: 6) {
                Circle().fill(client.isViewReady ? Color.green : .orange).frame(width: 6, height: 6)
                Text(client.slotDisplayName(client.lockedSlot))
                Text(status)
                if client.videoFPS > 0 && !client.isSelectingWindow {
                    Text("\(client.videoFPS) FPS").monospacedDigit()
                    if let rtt = client.rttMs {
                        Text("\(rtt) ms").monospacedDigit()
                            .foregroundStyle(rtt > 150 ? Color.orange : .white)
                    }
                    Image(systemName: client.activeRouteLabel == "直连" ? "bolt.fill" : "globe")
                        .accessibilityLabel(client.activeRouteLabel)
                }
                Image(systemName: "chevron.down")
            }
            .font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 10).frame(minHeight: 24)
            .background(.white.opacity(0.1), in: Capsule())
        }
        .accessibilityHint("收起控制条")
        .accessibilityIdentifier("remote-video-status")
    }

    private var tools: some View {
        HStack(spacing: 0) {
            Menu {
                Button("全屏", systemImage: "desktopcomputer") { client.selectSlot("full_screen") }
                ForEach(client.slots.filter { !$0.manualOnly }) { slot in
                    Button(slot.inTray ? "\(slot.name) · 后台运行" : slot.name,
                           systemImage: slot.slot == client.lockedSlot ? "checkmark" : "macwindow") {
                        client.selectSlot(slot.slot)
                    }
                    .disabled(!slot.online)
                }
                Button("刷新窗口", systemImage: "arrow.clockwise") { client.requestWindowList() }
                Button("画面手势", systemImage: "hand.tap") {
                    client.notifyUser("长按右键，双指轻点缩放。直点模式上下滑动滚屏，放大后拖动画面。")
                }
            } label: {
                tool("切窗", "rectangle.on.rectangle")
            }
            .disabled(!client.isViewReady)
            .accessibilityHint("切换窗口或 Agent")
            .accessibilityIdentifier("remote-window-menu")

            Button(action: onRotate) {
                tool(landscape ? "竖屏" : "横屏", landscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate")
            }
            .accessibilityLabel(landscape ? "返回竖屏" : "横屏全屏")
            Button {
                if client.lockedSlot == "full_screen" {
                    client.notifyUser("请先点「切窗」选择要操控的窗口")
                } else {
                    trackpad.toggle()
                }
            } label: {
                tool(trackpad ? "触控板" : "直点", trackpad ? "cursorarrow" : "hand.tap")
                    .foregroundStyle(trackpad ? Color.cyan : .white)
            }
            .accessibilityLabel(trackpad ? "关闭虚拟触控板" : "开启虚拟触控板")
            .disabled(!client.canPoint && client.lockedSlot != "full_screen")
            if client.inputPaused && client.controlEnabled {
                Button { client.resumeInput() } label: { tool("恢复", "play.fill") }
            } else {
                Button {
                    if client.lockedSlot == "full_screen" {
                        client.notifyUser("请先点「切窗」选择输入窗口")
                    } else {
                        onDraft()
                    }
                } label: {
                    tool("输入", client.commandDraft.isEmpty ? "keyboard" : "square.and.pencil")
                }
                .accessibilityLabel("键盘输入或语音听写")
                .disabled(!client.isInputReady || client.lockedManualOnly)
            }
            Button { client.toggleVideoQuality() } label: {
                tool(client.smoothVideo ? "流畅" : "清晰", client.smoothVideo ? "hare" : "text.magnifyingglass")
            }
            .accessibilityHint(client.smoothVideo ? "切换到清晰" : "切换到流畅")
            .disabled(!client.isViewReady)
            Button { client.cancelToDisconnected() } label: {
                tool("结束", "stop.circle.fill").foregroundStyle(Color(red: 1, green: 0.52, blue: 0.5))
            }
        }
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                statusBar.fixedSize()
                tools.frame(minWidth: 360)
            }
            VStack(spacing: 2) { statusBar; tools }
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(6)
        .background(Color(red: 0.06, green: 0.08, blue: 0.11).opacity(0.94),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 8).padding(.vertical, 4)
    }
}

/// Sculpted ceramic-glass 6-action control dock directly beneath the portrait remote screen.
struct RemotePortraitToolbar: View {
    @ObservedObject var client: RemoteClient
    @Binding var trackpad: Bool
    let onFocusInput: () -> Void
    let onLandscape: () -> Void
    let onEnd: () -> Void

    var body: some View {
        SLCeramicCard(cornerRadius: 18) {
            HStack(spacing: 2) {
                inputTool
                windowMenuTool
                Button(action: onLandscape) {
                    toolLabel("全屏", "arrow.up.left.and.arrow.down.right", tint: SLMistPalette.ink, active: false)
                }
                .accessibilityLabel("横屏全屏")
                pointerModeTool
                qualityTool
                Button(action: onEnd) {
                    toolLabel("结束", "xmark.circle", tint: SLMistPalette.danger, active: false)
                }
                .accessibilityLabel("结束远程查看")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
        }
    }

    @ViewBuilder
    private var inputTool: some View {
        if client.inputPaused && client.controlEnabled {
            Button { client.resumeInput() } label: {
                toolLabel("恢复", "play.fill", tint: SLMistPalette.cyan, active: true)
            }
        } else {
            let disabled = !client.isInputReady || client.lockedManualOnly
            Button {
                if client.lockedSlot == "full_screen" {
                    client.notifyUser("请先切窗选择要输入的窗口")
                } else {
                    onFocusInput()
                }
            } label: {
                toolLabel(
                    "输入",
                    client.commandDraft.isEmpty ? "keyboard" : "square.and.pencil",
                    tint: disabled ? SLMistPalette.tertiaryInk : SLMistPalette.ink,
                    active: !client.commandDraft.isEmpty && !disabled
                )
            }
            .disabled(disabled)
            .accessibilityLabel("键盘输入或一步直发")
        }
    }

    private var windowMenuTool: some View {
        Menu {
            Button("全屏", systemImage: "desktopcomputer") { client.selectSlot("full_screen") }
            ForEach(client.slots.filter { !$0.manualOnly }) { slot in
                Button(slot.inTray ? "\(slot.name) · 后台运行" : slot.name,
                       systemImage: slot.slot == client.lockedSlot ? "checkmark" : "macwindow") {
                    client.selectSlot(slot.slot)
                }
                .disabled(!slot.online)
            }
            Button("刷新窗口", systemImage: "arrow.clockwise") { client.requestWindowList() }
            Button("操作手势", systemImage: "hand.tap") {
                client.notifyUser("下方触控区可单指移光标、轻点左键、长按右键；画面区支持双指缩放。")
            }
        } label: {
            toolLabel(
                "切窗",
                "rectangle.on.rectangle",
                tint: client.isViewReady ? SLMistPalette.ink : SLMistPalette.tertiaryInk,
                active: client.lockedSlot != "full_screen" && client.isViewReady
            )
        }
        .disabled(!client.isViewReady)
        .accessibilityHint("切换窗口或 Agent")
    }

    private var pointerModeTool: some View {
        let disabled = !client.canPoint && client.lockedSlot != "full_screen"
        let isActive = trackpad && !disabled
        let tint: Color = disabled ? SLMistPalette.tertiaryInk : (isActive ? SLMistPalette.cyan : SLMistPalette.ink)
        return Button {
            if client.lockedSlot == "full_screen" {
                client.notifyUser("请先点「切窗」选择要操控的窗口")
            } else {
                trackpad.toggle()
            }
        } label: {
            toolLabel(trackpad ? "触控板" : "直点", trackpad ? "cursorarrow" : "hand.tap", tint: tint, active: isActive)
        }
        .disabled(disabled)
        .accessibilityLabel(trackpad ? "切换直点模式" : "切换触控板模式")
    }

    private var qualityTool: some View {
        let tint: Color = client.isViewReady ? SLMistPalette.ink : SLMistPalette.tertiaryInk
        return Button { client.toggleVideoQuality() } label: {
            toolLabel(
                client.smoothVideo ? "流畅" : "清晰",
                client.smoothVideo ? "hare" : "sparkles",
                tint: tint,
                active: false
            )
        }
        .disabled(!client.isViewReady)
        .accessibilityHint(client.smoothVideo ? "切换到清晰画质" : "切换到流畅画质")
    }

    private func toolLabel(_ title: String, _ icon: String, tint: Color, active: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: active ? .semibold : .medium))
                .frame(height: 19)
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 46)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(SLMistPalette.cyan.opacity(0.10))
            }
        }
        .contentShape(Rectangle())
    }
}

/// Tactile satin-ceramic Apple Magic Trackpad deck with live cursor telemetry & integrated mouse/scroll controls.
struct RemoteTrackpadPad: View {
    @ObservedObject var client: RemoteClient
    @Binding var cursor: CGPoint
    @Binding var padActive: Bool

    private let outerShape = RoundedRectangle(cornerRadius: 22, style: .continuous)
    private let touchShape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        SLCeramicCard(cornerRadius: 22) {
            VStack(spacing: 8) {
                padHeaderStrip
                    .padding(.horizontal, 14)
                    .padding(.top, 11)

                touchSurface
                    .padding(.horizontal, 10)

                hardwareControls
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var padHeaderStrip: some View {
        let modeColor: Color = client.canPoint ? SLMistPalette.cyan : SLMistPalette.tertiaryInk
        let modeText: String = {
            if client.canPoint { return "精准触控板" }
            if client.lockedSlot == "full_screen" { return "全屏预览态" }
            return "只读保护"
        }()

        return HStack(spacing: 6) {
            Circle()
                .fill(modeColor)
                .frame(width: 6, height: 6)
            Text(modeText)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(SLMistPalette.ink.opacity(0.84))
            Spacer(minLength: 6)
            if client.canPoint {
                Text("X \(Int(cursor.x * 100))% · Y \(Int(cursor.y * 100))%")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(SLMistPalette.secondaryInk)
            } else {
                Text(client.lockedSlot == "full_screen" ? "切窗开启操控" : "电脑端解锁操控")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(SLMistPalette.tertiaryInk)
            }
        }
    }

    private var touchSurface: some View {
        GeometryReader { geo in
            ZStack {
                touchShape
                    .fill(
                        LinearGradient(
                            colors: [SLMistPalette.recessed.opacity(0.82), SLMistPalette.canvas],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay { RemoteTrackpadMatrixCanvas(active: client.canPoint) }
                    .overlay {
                        touchShape.strokeBorder(
                            padActive ? SLMistPalette.cyan.opacity(0.32) : SLMistPalette.hairline,
                            lineWidth: padActive ? 1.0 : 0.65
                        )
                    }

                centerHint
                    .opacity(padActive ? 0.25 : 1.0)
                    .animation(.easeOut(duration: 0.18), value: padActive)

                if client.canPoint {
                    TrackpadTouchBridge(
                        onMove: { delta in
                            padActive = true
                            let scaleX = max(geo.size.width, 180)
                            let scaleY = max(geo.size.height, 140)
                            cursor.x = min(1, max(0, cursor.x + delta.x / scaleX))
                            cursor.y = min(1, max(0, cursor.y + delta.y / scaleY))
                        },
                        onClick: {
                            padActive = true
                            client.sendPointer("click", at: cursor, wheel: 0)
                        },
                        onRightClick: {
                            padActive = true
                            client.sendPointer("right_click", at: cursor, wheel: 0)
                        },
                        onScroll: { wheel in
                            padActive = true
                            client.sendPointer("scroll", at: cursor, wheel: wheel)
                        }
                    )
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var centerHint: some View {
        VStack(spacing: 6) {
            Image(systemName: client.canPoint ? "hand.draw" : "rectangle.on.rectangle")
                .font(.system(size: 19, weight: .light))
                .foregroundStyle(client.canPoint ? SLMistPalette.secondaryInk : SLMistPalette.tertiaryInk)
            Text(hintText)
                .font(.caption)
                .foregroundStyle(SLMistPalette.secondaryInk)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .allowsHitTesting(false)
    }

    private var hintText: String {
        if client.lockedSlot == "full_screen" {
            return "轻点上方「切窗」选中具体窗口，即可在此单手滑移光标"
        }
        if !client.canPoint {
            return "当前窗口为只读状态，请在电脑端开启操控"
        }
        return "单指滑移 · 轻点左键 · 长按右键 · 双指滚屏"
    }

    private var hardwareControls: some View {
        let enabled = client.canPoint
        let fg: Color = enabled ? SLMistPalette.ink : SLMistPalette.tertiaryInk
        return HStack(spacing: 8) {
            Button {
                padActive = true
                client.sendPointer("click", at: cursor, wheel: 0)
            } label: {
                Text("左键")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(fg)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(SLMistPalette.recessed.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(SLMistPalette.hairline, lineWidth: 0.6)
                    }
            }
            .disabled(!enabled)

            Button {
                padActive = true
                client.sendPointer("right_click", at: cursor, wheel: 0)
            } label: {
                Text("右键")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(fg)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(SLMistPalette.recessed.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(SLMistPalette.hairline, lineWidth: 0.6)
                    }
            }
            .disabled(!enabled)

            HStack(spacing: 0) {
                Button {
                    padActive = true
                    client.sendPointer("scroll", at: cursor, wheel: 360)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(fg)
                        .frame(width: 40, height: 38)
                        .contentShape(Rectangle())
                }
                .disabled(!enabled)
                .accessibilityLabel("向上滚屏")

                Rectangle()
                    .fill(SLMistPalette.hairline)
                    .frame(width: 0.5, height: 18)

                Button {
                    padActive = true
                    client.sendPointer("scroll", at: cursor, wheel: -360)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(fg)
                        .frame(width: 40, height: 38)
                        .contentShape(Rectangle())
                }
                .disabled(!enabled)
                .accessibilityLabel("向下滚屏")
            }
            .background(SLMistPalette.recessed.opacity(0.85), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(SLMistPalette.hairline, lineWidth: 0.6)
            }
        }
        .buttonStyle(.plain)
    }
}

private struct RemoteTrackpadMatrixCanvas: View {
    let active: Bool

    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 20
            let dotColor = SLMistPalette.ink.opacity(active ? 0.08 : 0.05)
            var y: CGFloat = step
            while y < size.height - 10 {
                var x: CGFloat = step
                while x < size.width - 10 {
                    context.fill(
                        Path(ellipseIn: CGRect(x: x - 0.65, y: y - 0.65, width: 1.3, height: 1.3)),
                        with: .color(dotColor)
                    )
                    x += step
                }
                y += step
            }

            // Crisp geometric calibration corner brackets
            let m: CGFloat = 10
            let len: CGFloat = 7
            var corners = Path()
            corners.move(to: CGPoint(x: m, y: m + len)); corners.addLine(to: CGPoint(x: m, y: m)); corners.addLine(to: CGPoint(x: m + len, y: m))
            corners.move(to: CGPoint(x: size.width - m - len, y: m)); corners.addLine(to: CGPoint(x: size.width - m, y: m)); corners.addLine(to: CGPoint(x: size.width - m, y: m + len))
            corners.move(to: CGPoint(x: m, y: size.height - m - len)); corners.addLine(to: CGPoint(x: m, y: size.height - m)); corners.addLine(to: CGPoint(x: m + len, y: size.height - m))
            corners.move(to: CGPoint(x: size.width - m - len, y: size.height - m)); corners.addLine(to: CGPoint(x: size.width - m, y: size.height - m)); corners.addLine(to: CGPoint(x: size.width - m, y: size.height - m - len))
            context.stroke(corners, with: .color(SLMistPalette.strongHairline), lineWidth: 0.7)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// High-frequency real shortcut strip seated between the trackpad deck and bottom composer.
struct RemotePortraitQuickStrip: View {
    @ObservedObject var client: RemoteClient

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(
                    title: client.clipboardPayload.map { "贴电脑(\($0.charCount)字)" } ?? "取电脑剪贴板",
                    symbol: client.clipboardPayload != nil ? "doc.on.clipboard.fill" : "arrow.down.doc",
                    enabled: client.isViewReady
                ) {
                    if client.clipboardPayload != nil {
                        client.pasteComputerClipboard(autoEnter: false)
                    } else {
                        client.pullClipboardFromComputer()
                    }
                }

                chip(
                    title: "贴手机剪贴板",
                    symbol: "iphone.and.arrow.forward",
                    enabled: client.isInputReady && !client.lockedManualOnly
                ) {
                    client.pastePhoneClipboard(autoEnter: false)
                }

                chip(
                    title: "刷新窗口",
                    symbol: "arrow.clockwise",
                    enabled: client.isViewReady
                ) {
                    client.requestWindowList()
                }

                chip(
                    title: "切换 SL 工作室",
                    symbol: "sparkles",
                    enabled: true
                ) {
                    client.connectTrustedHost(video: false)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func chip(title: String, symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.medium))
                .foregroundStyle(enabled ? SLMistPalette.ink : SLMistPalette.tertiaryInk)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background {
                    Capsule()
                        .fill(SLMistPalette.ceramic)
                        .overlay { Capsule().strokeBorder(SLMistPalette.hairline, lineWidth: 0.65) }
                        .shadow(color: SLMistPalette.shadowAmbient, radius: 4, y: 1.5)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(SoftPress(fade: false))
        .disabled(!enabled)
    }
}

private struct TrackpadTouchBridge: UIViewRepresentable {
    let onMove: (CGPoint) -> Void
    let onClick: () -> Void
    let onRightClick: () -> Void
    let onScroll: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let c = context.coordinator

        let singlePan = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.handlePan))
        singlePan.minimumNumberOfTouches = 1
        singlePan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(singlePan)

        let twoFingerScroll = UIPanGestureRecognizer(target: c, action: #selector(Coordinator.handleScroll))
        twoFingerScroll.minimumNumberOfTouches = 2
        twoFingerScroll.maximumNumberOfTouches = 2
        view.addGestureRecognizer(twoFingerScroll)

        let tap = UITapGestureRecognizer(target: c, action: #selector(Coordinator.handleTap))
        let press = UILongPressGestureRecognizer(target: c, action: #selector(Coordinator.handleRightClick))
        press.minimumPressDuration = 0.42
        tap.require(toFail: press)
        view.addGestureRecognizer(press)
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.bridge = self
    }

    @MainActor final class Coordinator: NSObject {
        var bridge: TrackpadTouchBridge
        init(_ bridge: TrackpadTouchBridge) { self.bridge = bridge }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .began || gesture.state == .changed else { return }
            let delta = gesture.translation(in: gesture.view)
            bridge.onMove(delta)
            gesture.setTranslation(.zero, in: gesture.view)
        }

        @objc func handleScroll(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .began || gesture.state == .changed else { return }
            let delta = gesture.translation(in: gesture.view)
            let steps = Int(delta.y / 28)
            guard steps != 0 else { return }
            bridge.onScroll(steps * 120)
            gesture.setTranslation(CGPoint(x: 0, y: delta.y - CGFloat(steps * 28)), in: gesture.view)
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            bridge.onClick()
        }

        @objc func handleRightClick(_ gesture: UILongPressGestureRecognizer) {
            if gesture.state == .began {
                bridge.onRightClick()
            }
        }
    }
}

struct RemoteAgentSlot: Identifiable, Codable, Equatable {
    let slot: String
    let name: String
    let online: Bool
    let manualOnly: Bool
    let activeOutput: Bool
    let collapseWhenOffline: Bool

    var id: String { slot }

    var inTray = false
    var onlineStatus: String { inTray ? "后台运行" : online ? (activeOutput ? "文字更新中" : "在线") : "离线" }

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

extension StudioAgentID {
    var title: String { StudioCharacterSkin.defaultSkins[self]?.displayName ?? rawValue }
}

struct StudioLine: Identifiable {
    let id = UUID()
    let time = Date()
    let text: String
    let sent: Bool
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
                                VStack(spacing: 2) {
                                    Image(systemName: item.symbolName)
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(item.name)
                                        .font(.system(size: 9, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.72)
                                        .frame(width: 30)
                                        .fixedSize()
                                }
                                .foregroundStyle(Color.white.opacity(online ? 1 : 0.6))

                                if item.activeOutput {
                                    Circle()
                                        .fill(Color(red: 0.204, green: 0.780, blue: 0.349))
                                        .overlay(Circle().strokeBorder(selected ? Color.white : Color.black, lineWidth: 1))
                                        .frame(width: 7, height: 7)
                                        .frame(width: 32, height: 32, alignment: .topTrailing)
                                        .offset(x: -5, y: 5)
                                }
                            }
                        }
                        .buttonBorderShape(.circle)
                        .controlSize(.small)
                        .slGlassButton(prominent: selected)
                        .tint(Color(red: 0.25, green: 0.36, blue: 0.46))
                        .slGlassID(item.slot, in: orbNS)
                        .frame(width: Self.orbDiameter, height: Self.orbDiameter)
                        .contentShape(Circle())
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

                Image(systemName: isExpanded ? "xmark" : "cloud.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .scaleEffect(isAnyOutputting && pulse ? 1.12 : 1)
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
            .frame(width: Self.anchorDiameter, height: Self.anchorDiameter)
            .background {
                if isExpanded {
                    Color.clear
                        .frame(width: arcR * 2 + Self.trackWidth, height: arcR * 2 + Self.trackWidth)
                        .slGlass(in: trackShape, style: .clear, tint: Color.black.opacity(0.28))
                        .slGlassID("orb-track", in: orbNS)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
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
                                .frame(height: 32)
                        }
                        .slGlassButton()

                        Button { onScroll(-360) } label: {
                            Label("下滚", systemImage: "arrow.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(height: 32)
                        }
                        .slGlassButton()

                        if !manualOnly {
                            Button(action: onPasteOnly) {
                                Text("仅粘贴")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(hasDraft ? .white : .white.opacity(0.55))
                                    .frame(height: 32)
                            }
                            .slGlassButton()
                            .disabled(!hasDraft)
                            .accessibilityLabel("仅粘贴草稿不回车")
                        }

                        Button(action: onGhostCompare) {
                            Label("定格对比", systemImage: "rectangle.lefthalf.inset.filled.arrow.left")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(canGhostCompare ? .white : .white.opacity(0.55))
                                .frame(height: 32)
                        }
                        .slGlassButton()
                        .disabled(!canGhostCompare)

                        ForEach(keys, id: \.key) { item in
                            Button { onSafeKey(item.key) } label: {
                                Text(item.label)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(height: 32)
                            }
                            .slGlassButton()
                        }
                    }
                }

                Button(action: onClose) {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                }
                .slGlassButton()
                .accessibilityLabel("收起快捷工具带")
            }
            .padding(.horizontal, 12)
        }
    }
}
