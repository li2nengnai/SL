import Combine
import SwiftUI

struct SLPrivateRemotePanel: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var viewer: SLPrivateRemoteViewerModel
    let large: Bool
    let apertureHeight: CGFloat
    let landingHeight: CGFloat
    let example: () -> Void
    @State private var devices = false
    @State private var windows = false
    @State private var landscapeFullScreen = false
    @State private var pair: SLPrivateRemotePair?
    @State private var storeIssue = false
    @State private var editingPair = false
    @State private var forgetPair = false
    @State private var pairText = ""
    @State private var code = ""
    @State private var message = ""

    private var showingInlineStage: Bool {
        (viewer.running && !windows) || viewer.inlineError != nil
    }
    private var cardSurface: Color {
        scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.118) : Color(white: 1.0)
    }
    private var cardBorder: Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
    }
    private var ribbonHeight: CGFloat {
        max(168, min(370, landingHeight - 348))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 6 : 14) {
            if editingPair {
                pairing
            } else {
                remoteSurface
                #if DEBUG && targetEnvironment(simulator)
                if !showingInlineStage && SLPrivateRemoteViewerModel.layoutFixtureAllowed {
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
        .onDisappear { disconnectOnLeave() }
        .onChange(of: scene) { _, phase in
            if phase == .active { loadPair() }
        }
        .sheet(isPresented: $windows, onDismiss: {
            if viewer.running && viewer.target == nil { viewer.disconnect("已断开") }
        }) {
            SLWindowPicker(viewer: viewer) {
                if let pair { connect(pair, windows: true) }
            }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(36)
                .presentationBackground(Color.paper)
        }
        .sheet(isPresented: $devices) {
            deviceSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(36)
                .presentationBackground(Color.paper)
        }
        .fullScreenCover(isPresented: $landscapeFullScreen) {
            SLRemoteLandscapeCover(frames: viewer.frames, reduceMotion: reduceMotion, controls: controlHooks) {
                landscapeFullScreen = false
            }
        }
        .onChange(of: viewer.running) { _, running in
            if !running { landscapeFullScreen = false }
        }
    }

    private var controlHooks: SLRemoteControlHooks {
        SLRemoteControlHooks(
            onTap: { x, y in viewer.sendTap(x: x, y: y) },
            onDoubleTap: { x, y in viewer.sendDoubleTap(x: x, y: y) },
            onRightClick: { x, y in viewer.sendRightClick(x: x, y: y) },
            onWheel: { step in viewer.sendWheel(step) },
            onKey: { key in viewer.sendKey(key) },
            onText: { text in viewer.sendText(text) },
            onLandscape: { landscapeFullScreen = true }
        )
    }

    private var remoteSurface: some View {
        VStack(alignment: .leading, spacing: large ? 6 : 14) {
            if !large {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        devicePill
                        Spacer(minLength: 8)
                        mainDisplayPill
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        devicePill
                        mainDisplayPill
                    }
                }
            }

            if showingInlineStage {
                inlineStage
            } else {
                if !viewer.status.isEmpty && pair != nil {
                    Text(viewer.status).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("sl-private-view-status")
                }
                SLRemoteRibbon(paused: devices || windows)
                    .frame(height: ribbonHeight)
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
                                    }.stroke(Color.secondary.opacity(0.65), lineWidth: 1)
                                }.accessibilityHidden(true)
                            }
                    }
                }
                .font(.custom("SongtiSC-Bold", size: 39, relativeTo: .largeTitle))
                .accessibilityElement(children: .combine)
                .padding(.leading, 6)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { actions }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 10) { actions }
                }
                .padding(.top, 6)
                if pair == nil {
                    Text(storeIssue ? "无法读取远程配对" : "尚未核对电脑")
                        .accessibilityIdentifier("sl-remote-native-unavailable")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(.leading, 6)
                        .padding(.bottom, 6)
                } else {
                    Text("仅查看 · 离开页面即断开").font(.footnote).foregroundStyle(.secondary)
                        .padding(.leading, 6)
                        .padding(.bottom, 6)
                }
            }
        }
        .buttonStyle(SoftPress())
        .disabled(windows)
    }

    private var devicePill: some View {
        Button { devices = true } label: {
            HStack(spacing: 8) {
                Image(systemName: "laptopcomputer")
                Text("我的电脑").lineLimit(1)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16).frame(minHeight: 44).slGlass(Capsule(), interactive: true)
        }
        .accessibilityIdentifier("sl-remote-device")
    }

    @ViewBuilder private var mainDisplayPill: some View {
        if let pair {
            let mainActive = (viewer.running && viewer.sessionKind == .mainDisplay)
                || (viewer.inlineError != nil && viewer.sessionKind == .mainDisplay)
            Button {
                if mainActive {
                    viewer.disconnect("已断开")
                } else {
                    if viewer.running { viewer.disconnect("") }
                    connect(pair, windows: false)
                }
            } label: {
                Group {
                    if mainActive {
                        HStack(spacing: 7) {
                            if viewer.running {
                                Circle().fill(Color.sea).frame(width: 7, height: 7)
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: "display")
                            }
                            Text("断开主屏幕").lineLimit(1)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .foregroundStyle(Color.paper)
                        .background(Color.primary, in: Capsule())
                    } else {
                        HStack(spacing: 7) {
                            Image(systemName: "display")
                            Text("查看主屏幕").lineLimit(1)
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 44)
                        .slGlass(Capsule(), interactive: true)
                    }
                }
            }
            .accessibilityIdentifier("sl-private-view-connect")
        } else {
            Label("仅查看", systemImage: "eye").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .slGlass(Capsule())
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            if let pair { connect(pair, windows: true) }
            else { clearDraft(); editingPair = true }
        } label: {
            HStack(spacing: 8) {
                Text(pair == nil ? "核对电脑" : "选择窗口")
                Image(systemName: pair == nil ? "arrow.right" : "rectangle.on.rectangle")
            }
            .font(.headline).padding(.horizontal, 24).frame(minHeight: 54)
            .foregroundStyle(Color.paper).background(Color.primary, in: Capsule())
        }
        .accessibilityIdentifier(pair == nil ? "sl-private-view-pair" : "sl-window-picker")
        Button(action: example) {
            Label("体验缩放", systemImage: "viewfinder")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 18).frame(minHeight: 50)
                .slGlass(Capsule(), interactive: true)
        }
        .accessibilityHint("只看离线示例，不连接电脑")
        .accessibilityIdentifier("sl-remote-native-example")
    }

    private var deviceSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Label("我的电脑", systemImage: "laptopcomputer").font(.title3.bold())
                    Spacer()
                    Button { devices = false } label: {
                        Text("完成")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).frame(minHeight: 40)
                            .slGlass(Capsule(), interactive: true)
                    }
                    .buttonStyle(SoftPress())
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("sl-remote-device-close")
                }
                HStack(spacing: 10) {
                    Circle()
                        .fill(viewer.running ? Color.sea : (pair != nil ? Color.secondary.opacity(0.45) : Color.secondary.opacity(0.25)))
                        .frame(width: 8, height: 8)
                    Text(viewer.running ? "当前正在查看 · 仅查看" : pair != nil ? "配对已保存 · 未连接" : storeIssue ? "无法读取远程配对" : "尚未核对电脑")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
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
                        Divider().padding(.leading, 34)
                        Button(role: .destructive) { forgetPair = true } label: {
                            Label("移除配对", systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
                        }
                    }
                }
                .padding(.horizontal, 18)
                .background(cardSurface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(cardBorder, lineWidth: 0.5))
                .buttonStyle(SoftPress())
                Text("使用 Tailscale 私网和远程专用配对，不能用「电脑更新」配对。请先在电脑开启对应共享。单窗口模式只列出允许的窗口。")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    .padding(.horizontal, 4)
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

    private var inlineStage: some View {
        VStack(alignment: .leading, spacing: large ? 5 : 12) {
            if let target = viewer.target, viewer.running, !large {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(target.app).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(target.title).font(.subheadline.weight(.medium)).lineLimit(2)
                    }
                    Spacer(minLength: 6)
                    Button { windows = true; viewer.choose(nil) } label: {
                        Text("换窗口")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16).frame(minHeight: 40)
                            .slGlass(Capsule(), interactive: true)
                    }
                    .frame(minHeight: 44)
                    .fixedSize().disabled(!viewer.hasFrame)
                }
            } else {
                HStack(spacing: 8) {
                    Label(viewer.status.isEmpty ? "配对已保存 · 未连接" : viewer.status,
                          systemImage: viewer.inlineError != nil ? "exclamationmark.circle" : (viewer.running ? "eye" : "display"))
                        .font(large ? .caption.weight(.semibold) : .footnote.weight(.medium))
                        .foregroundStyle(viewer.inlineError != nil ? Color.primary : Color.secondary)
                        .accessibilityIdentifier("sl-private-view-status")
                    Spacer(minLength: 4)
                }
            }

            if viewer.running {
                if viewer.hasFrame {
                    SLPrivateRemoteFeed(frames: viewer.frames, reduceMotion: reduceMotion,
                                        large: large, apertureHeight: apertureHeight,
                                        controls: controlHooks)
                } else {
                    connectingStage
                }
            } else if let errorText = viewer.inlineError {
                errorStage(errorText)
            }

            if !large {
                HStack(spacing: 10) {
                    Text(viewer.running ? "支持触控、键盘与横屏全屏 · 离开页面即断开" : "未连接电脑 · 可原地重试或返回待机")
                        .font(.footnote).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let pair, viewer.running && viewer.target == nil {
                        Button {
                            viewer.disconnect("")
                            connect(pair, windows: true)
                        } label: {
                            Label("选择窗口", systemImage: "rectangle.on.rectangle")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 14).frame(minHeight: 40)
                                .slGlass(Capsule(), interactive: true)
                        }
                    }
                }
            .padding(.top, 2)
            }
        }
        .buttonStyle(SoftPress())
    }

    private var connectingStage: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.regular)
            Text(viewer.status.isEmpty ? "正在连接电脑…" : viewer.status)
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("主屏幕画面将在原位显示，离开页面会自动断开。")
                .font(.footnote).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { viewer.disconnect("已断开") } label: {
                Text("取消连接")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 18).frame(minHeight: 44)
                    .slGlass(Capsule(), interactive: true)
            }
            .accessibilityIdentifier("sl-private-view-cancel-connect")
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: max(220, apertureHeight), alignment: .center)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
        .accessibilityIdentifier("sl-private-view-connecting")
    }

    private func errorStage(_ reason: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.title2.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 48, height: 48)
                .background(.primary.opacity(0.06), in: Circle())
            Text("暂时未能显示画面")
                .font(.headline)
            Text(reason)
                .font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
            HStack(spacing: 12) {
                if let pair {
                    Button {
                        let asWindows = viewer.sessionKind == .window
                        connect(pair, windows: asWindows)
                    } label: {
                        Label("重试", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 22).frame(minHeight: 46)
                            .foregroundStyle(Color.paper)
                            .background(Color.primary, in: Capsule())
                    }
                    .accessibilityIdentifier("sl-private-view-retry")
                }
                Button { viewer.clearError() } label: {
                    Text("返回待机")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18).frame(minHeight: 46)
                        .slGlass(Capsule(), interactive: true)
                }
                .accessibilityIdentifier("sl-private-view-back-idle")
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: .infinity, minHeight: max(220, apertureHeight), alignment: .center)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
        .accessibilityIdentifier("sl-private-view-error")
    }

    private func connect(_ profile: SLPrivateRemotePair, windows: Bool) {
        message = ""
        loadPair()
        if pair == profile {
            viewer.connect(profile, windows: windows)
            self.windows = windows && viewer.running
        }
    }

    private var pairing: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("核对电脑").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            Text("粘贴专用的远程配对资料，再输入电脑窗口单独显示的 12 位核对码。保存不会连接。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineSpacing(3)
            VStack(alignment: .leading, spacing: 10) {
                Text("远程配对资料").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextEditor(text: $pairText)
                    .font(.footnote.monospaced())
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 96)
                    .padding(10)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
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
                Text("12 位核对码").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, 4)
                TextField("电脑显示的 12 位核对码", text: $code)
                    .font(.body.monospaced())
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("sl-private-view-pair-code")
            }
            HStack(spacing: 12) {
                Button {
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
                } label: {
                    Text("核对并保存")
                        .font(.headline)
                        .padding(.horizontal, 22).frame(minHeight: 48)
                        .foregroundStyle(Color.paper)
                        .background(Color.primary, in: Capsule())
                }
                .accessibilityIdentifier("sl-private-view-save")
                Button { clearDraft(); editingPair = false } label: {
                    Text("取消")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18).frame(minHeight: 48)
                        .slGlass(Capsule(), interactive: true)
                }
                .accessibilityIdentifier("sl-private-view-cancel")
            }
            .buttonStyle(SoftPress())
            .padding(.top, 4)
        }
    }

    private func loadPair() {
        do { pair = try SLPrivateRemotePairStore.load(); storeIssue = false }
        catch { pair = nil; storeIssue = true }
    }
    private func clearDraft() { pairText = ""; code = ""; message = "" }
    private func disconnectOnLeave() {
        if viewer.running || viewer.inlineError != nil { viewer.disconnect("已断开") }
    }
}

private struct SLWindowPicker: View {
    @ObservedObject var viewer: SLPrivateRemoteViewerModel
    let onReconnect: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var query = ""

    private var cardSurface: Color {
        scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.118) : Color(white: 1.0)
    }
    private var cardBorder: Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text("选择窗口").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    if viewer.running { viewer.choose(nil) }
                    else { onReconnect() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 40, height: 40)
                        .slGlass(Circle(), interactive: true)
                }
                .buttonStyle(SoftPress())
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("刷新窗口列表")
                .disabled(viewer.running && viewer.choices == nil)
                Button { dismiss() } label: {
                    Text("取消")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 40)
                        .slGlass(Capsule(), interactive: true)
                }
                .buttonStyle(SoftPress())
                .frame(minHeight: 44)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let windows = viewer.choices {
                        list(windows)
                    } else if viewer.running {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(viewer.status).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
                    } else {
                        HStack(spacing: 10) {
                            Image(systemName: "wifi.exclamationmark").foregroundStyle(.secondary)
                            Text(viewer.inlineError ?? "尚未连上电脑。请先在电脑开启共享，再点右上角刷新。")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(18)
                        .background(cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(cardBorder, lineWidth: 1))
                    }
                    Text("仅查看已允许的窗口。选择最小化的窗口会将它恢复。")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("应用或窗口标题", text: $query).autocorrectionDisabled()
                    .accessibilityIdentifier("sl-window-query")
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(SoftPress())
                    .accessibilityLabel("清除搜索")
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
                    .font(.subheadline).foregroundStyle(.secondary).padding(18)
            }
            ForEach(matches) { item in
                if item.id != matches.first?.id { Divider().padding(.leading, 50) }
                Button {
                    viewer.choose(item)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "macwindow")
                            .font(.body.weight(.medium))
                            .frame(width: 34, height: 34)
                            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(item.app).font(.headline).lineLimit(1)
                                if item.minimized {
                                    Text("已最小化")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(.primary.opacity(0.07), in: Capsule())
                                }
                            }
                            Text(item.title).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }.padding(.vertical, 10).frame(minHeight: 64).contentShape(Rectangle())
                }.buttonStyle(SoftPress())
            }
        }
        .padding(.horizontal, 16)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(cardBorder, lineWidth: 0.5))
    }
}

private struct SLRemoteControlHooks {
    let onTap: (Double, Double) -> Void
    let onDoubleTap: (Double, Double) -> Void
    let onRightClick: (Double, Double) -> Void
    let onWheel: (Int) -> Void
    let onKey: (String) -> Void
    let onText: (String) -> Void
    let onLandscape: () -> Void
}

private enum SLRemoteClickKind { case left, double, right }

private struct SLPrivateRemoteFeed: View {
    @ObservedObject var frames: SLPrivateRemoteFrames
    let reduceMotion: Bool
    let large: Bool
    let apertureHeight: CGFloat
    let controls: SLRemoteControlHooks

    var body: some View {
        if let image = frames.image {
            SLPrivateRemoteCanvas(image: image, reduceMotion: reduceMotion, large: large,
                                  apertureHeight: apertureHeight, controls: controls)
        }
    }
}

private struct SLPrivateRemoteCanvas: View {
    @Environment(\.colorScheme) private var scheme
    let image: CGImage
    let reduceMotion: Bool
    let large: Bool
    let apertureHeight: CGFloat
    let controls: SLRemoteControlHooks
    @State private var regularViewport: SLRemotePreviewViewport?
    @State private var viewport = SLRemotePreviewViewport()
    @GestureState private var moving: SLRemotePreviewViewport?
    @State private var controlEnabled = true
    @State private var rightClickNext = false
    @State private var showKeyboard = false
    @State private var draftText = ""
    @State private var ripplePoint: CGPoint?
    @State private var rippleID = 0

    private var sourceSize: CGSize { CGSize(width: CGFloat(image.width), height: CGFloat(image.height)) }
    private var zoomBinding: Binding<Double> {
        Binding(
            get: { Double((moving ?? viewport).zoom) },
            set: { next in
                let center = CGPoint(x: aperture.width / 2, y: aperture.height / 2)
                viewport = viewport.scaled(to: CGFloat(next), at: center, in: aperture, source: sourceSize)
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                let area = proxy.size
                let frame = (moving ?? viewport).frame(in: area, source: sourceSize)
                let shape = RoundedRectangle(cornerRadius: large ? 12 : 18, style: .continuous)
                ZStack(alignment: .topLeading) {
                    Color(white: 0.075)
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .accessibilityHidden(true)
                    if let pt = ripplePoint {
                        Circle()
                            .stroke(Color.white.opacity(0.9), lineWidth: 2)
                            .background(Circle().fill(Color.white.opacity(0.22)))
                            .frame(width: 28, height: 28)
                            .position(pt)
                            .allowsHitTesting(false)
                    }
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1).allowsHitTesting(false) }
                .contentShape(shape)
                .simultaneousGesture(tapGesture(area))
                .simultaneousGesture(gesture(area))
                .sensoryFeedback(.impact(weight: .light), trigger: rippleID)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(controlEnabled ? "电脑画面，可轻点操控" : "电脑画面，仅查看")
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
                HStack(spacing: 6) { zoomControls; fit; landscapeButton }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) { zoomControls }
                    HStack(spacing: 8) { fit; landscapeButton }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .slGlass(Capsule(), interactive: true)
            .buttonStyle(SoftPress())

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        controlEnabled.toggle()
                        if !controlEnabled { rightClickNext = false }
                    } label: {
                        Label(controlEnabled ? "操控中" : "仅查看",
                              systemImage: controlEnabled ? "hand.tap.fill" : "eye")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 38)
                            .foregroundStyle(controlEnabled ? Color.paper : Color.primary)
                            .background(controlEnabled ? Color.primary : Color.clear, in: Capsule())
                            .slGlass(Capsule(), interactive: true)
                    }
                    .accessibilityIdentifier("sl-private-view-control-toggle")

                    if controlEnabled {
                        Button { rightClickNext.toggle() } label: {
                            Label(rightClickNext ? "点画面右键" : "右键", systemImage: "computermouse")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 13).frame(minHeight: 38)
                                .foregroundStyle(rightClickNext ? Color.paper : Color.primary)
                                .background(rightClickNext ? Color.sea : Color.clear, in: Capsule())
                                .slGlass(Capsule(), interactive: true)
                        }
                        Button { controls.onWheel(3) } label: {
                            Image(systemName: "arrow.up")
                                .font(.footnote.weight(.bold))
                                .frame(width: 38, height: 38)
                                .slGlass(Circle(), interactive: true)
                        }
                        .accessibilityLabel("向上滚动")
                        Button { controls.onWheel(-3) } label: {
                            Image(systemName: "arrow.down")
                                .font(.footnote.weight(.bold))
                                .frame(width: 38, height: 38)
                                .slGlass(Circle(), interactive: true)
                        }
                        .accessibilityLabel("向下滚动")
                        Button { showKeyboard.toggle() } label: {
                            Label("键盘", systemImage: "keyboard")
                                .font(.footnote.weight(.semibold))
                                .padding(.horizontal, 13).frame(minHeight: 38)
                                .foregroundStyle(showKeyboard ? Color.paper : Color.primary)
                                .background(showKeyboard ? Color.primary : Color.clear, in: Capsule())
                                .slGlass(Capsule(), interactive: true)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            .buttonStyle(SoftPress())

            if controlEnabled && showKeyboard {
                SLRemoteKeyboardBar(draftText: $draftText, onKey: controls.onKey, onText: controls.onText)
            }
        }
        .onChange(of: sourceSize) { _, _ in
            viewport = SLRemotePreviewViewport()
            regularViewport = nil
        }
    }

    @State private var aperture = CGSize.zero

    private var fit: some View {
        Button { update(SLRemotePreviewViewport()) } label: {
            Text("适屏").font(.footnote.weight(.semibold))
                .padding(.horizontal, 12).frame(minWidth: 44, minHeight: 38)
                .background(Color.primary.opacity(scheme == .dark ? 0.14 : 0.08), in: Capsule())
        }
        .accessibilityIdentifier("sl-private-view-fit")
    }

    private var landscapeButton: some View {
        Button { controls.onLandscape() } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.footnote.weight(.bold))
                .frame(width: 38, height: 38)
                .background(Color.primary.opacity(scheme == .dark ? 0.14 : 0.08), in: Circle())
        }
        .accessibilityLabel("横屏全屏")
        .accessibilityIdentifier("sl-private-view-landscape")
    }

    @ViewBuilder private var zoomControls: some View {
        Button { scale(1 / 1.3, aperture) } label: {
            Image(systemName: "minus").font(.footnote.weight(.bold))
                .frame(minWidth: 38, minHeight: 38)
                .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.065), in: Circle())
        }
        .accessibilityLabel("缩小画面")
        .disabled(viewport.zoom <= SLRemotePreviewViewport.minimum)
        Slider(value: zoomBinding, in: Double(SLRemotePreviewViewport.minimum)...Double(SLRemotePreviewViewport.maximum))
            .tint(Color.primary)
            .frame(minWidth: 78)
            .accessibilityLabel("缩放进度")
            .accessibilityValue("\(Int((viewport.zoom * 100).rounded()))%")
            .accessibilityIdentifier("sl-private-view-slider")
        Button { scale(1.3, aperture) } label: {
            Image(systemName: "plus").font(.footnote.weight(.bold))
                .frame(minWidth: 38, minHeight: 38)
                .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.065), in: Circle())
        }
        .accessibilityLabel("放大画面")
        .accessibilityIdentifier("sl-private-view-plus")
        .disabled(viewport.zoom >= SLRemotePreviewViewport.maximum)
    }

    private func tapGesture(_ area: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2)
            .exclusively(before: SpatialTapGesture(count: 1))
            .onEnded { value in
                guard controlEnabled else { return }
                switch value {
                case .first(let tap):
                    triggerClick(at: tap.location, in: area, kind: .double)
                case .second(let tap):
                    let kind: SLRemoteClickKind = rightClickNext ? .right : .left
                    rightClickNext = false
                    triggerClick(at: tap.location, in: area, kind: kind)
                }
            }
    }

    private func triggerClick(at point: CGPoint, in area: CGSize, kind: SLRemoteClickKind) {
        let frame = viewport.frame(in: area, source: sourceSize)
        guard frame.width > 1, frame.height > 1 else { return }
        let nx = Double((point.x - frame.minX) / frame.width)
        let ny = Double((point.y - frame.minY) / frame.height)
        guard (0...1).contains(nx), (0...1).contains(ny) else { return }
        ripplePoint = point
        rippleID += 1
        let current = rippleID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            if rippleID == current { ripplePoint = nil }
        }
        switch kind {
        case .left: controls.onTap(nx, ny)
        case .double: controls.onDoubleTap(nx, ny)
        case .right: controls.onRightClick(nx, ny)
        }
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
        if let drag = value.second, viewport.zoom > SLRemotePreviewViewport.minimum {
            return viewport.panned(by: drag.translation, in: area, source: sourceSize)
        }
        return viewport
    }
}

private struct SLRemoteKeyboardBar: View {
    @Environment(\.colorScheme) private var scheme
    @Binding var draftText: String
    let onKey: (String) -> Void
    let onText: (String) -> Void

    private let quickKeys: [(label: String, key: String)] = [
        ("回车", "Enter"), ("退格", "Backspace"), ("Esc", "Escape"), ("Tab", "Tab"),
        ("←", "Left"), ("↑", "Up"), ("↓", "Down"), ("→", "Right"), ("空格", "Space")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("输入文字发到电脑", text: $draftText)
                    .font(.subheadline)
                    .submitLabel(.send)
                    .onSubmit { sendDraft() }
                    .padding(.horizontal, 14).frame(minHeight: 40)
                    .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.06), in: Capsule())
                Button { sendDraft() } label: {
                    Text("发送")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 16).frame(minHeight: 40)
                        .foregroundStyle(Color.paper)
                        .background(Color.primary, in: Capsule())
                }
                .disabled(draftText.isEmpty)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickKeys, id: \.key) { item in
                        Button { onKey(item.key) } label: {
                            Text(item.label)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12).frame(minHeight: 34)
                                .background(Color.primary.opacity(scheme == .dark ? 0.14 : 0.08), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(10)
        .slGlass(RoundedRectangle(cornerRadius: 20, style: .continuous), interactive: true)
        .buttonStyle(SoftPress())
    }

    private func sendDraft() {
        guard !draftText.isEmpty else { return }
        let payload = draftText
        draftText = ""
        onText(payload)
    }
}

private struct SLRemoteLandscapeCover: View {
    @ObservedObject var frames: SLPrivateRemoteFrames
    let reduceMotion: Bool
    let controls: SLRemoteControlHooks
    let onClose: () -> Void
    @State private var viewport = SLRemotePreviewViewport()
    @GestureState private var moving: SLRemotePreviewViewport?
    @State private var controlEnabled = true
    @State private var rightClickNext = false
    @State private var showBar = true
    @State private var showKeyboard = false
    @State private var draftText = ""
    @State private var ripplePoint: CGPoint?
    @State private var rippleID = 0

    var body: some View {
        GeometryReader { full in
            let w = full.size.height
            let h = full.size.width
            ZStack {
                Color.black.ignoresSafeArea()
                if let image = frames.image {
                    let source = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
                    let area = CGSize(width: w, height: h)
                    let frame = (moving ?? viewport).frame(in: area, source: source)
                    ZStack(alignment: .topLeading) {
                        Color.black
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .frame(width: frame.width, height: frame.height)
                            .position(x: frame.midX, y: frame.midY)
                        if let pt = ripplePoint {
                            Circle()
                                .stroke(Color.white.opacity(0.95), lineWidth: 2)
                                .background(Circle().fill(Color.white.opacity(0.24)))
                                .frame(width: 30, height: 30)
                                .position(pt)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: w, height: h)
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        SpatialTapGesture(count: 2)
                            .exclusively(before: SpatialTapGesture(count: 1))
                            .onEnded { value in
                                guard controlEnabled else { return }
                                switch value {
                                case .first(let tap):
                                    fireClick(at: tap.location, area: area, source: source, kind: .double)
                                case .second(let tap):
                                    let kind: SLRemoteClickKind = rightClickNext ? .right : .left
                                    rightClickNext = false
                                    fireClick(at: tap.location, area: area, source: source, kind: kind)
                                }
                            }
                    )
                    .simultaneousGesture(
                        MagnifyGesture(minimumScaleDelta: 0.015)
                            .simultaneously(with: DragGesture(minimumDistance: 8))
                            .updating($moving) { value, interim, transaction in
                                transaction.animation = nil
                                interim = relative(value, area: area, source: source)
                            }
                            .onEnded { value in
                                viewport = relative(value, area: area, source: source)
                            }
                    )
                    .sensoryFeedback(.impact(weight: .light), trigger: rippleID)
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 8) {
                            if showBar && controlEnabled && showKeyboard {
                                SLRemoteKeyboardBar(draftText: $draftText, onKey: controls.onKey, onText: controls.onText)
                                    .frame(maxWidth: 520)
                            }
                            HStack(spacing: 8) {
                                if showBar {
                                    Button {
                                        controlEnabled.toggle()
                                        if !controlEnabled { rightClickNext = false }
                                    } label: {
                                        Label(controlEnabled ? "操控中" : "仅查看",
                                              systemImage: controlEnabled ? "hand.tap.fill" : "eye")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12).frame(minHeight: 36)
                                            .foregroundStyle(controlEnabled ? Color.black : Color.white)
                                            .background(controlEnabled ? Color.white : Color.white.opacity(0.16), in: Capsule())
                                    }
                                    if controlEnabled {
                                        Button { rightClickNext.toggle() } label: {
                                            Text(rightClickNext ? "点右键" : "右键")
                                                .font(.caption.weight(.semibold))
                                                .padding(.horizontal, 11).frame(minHeight: 36)
                                                .foregroundStyle(Color.white)
                                                .background(rightClickNext ? Color.sea : Color.white.opacity(0.16), in: Capsule())
                                        }
                                        Button { controls.onWheel(3) } label: {
                                            Image(systemName: "arrow.up")
                                                .font(.caption.weight(.bold)).foregroundStyle(Color.white)
                                                .frame(width: 36, height: 36)
                                                .background(Color.white.opacity(0.16), in: Circle())
                                        }
                                        Button { controls.onWheel(-3) } label: {
                                            Image(systemName: "arrow.down")
                                                .font(.caption.weight(.bold)).foregroundStyle(Color.white)
                                                .frame(width: 36, height: 36)
                                                .background(Color.white.opacity(0.16), in: Circle())
                                        }
                                        Button { showKeyboard.toggle() } label: {
                                            Image(systemName: "keyboard")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(showKeyboard ? Color.black : Color.white)
                                                .frame(width: 36, height: 36)
                                                .background(showKeyboard ? Color.white : Color.white.opacity(0.16), in: Circle())
                                        }
                                    }
                                    Button {
                                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                            viewport = SLRemotePreviewViewport()
                                        }
                                    } label: {
                                        Text("适屏")
                                            .font(.caption.weight(.semibold)).foregroundStyle(Color.white)
                                            .padding(.horizontal, 11).frame(minHeight: 36)
                                            .background(Color.white.opacity(0.16), in: Capsule())
                                    }
                                    Button { onClose() } label: {
                                        Text("退出")
                                            .font(.caption.weight(.semibold)).foregroundStyle(Color.white)
                                            .padding(.horizontal, 12).frame(minHeight: 36)
                                            .background(Color.white.opacity(0.22), in: Capsule())
                                    }
                                }
                                Button {
                                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                        showBar.toggle()
                                        if !showBar { showKeyboard = false }
                                    }
                                } label: {
                                    Image(systemName: showBar ? "chevron.down" : "slider.horizontal.3")
                                        .font(.caption.weight(.bold)).foregroundStyle(Color.white)
                                        .frame(width: 36, height: 36)
                                        .background(Color.white.opacity(0.2), in: Circle())
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .buttonStyle(SoftPress())
                        }
                        .padding(.bottom, 16)
                        .padding(.horizontal, 44)
                    }
                    .frame(width: w, height: h)
                    .rotationEffect(.degrees(90))
                    .position(x: full.size.width / 2, y: full.size.height / 2)
                }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }

    private func fireClick(at point: CGPoint, area: CGSize, source: CGSize, kind: SLRemoteClickKind) {
        let frame = viewport.frame(in: area, source: source)
        guard frame.width > 1, frame.height > 1 else { return }
        let nx = Double((point.x - frame.minX) / frame.width)
        let ny = Double((point.y - frame.minY) / frame.height)
        guard (0...1).contains(nx), (0...1).contains(ny) else { return }
        ripplePoint = point
        rippleID += 1
        let current = rippleID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            if rippleID == current { ripplePoint = nil }
        }
        switch kind {
        case .left: controls.onTap(nx, ny)
        case .double: controls.onDoubleTap(nx, ny)
        case .right: controls.onRightClick(nx, ny)
        }
    }

    private func relative(_ value: SimultaneousGesture<MagnifyGesture, DragGesture>.Value,
                          area: CGSize, source: CGSize) -> SLRemotePreviewViewport {
        if let pinch = value.first {
            let point = CGPoint(x: pinch.startAnchor.x * area.width, y: pinch.startAnchor.y * area.height)
            return viewport.scaled(to: viewport.zoom * pinch.magnification, at: point, in: area, source: source)
        }
        if let drag = value.second, viewport.zoom > SLRemotePreviewViewport.minimum {
            return viewport.panned(by: drag.translation, in: area, source: source)
        }
        return viewport
    }
}
