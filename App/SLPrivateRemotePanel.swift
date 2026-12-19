import Combine
import SwiftUI
import UIKit

struct SLPrivateRemotePanel: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var viewer = SLPrivateRemoteViewerModel()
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
            } else if let pair {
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

    private func livePanel(_ profile: SLPrivateRemotePair) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("远程查看").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(viewer.status.isEmpty ? "配对已保存 · 未连接" : viewer.status)
                .font(.subheadline)
                .accessibilityIdentifier("sl-private-view-status")
            if scene == .active, viewer.running, let image = viewer.image {
                SLPrivateRemoteCanvas(image: image, reduceMotion: reduceMotion)
                    .accessibilityIdentifier("sl-private-view-image")
            }
            Button(viewer.running ? "断开连接" : "连接电脑 · 仅查看") {
                message = ""
                if viewer.running { viewer.disconnect("已断开") }
                else if scene == .active {
                    // Re-read the verified pair so a stale state cannot launch after reset.
                    loadPair()
                    if pair == profile { viewer.connect(profile) }
                }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("sl-private-view-connect")
            .frame(minHeight: 44)
            if !viewer.running {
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

private struct SLPrivateRemoteCanvas: View {
    let image: CGImage
    let reduceMotion: Bool
    @State private var viewport = SLRemotePreviewViewport()
    @GestureState private var moving: SLRemotePreviewViewport?

    private var sourceSize: CGSize { CGSize(width: CGFloat(image.width), height: CGFloat(image.height)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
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
                .accessibilityValue("\(Int(viewport.zoom * 100))%")
                .accessibilityActions {
                    if viewport.zoom > 1 {
                        Button("向左查看") { pan(0.3, 0, area) }
                        Button("向右查看") { pan(-0.3, 0, area) }
                        Button("向上查看") { pan(0, 0.3, area) }
                        Button("向下查看") { pan(0, -0.3, area) }
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    HStack(spacing: 4) {
                        Button { scale(1 / 1.3, area) } label: { Image(systemName: "minus").frame(minWidth: 44, minHeight: 44) }
                            .accessibilityLabel("缩小画面")
                        Button { scale(1.3, area) } label: { Image(systemName: "plus").frame(minWidth: 44, minHeight: 44) }
                            .accessibilityLabel("放大画面")
                        Button("适屏") { update(SLRemotePreviewViewport()) }.frame(minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .padding(5).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding(8)
                }
            }
            .frame(height: 310)
        }
        .onChange(of: sourceSize) { _, _ in viewport = SLRemotePreviewViewport() }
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
