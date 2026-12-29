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
        RemoteLandscapeStatusPill(
            telemetry: client.telemetry,
            isViewReady: client.isViewReady,
            isSelectingWindow: client.isSelectingWindow,
            slotTitle: client.slotDisplayName(client.lockedSlot),
            statusText: status,
            activeRouteLabel: client.activeRouteLabel,
            onHide: onHide
        )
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

private struct RemoteLandscapeStatusPill: View {
    @ObservedObject var telemetry: RemoteTelemetry
    let isViewReady: Bool
    let isSelectingWindow: Bool
    let slotTitle: String
    let statusText: String
    let activeRouteLabel: String
    let onHide: () -> Void

    var body: some View {
        Button(action: onHide) {
            HStack(spacing: 6) {
                Circle().fill(isViewReady ? Color.green : .orange).frame(width: 6, height: 6)
                Text(slotTitle)
                Text(statusText)
                if telemetry.videoFPS > 0 && !isSelectingWindow {
                    Text("\(telemetry.videoFPS) FPS").monospacedDigit()
                    if let rtt = telemetry.rttMs {
                        Text("\(rtt) ms").monospacedDigit()
                            .foregroundStyle(rtt > 150 ? Color.orange : .white)
                    }
                    Image(systemName: activeRouteLabel == "直连" ? "bolt.fill" : "globe")
                        .accessibilityLabel(activeRouteLabel)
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
}

/// Lightweight `SLCeramicInsetGroup`-style frosted 6-action control strip beneath the portrait remote screen.
/// Active state uses obsidian-black inverted white (`#181817` / `#F7F6F2`); zero glaring cobalt-blue accents.
struct RemotePortraitToolbar: View {
    @ObservedObject var client: RemoteClient
    @Binding var trackpad: Bool
    let onFocusInput: () -> Void
    let onLandscape: () -> Void
    let onEnd: () -> Void

    var body: some View {
        SLCeramicInsetGroup(cornerRadius: 20) {
            HStack(spacing: 3) {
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
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.68), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var inputTool: some View {
        if client.inputPaused && client.controlEnabled {
            Button { client.resumeInput() } label: {
                toolLabel("恢复", "play.fill", tint: SLMistPalette.obsidianText, active: true)
            }
        } else {
            let disabled = !client.isInputReady || client.lockedManualOnly
            let active = !client.commandDraft.isEmpty && !disabled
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
                    tint: disabled ? SLMistPalette.tertiaryInk : (active ? SLMistPalette.obsidianText : SLMistPalette.ink),
                    active: active
                )
            }
            .disabled(disabled)
            .accessibilityLabel("键盘输入或一步直发")
        }
    }

    private var windowMenuTool: some View {
        let active = client.lockedSlot != "full_screen" && client.isViewReady
        return Menu {
            Button("全屏", systemImage: "desktopcomputer") { client.selectSlot("full_screen") }
            ForEach(client.slots.filter { !$0.manualOnly }) { slot in
                Button(slot.inTray ? "\(slot.name) · 后台运行" : slot.name,
                       systemImage: slot.slot == client.lockedSlot ? "checkmark" : "macwindow") {
                    client.selectSlot(slot.slot)
                }
                .disabled(!slot.online)
            }
            Divider()
            Button("刷新窗口", systemImage: "arrow.clockwise") { client.requestWindowList() }
            Button("切换 SL 工作室", systemImage: "sparkles") {
                client.connectTrustedHost(video: false)
            }
            Button("操作手势", systemImage: "hand.tap") {
                client.notifyUser("下方触控板支持单指移光标、轻点左键、长按右键、双指滚屏；画面支持双指缩放。")
            }
        } label: {
            toolLabel(
                "切窗",
                "rectangle.on.rectangle",
                tint: client.isViewReady ? (active ? SLMistPalette.obsidianText : SLMistPalette.ink) : SLMistPalette.tertiaryInk,
                active: active
            )
        }
        .disabled(!client.isViewReady)
        .accessibilityHint("切换窗口或 Agent")
        .accessibilityIdentifier("remote-window-menu")
    }

    private var pointerModeTool: some View {
        let disabled = !client.canPoint && client.lockedSlot != "full_screen"
        let isActive = trackpad && !disabled
        let tint: Color = disabled ? SLMistPalette.tertiaryInk : (isActive ? SLMistPalette.obsidianText : SLMistPalette.ink)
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
                .font(.system(size: 14.5, weight: active ? .semibold : .medium))
                .frame(height: 18)
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(tint)
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(SLMistPalette.obsidian)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Two-stage non-linear pointer acceleration curve:
/// Stage 1 (`<= 140 pt/s`) slows down to `0.58...1.0x` for pixel-accurate targeting;
/// Stage 2 (`> 140 pt/s`) smoothly ramps up to `2.45x` so a single brisk thumb flick crosses a full desktop.
enum TrackpadAcceleration {
    static func gain(forSpeed speed: CGFloat) -> CGFloat {
        if speed <= 140.0 {
            let t = min(1.0, max(0.0, speed / 140.0))
            return 0.58 + 0.42 * t
        }
        let excess = min(1.0, (speed - 140.0) / 860.0)
        return 1.0 + 1.45 * excess * (2.0 - excess)
    }
}

/// Clean warm-paper recessed frosted trackpad (`rgba(224,224,222,0.52)` with 12pt canvas grid showing through)
/// paired with a compact top tactile shortcut strip (`Esc`、`Tab`、`粘贴`、`回车`、`右键`).
/// Long-press `Esc` sends `Ctrl+C`; long-press `Tab` sends `↑`. Zero X/Y coordinate bar and zero 4-corner marks.
struct RemoteTrackpadPad: View {
    @ObservedObject var client: RemoteClient
    @Binding var cursor: CGPoint
    @Binding var padActive: Bool

    @State private var tapHapticCount = 0
    @State private var rescueHapticCount = 0

    private let touchShape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    var body: some View {
        VStack(spacing: 8) {
            shortcutKeyStrip
            touchSurface
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: tapHapticCount)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.80), trigger: rescueHapticCount)
        .accessibilityElement(children: .contain)
    }

    private var shortcutKeyStrip: some View {
        let canKey = client.canPoint && !client.lockedManualOnly
        let canPaste = client.isInputReady && !client.lockedManualOnly
        return HStack(spacing: 6) {
            RemoteTactileShortcutKey(
                title: "Esc",
                enabled: canKey,
                hint: "长按发送 Ctrl+C 中断命令",
                onTap: {
                    padActive = true
                    tapHapticCount += 1
                    client.sendPointer("key", at: cursor, key: "esc")
                },
                onLongPress: {
                    padActive = true
                    rescueHapticCount += 1
                    client.sendPointer("key", at: cursor, key: "copy")
                    client.notifyUser("已发送 Ctrl+C")
                }
            )

            RemoteTactileShortcutKey(
                title: "Tab",
                enabled: canKey,
                hint: "长按发送上方向键调出上一条命令",
                onTap: {
                    padActive = true
                    tapHapticCount += 1
                    client.sendPointer("key", at: cursor, key: "tab")
                },
                onLongPress: {
                    padActive = true
                    rescueHapticCount += 1
                    client.sendPointer("key", at: cursor, key: "up")
                    client.notifyUser("已发送 ↑")
                }
            )

            RemoteTactileShortcutKey(
                title: "粘贴",
                enabled: canPaste,
                onTap: {
                    tapHapticCount += 1
                    if client.clipboardPayload != nil {
                        client.pasteComputerClipboard(autoEnter: false)
                    } else {
                        client.pastePhoneClipboard(autoEnter: false)
                    }
                }
            )
            .contextMenu {
                Button("粘贴手机剪贴板", systemImage: "iphone.and.arrow.forward") {
                    tapHapticCount += 1
                    client.pastePhoneClipboard(autoEnter: false)
                }
                if let clip = client.clipboardPayload {
                    Button("粘贴电脑剪贴板（\(clip.charCount)字）", systemImage: "doc.on.clipboard.fill") {
                        tapHapticCount += 1
                        client.pasteComputerClipboard(autoEnter: false)
                    }
                }
                Button("取回电脑剪贴板", systemImage: "arrow.down.doc") {
                    tapHapticCount += 1
                    client.pullClipboardFromComputer()
                }
            }

            RemoteTactileShortcutKey(
                title: "回车",
                enabled: canKey,
                onTap: {
                    padActive = true
                    tapHapticCount += 1
                    client.sendPointer("key", at: cursor, key: "enter")
                }
            )

            RemoteTactileShortcutKey(
                title: "右键",
                enabled: client.canPoint,
                onTap: {
                    padActive = true
                    tapHapticCount += 1
                    client.sendPointer("right_click", at: cursor, wheel: 0)
                }
            )
        }
    }

    private var touchSurface: some View {
        GeometryReader { geo in
            ZStack {
                // Semi-translucent recessed frosted well allowing the underlying 12pt micro-grid to show through
                touchShape
                    .fill(SLMistPalette.trackpadFill)
                    .overlay {
                        touchShape.strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: SLMistPalette.insetDivider, location: 0.0),
                                    .init(color: Color.white.opacity(0.75), location: 1.0)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                    }

                centerHint
                    .opacity(padActive ? 0.20 : 1.0)
                    .animation(.easeOut(duration: 0.20), value: padActive)

                if client.canPoint {
                    TrackpadTouchBridge(
                        onMove: { delta, velocity in
                            padActive = true
                            let speed = hypot(velocity.x, velocity.y)
                            let gain = TrackpadAcceleration.gain(forSpeed: speed)
                            let scaleX = max(geo.size.width, 180.0)
                            let scaleY = max(geo.size.height, 130.0)
                            cursor.x = min(1.0, max(0.0, cursor.x + (delta.x * gain) / scaleX))
                            cursor.y = min(1.0, max(0.0, cursor.y + (delta.y * gain) / scaleY))
                        },
                        onClick: {
                            padActive = true
                            client.sendPointer("click", at: cursor, wheel: 0)
                        },
                        onRightClick: {
                            padActive = true
                            tapHapticCount += 1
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
        Text(hintText)
            .font(.caption)
            .foregroundStyle(SLMistPalette.tertiaryInk)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
    }

    private var hintText: String {
        if client.lockedSlot == "full_screen" {
            return "轻点「切窗」选择具体窗口，即可单手滑移光标"
        }
        if !client.canPoint {
            return "当前窗口为只读状态，请在电脑端开启操控"
        }
        return "单指变速滑移 · 轻点左键 · 长按右键 · 双指滚屏\n长按 Esc 发 Ctrl+C · 长按 Tab 发 ↑"
    }
}

private struct RemoteTactileShortcutKey: View {
    let title: String
    let enabled: Bool
    var hint: String? = nil
    let onTap: () -> Void
    var onLongPress: (() -> Void)? = nil

    @State private var longPressConsumedAt: Date = .distantPast
    private let keyShape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        Button {
            guard Date().timeIntervalSince(longPressConsumedAt) > 0.6 else {
                longPressConsumedAt = .distantPast
                return
            }
            onTap()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(enabled ? SLMistPalette.ink : SLMistPalette.tertiaryInk)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background {
                    keyShape
                        .fill(SLMistPalette.hairlineCapsuleFill)
                        .overlay {
                            keyShape.strokeBorder(SLMistPalette.hairlineCapsuleStroke.opacity(0.65), lineWidth: 0.8)
                        }
                        .shadow(color: SLMistPalette.shadowAmbient, radius: 3, x: 0, y: 1.5)
                }
                .contentShape(keyShape)
        }
        .buttonStyle(SLObsidianPressStyle())
        .disabled(!enabled)
        .accessibilityHint(hint ?? "")
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.42)
                .onEnded { _ in
                    guard enabled, let onLongPress else { return }
                    longPressConsumedAt = Date()
                    onLongPress()
                }
        )
    }
}

private struct TrackpadTouchBridge: UIViewRepresentable {
    let onMove: (CGPoint, CGPoint) -> Void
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
            let velocity = gesture.velocity(in: gesture.view)
            bridge.onMove(delta, velocity)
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
