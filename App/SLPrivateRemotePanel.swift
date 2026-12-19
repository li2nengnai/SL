import Combine
import SwiftUI
import UIKit

struct SLPrivateRemotePanel: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewer: SLPrivateRemoteViewerModel
    let large: Bool
    let apertureHeight: CGFloat
    let landingHeight: CGFloat
    let example: () -> Void
    @State private var devices = false
    @State private var windows = false
    @State private var pair: SLPrivateRemotePair?
    @State private var storeIssue = false
    @State private var editingPair = false
    @State private var forgetPair = false
    @State private var pairText = ""
    @State private var code = ""
    @State private var message = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if editingPair {
                pairing
            } else if viewer.running && !windows {
                livePanel
            } else {
                landing
                #if DEBUG && targetEnvironment(simulator)
                if SLPrivateRemoteViewerModel.layoutFixtureAllowed {
                    Button("显示合成画面") { viewer.showLayoutFixture() }
                        .accessibilityIdentifier("sl-private-view-canvas-fixture")
                        .frame(minHeight: 44)
                }
                #endif
            }

            if !message.isEmpty {
                Text(message).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("sl-private-view-message")
            }
        }
        .task { loadPair() }
        .onDisappear { endAndClear() }
        .onChange(of: scene) { _, phase in
            if phase != .active { endAndClear() }
            else { loadPair() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            endAndClear()
        }
        .sheet(isPresented: $windows, onDismiss: {
            if viewer.running && viewer.target == nil { viewer.disconnect("已断开") }
        }) {
            SLWindowPicker(viewer: viewer)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(38)
                .presentationBackground(Color.paper)
        }
        .onChange(of: viewer.running) { _, running in
            if !running { windows = false }
        }
        .sheet(isPresented: $devices) {
            deviceSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(38)
                .presentationBackground(Color.paper)
        }
    }

    private var landing: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack { shortcuts }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { shortcuts }
            }
            if !viewer.status.isEmpty && pair != nil {
                Text(viewer.status).font(.subheadline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("sl-private-view-status")
            }
            SLRemoteRibbon(paused: devices || windows)
                .frame(height: max(160, min(380, landingHeight - 350)))
            VStack(alignment: .leading, spacing: 6) {
                Text("随心变换，").foregroundStyle(.secondary)
                HStack(spacing: 0) {
                    Text("自由")
                    Text("生长").padding(.horizontal, 6).padding(.vertical, 2)
                        .overlay {
                            GeometryReader { box in
                                Path { path in
                                    for x in [CGFloat.zero, box.size.width] {
                                        for y in [CGFloat.zero, box.size.height] {
                                            path.move(to: CGPoint(x: x, y: y + (y == 0 ? 7 : -7)))
                                            path.addLine(to: CGPoint(x: x, y: y))
                                            path.addLine(to: CGPoint(x: x + (x == 0 ? 7 : -7), y: y))
                                        }
                                    }
                                }.stroke(.secondary, lineWidth: 1)
                            }.accessibilityHidden(true)
                        }
                }
            }
            .font(.custom("SongtiSC-Bold", size: 39, relativeTo: .largeTitle))
            .accessibilityElement(children: .combine)
            .padding(.leading, 8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { actions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { actions }
            }
            .padding(.top, 8)
            if pair == nil {
                Text(storeIssue ? "无法读取远程配对" : "尚未核对电脑")
                    .accessibilityIdentifier("sl-remote-native-unavailable")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("仅查看 · 离开页面即断开").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(SoftPress())
        .disabled(windows)
    }

    @ViewBuilder private var shortcuts: some View {
        Button { devices = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "laptopcomputer")
                Text("我的电脑")
                Image(systemName: "chevron.down").font(.caption)
            }
            .padding(.horizontal, 16).frame(minHeight: 44).slGlass(Capsule(), interactive: true)
        }
        .accessibilityIdentifier("sl-remote-device")
        if let pair {
            Button { connect(pair, windows: false) } label: {
                Label("查看主屏幕", systemImage: "display")
                    .padding(.horizontal, 15).frame(minHeight: 44)
                    .background(.primary.opacity(0.055), in: Capsule())
            }
            .accessibilityIdentifier("sl-private-view-connect")
        } else {
            Label("仅查看", systemImage: "eye").font(.subheadline).foregroundStyle(.secondary)
                .padding(.leading, 8)
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            if let pair { connect(pair, windows: true) }
            else { clearDraft(); editingPair = true }
        } label: {
            HStack {
                Text(pair == nil ? "核对电脑" : "选择窗口")
                Image(systemName: pair == nil ? "arrow.right" : "rectangle.on.rectangle")
            }
            .font(.headline).padding(.horizontal, 24).frame(minHeight: 54)
            .foregroundStyle(Color.paper).background(Color.primary, in: Capsule())
        }
        .accessibilityIdentifier(pair == nil ? "sl-private-view-pair" : "sl-window-picker")
        Button(action: example) {
            Label("体验缩放", systemImage: "viewfinder")
                .font(.subheadline.weight(.medium)).frame(minHeight: 44)
        }
        .accessibilityHint("只看离线示例，不连接电脑")
        .accessibilityIdentifier("sl-remote-native-example")
    }

    private var deviceSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Label("我的电脑", systemImage: "laptopcomputer").font(.title3.bold())
                    Spacer()
                    Button("完成") { devices = false }.frame(minHeight: 44)
                        .accessibilityIdentifier("sl-remote-device-close")
                }
                Text(pair != nil ? "配对已保存 · 未连接" : storeIssue ? "无法读取远程配对" : "尚未核对电脑")
                    .font(.subheadline).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        devices = false
                        clearDraft()
                        editingPair = true
                    } label: {
                        Label(pair == nil ? "核对电脑" : "重新核对", systemImage: "checkmark.shield")
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                    }
                    if pair != nil || storeIssue {
                        Divider()
                        Button(role: .destructive) { forgetPair = true } label: {
                            Label("移除配对", systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                        }
                    }
                }
                .padding(.horizontal, 18)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 23))
                Text("使用 Tailscale 私网和远程专用配对，不能用「电脑更新」配对。请先在电脑开启对应共享。单窗口模式只列出允许的窗口。")
                    .font(.subheadline).foregroundStyle(.secondary).lineSpacing(4)
            }.padding(22)
        }
        .confirmationDialog("移除本机远程配对？", isPresented: $forgetPair, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                viewer.disconnect()
                do {
                    try SLPrivateRemotePairStore.remove()
                    devices = false
                    pair = nil
                    storeIssue = false
                    message = "已移除本机的远程配对。"
                } catch {
                    message = "无法移除配对，没有对电脑作任何更改。"
                }
            }
            Button("保留", role: .cancel) {}
        } message: {
            Text("不会移除「电脑更新」配对，也不会更改电脑上的共享设置。")
        }
    }

    private var livePanel: some View {
        VStack(alignment: .leading, spacing: large ? 4 : 10) {
            if !large {
                Text("远程查看").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            Label(viewer.status.isEmpty ? "配对已保存 · 未连接" : viewer.status,
                  systemImage: viewer.running ? "eye" : "display")
                .font(large ? .caption.weight(.semibold) : .subheadline)
                .accessibilityIdentifier("sl-private-view-status")
            if scene == .active, viewer.running {
                if let target = viewer.target, !large {
                    HStack {
                        Text(target.title).font(.subheadline).lineLimit(2)
                        Spacer()
                        Button("换窗口") { windows = true; viewer.choose(nil) }
                            .frame(minHeight: 44).fixedSize().disabled(viewer.image == nil)
                    }
                }
                SLPrivateRemoteFeed(frames: viewer.frames, reduceMotion: reduceMotion,
                                    large: large, apertureHeight: apertureHeight)
            }
        }
    }

    private func connect(_ profile: SLPrivateRemotePair, windows: Bool) {
        message = ""
        guard scene == .active else { return }
        loadPair()
        if pair == profile {
            viewer.connect(profile, windows: windows)
            self.windows = windows && viewer.running
        }
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("核对电脑").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("粘贴专用的远程配对资料，再输入电脑窗口单独显示的 12 位核对码。保存不会连接。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            TextEditor(text: $pairText)
                .font(.footnote.monospaced())
                .frame(minHeight: 85)
                .padding(4)
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.secondary.opacity(0.35)) }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityLabel("远程配对资料")
                .accessibilityIdentifier("sl-private-view-pair-text")
                .onChange(of: pairText) { _, value in
                    if value.utf8.count > SLPrivateRemotePair.maxBytes + 8 {
                        pairText = ""
                        message = "配对资料超出长度限制，没有保存。"
                    }
                }
            TextField("电脑显示的 12 位核对码", text: $code)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("sl-private-view-pair-code")
            Button("核对并保存") {
                do {
                    let data = Data(pairText.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
                    pair = try SLPrivateRemotePairStore.confirmAndSave(data, code: code)
                    storeIssue = false
                    clearDraft()
                    editingPair = false
                    message = "已保存，尚未连接电脑。"
                } catch SLPrivateRemoteIssue.code {
                    code = ""
                    message = "核对码不匹配，没有保存。"
                } catch SLPrivateRemoteIssue.certificate {
                    message = "不是有效的远程专用证书，没有保存。"
                } catch SLPrivateRemoteIssue.storage {
                    message = "手机未能保存配对，请重试。"
                } catch {
                    message = "配对资料格式不正确，没有保存。"
                }
            }
            .accessibilityIdentifier("sl-private-view-save")
            .buttonStyle(.borderedProminent)
            .frame(minHeight: 44)
            Button("取消") { clearDraft(); editingPair = false }
                .accessibilityIdentifier("sl-private-view-cancel")
                .frame(minHeight: 44)
        }
    }

    private func loadPair() {
        do { pair = try SLPrivateRemotePairStore.load(); storeIssue = false }
        catch { pair = nil; storeIssue = true }
    }
    private func clearDraft() { pairText = ""; code = ""; message = "" }
    private func endAndClear() {
        if viewer.running { viewer.disconnect("已断开") }
        clearDraft()
        editingPair = false
        forgetPair = false
        devices = false
        windows = false
    }
}

private struct SLWindowPicker: View {
    @ObservedObject var viewer: SLPrivateRemoteViewerModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text("选择窗口").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { viewer.choose(nil) } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }.accessibilityLabel("刷新窗口列表").disabled(viewer.choices == nil)
                Button("取消") { dismiss() }.frame(minHeight: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let windows = viewer.choices {
                        list(windows)
                    } else {
                        HStack {
                            ProgressView()
                            Text(viewer.status)
                        }.padding()
                    }
                    Text("仅查看已允许的窗口。选择最小化的窗口会将它恢复。")
                        .font(.footnote).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("应用或窗口标题", text: $query).autocorrectionDisabled()
                    .accessibilityIdentifier("sl-window-query")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("清除搜索")
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 50)
            .slGlass(Capsule())
        }.padding(20)
    }

    private func list(_ windows: [SLWindowTarget]) -> some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = windows.filter {
            term.isEmpty || $0.app.localizedCaseInsensitiveContains(term) || $0.title.localizedCaseInsensitiveContains(term)
        }
        return LazyVStack(alignment: .leading, spacing: 0) {
            if matches.isEmpty {
                Text(windows.isEmpty ? "请在电脑上选择共享窗口，然后刷新。" : "没有匹配的窗口")
                    .font(.subheadline).foregroundStyle(.secondary).padding()
            }
            ForEach(matches) { item in
                if item.id != matches.first?.id { Divider().padding(.leading, 38) }
                Button {
                    viewer.choose(item)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "macwindow").frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.app).font(.headline)
                            Text(item.title).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                            if item.minimized { Text("已最小化").font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 8).frame(minHeight: 62).contentShape(Rectangle())
                }.buttonStyle(SoftPress())
            }
        }
        .padding(.horizontal, 16)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 23))
    }
}

private struct SLPrivateRemoteFeed: View {
    @ObservedObject var frames: SLPrivateRemoteFrames
    let reduceMotion: Bool
    let large: Bool
    let apertureHeight: CGFloat

    var body: some View {
        if let image = frames.image {
            SLPrivateRemoteCanvas(image: image, reduceMotion: reduceMotion, large: large,
                                  apertureHeight: apertureHeight)
        }
    }
}

private struct SLPrivateRemoteCanvas: View {
    let image: CGImage
    let reduceMotion: Bool
    let large: Bool
    let apertureHeight: CGFloat
    @State private var regularViewport: SLRemotePreviewViewport?
    @State private var viewport = SLRemotePreviewViewport()
    @GestureState private var moving: SLRemotePreviewViewport?

    private var sourceSize: CGSize { CGSize(width: CGFloat(image.width), height: CGFloat(image.height)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { proxy in
                let area = proxy.size
                let frame = (moving ?? viewport).frame(in: area, source: sourceSize)
                ZStack(alignment: .topLeading) {
                    Color(white: 0.075)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityHidden(true)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
                .highPriorityGesture(gesture(area))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("电脑画面，仅查看")
                .accessibilityValue("\(Int((viewport.zoom * 100).rounded()))%")
                .accessibilityIdentifier("sl-private-view-image")
                .accessibilityActions {
                    if viewport.zoom > 1 {
                        Button("向左查看") { pan(0.3, 0, area) }
                        Button("向右查看") { pan(-0.3, 0, area) }
                        Button("向上查看") { pan(0, 0.3, area) }
                        Button("向下查看") { pan(0, -0.3, area) }
                    }
                }
                .onAppear { aperture = area }
                .onChange(of: area) { _, new in aperture = new }
                .onChange(of: large) { _, expanded in
                    if expanded {
                        regularViewport = viewport
                        let fit = SLRemotePreviewViewport().frame(in: area, source: sourceSize).height
                        let zoom = fit > 0 ? max(1.35, min(2.2, area.height / fit)) : 1
                        viewport = viewport.scaled(to: max(viewport.zoom, zoom),
                            at: CGPoint(x: area.width / 2, y: area.height / 2), in: area, source: sourceSize)
                    } else {
                        viewport = regularViewport ?? SLRemotePreviewViewport()
                        regularViewport = nil
                    }
                }
            }
            .frame(height: apertureHeight)

            ViewThatFits(in: .horizontal) {
                HStack { zoomButtons; Spacer(minLength: 2); fit }
                VStack(alignment: .leading) { HStack { zoomButtons }; fit }
            }
            .buttonStyle(.bordered)
        }
        .onChange(of: sourceSize) { _, _ in
            viewport = SLRemotePreviewViewport()
            regularViewport = nil
        }
    }

    @State private var aperture = CGSize.zero

    private var fit: some View {
        Button { update(SLRemotePreviewViewport()) } label: {
            Text("适屏").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityIdentifier("sl-private-view-fit")
    }

    @ViewBuilder private var zoomButtons: some View {
        Button { scale(1 / 1.3, aperture) } label: {
            Image(systemName: "minus").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("缩小画面")
        .disabled(viewport.zoom <= SLRemotePreviewViewport.minimum)
        Text("\(Int((viewport.zoom * 100).rounded()))%").monospacedDigit()
            .accessibilityLabel("当前倍率")
            .accessibilityValue("\(Int((viewport.zoom * 100).rounded()))%")
        Button { scale(1.3, aperture) } label: {
            Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("放大画面")
        .accessibilityIdentifier("sl-private-view-plus")
        .disabled(viewport.zoom >= SLRemotePreviewViewport.maximum)
    }

    private func update(_ value: SLRemotePreviewViewport) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { viewport = value }
    }
    private func scale(_ factor: CGFloat, _ area: CGSize) {
        update(viewport.scaled(to: viewport.zoom * factor,
                               at: CGPoint(x: area.width / 2, y: area.height / 2), in: area, source: sourceSize))
    }
    private func pan(_ x: CGFloat, _ y: CGFloat, _ area: CGSize) {
        update(viewport.panned(by: CGSize(width: x * area.width, height: y * area.height), in: area, source: sourceSize))
    }
    private func gesture(_ area: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.015)
            .simultaneously(with: DragGesture(minimumDistance: 8))
            .updating($moving) { value, interim, transaction in
                transaction.animation = nil
                interim = relative(value, area)
            }
            .onEnded { value in viewport = relative(value, area) }
    }
    private func relative(_ value: SimultaneousGesture<MagnifyGesture, DragGesture>.Value, _ area: CGSize) -> SLRemotePreviewViewport {
        if let pinch = value.first {
            let point = CGPoint(x: pinch.startAnchor.x * area.width, y: pinch.startAnchor.y * area.height)
            return viewport.scaled(to: viewport.zoom * pinch.magnification, at: point, in: area, source: sourceSize)
        }
        if let drag = value.second { return viewport.panned(by: drag.translation, in: area, source: sourceSize) }
        return viewport
    }
}
