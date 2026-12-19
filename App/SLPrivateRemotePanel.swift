import Combine
import SwiftUI
import UIKit

struct SLPrivateRemotePanel: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var viewer: SLPrivateRemoteViewerModel
    let large: Bool
    let apertureHeight: CGFloat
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
            } else if pair != nil || viewer.running {
                livePanel(pair)
            } else {
                Text(storeIssue ? "无法读取远程配对" : "尚未核对电脑")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("sl-remote-native-unavailable")
                Text("只通过你的 Tailscale 私网查看。先在电脑上准备远程配对资料；原来的「电脑更新」配对不通用。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("核对电脑") { clearDraft(); editingPair = true }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("sl-private-view-pair")
                    .frame(minHeight: 44)
                #if DEBUG && targetEnvironment(simulator)
                if SLPrivateRemoteViewerModel.layoutFixtureAllowed {
                    Button("显示合成画面") { viewer.showLayoutFixture() }
                        .accessibilityIdentifier("sl-private-view-canvas-fixture")
                        .frame(minHeight: 44)
                }
                #endif
                if storeIssue {
                    Button("移除无法读取的配对", role: .destructive) { forgetPair = true }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                }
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
        .confirmationDialog("移除本机远程配对？", isPresented: $forgetPair, titleVisibility: .visible) {
            Button("移除", role: .destructive) {
                viewer.disconnect()
                do {
                    try SLPrivateRemotePairStore.remove()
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

    private func livePanel(_ profile: SLPrivateRemotePair?) -> some View {
        VStack(alignment: .leading, spacing: large ? 4 : 10) {
            if !large {
                Text("远程查看").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            }
            Label(viewer.status.isEmpty ? "配对已保存 · 未连接" : viewer.status,
                  systemImage: viewer.running ? "eye" : "display")
                .font(large ? .caption.weight(.semibold) : .subheadline)
                .accessibilityIdentifier("sl-private-view-status")
            if scene == .active, viewer.running {
                if let choices = viewer.choices {
                    SLWindowPicker(windows: choices, choose: viewer.choose)
                } else if let target = viewer.target, !large {
                    HStack {
                        Text(target.title).font(.subheadline).lineLimit(2)
                        Spacer()
                        Button("换窗口") { viewer.choose(nil) }
                            .frame(minHeight: 44).fixedSize().disabled(viewer.image == nil)
                    }
                }
                SLPrivateRemoteFeed(frames: viewer.frames, reduceMotion: reduceMotion,
                                    large: large, apertureHeight: apertureHeight)
            }
            if !viewer.running, let profile {
                Button("连接电脑 · 仅查看") { connect(profile, windows: false) }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("sl-private-view-connect")
                .frame(minHeight: 44)
                Button("选择电脑窗口", systemImage: "macwindow") { connect(profile, windows: true) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("sl-window-picker")
                    .frame(minHeight: 44)
                Text("需要电脑端开启单窗口共享。只列出已允许的窗口，点选会恢复最小化的窗口。")
                    .font(.footnote).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack { pairChanges }
                    VStack(alignment: .leading) { pairChanges }
                }
                Text("连接前，先在电脑上打开共享。手机离开这一页或切到后台会断开，不会自动重连。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func connect(_ profile: SLPrivateRemotePair, windows: Bool) {
        message = ""
        guard scene == .active else { return }
        loadPair()
        if pair == profile { viewer.connect(profile, windows: windows) }
    }

    @ViewBuilder private var pairChanges: some View {
        Button("重新核对") { clearDraft(); editingPair = true }
            .frame(minHeight: 44)
        Button("移除配对", role: .destructive) { forgetPair = true }
            .frame(minHeight: 44)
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
    }
}

private struct SLWindowPicker: View {
    let windows: [SLWindowTarget]
    let choose: (SLWindowTarget?) -> Void
    @State private var query = ""

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = windows.filter {
            term.isEmpty || $0.app.localizedCaseInsensitiveContains(term) || $0.title.localizedCaseInsensitiveContains(term)
        }
        HStack {
            TextField("应用或窗口标题", text: $query).textFieldStyle(.roundedBorder)
                .autocorrectionDisabled().accessibilityIdentifier("sl-window-query")
            Button { choose(nil) } label: {
                Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
            }.accessibilityLabel("刷新窗口列表")
        }
        if matches.isEmpty {
            Text(windows.isEmpty ? "没有可用窗口。请在电脑上选择要共享的窗口后刷新。" : "没有匹配的窗口")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        ForEach(matches) { item in
            Button { choose(item) } label: {
                HStack(spacing: 12) {
                    Image(systemName: "macwindow").accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.app).font(.subheadline.weight(.semibold))
                        Text(item.title).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        if item.minimized { Text("已最小化").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }.frame(minHeight: 48).contentShape(Rectangle())
            }.buttonStyle(SoftPress())
        }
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
