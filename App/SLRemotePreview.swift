import SwiftUI

/// The canvas never connects. The separate, explicit action only hands the existing URL to the system browser.
struct SLRemotePreview: View {
    let existingDesktopURL: () -> URL?
    let didOpenBrowser: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var camera = SLRemotePreviewViewport()
    @GestureState private var liveCamera: SLRemotePreviewViewport?
    @State private var openingBrowser = false
    @State private var connectionIssue: String?

    var body: some View {
        NavigationStack {
            GeometryReader { available in
                let sideBySide = !typeSize.isAccessibilitySize
                    && available.size.width > max(620, available.size.height * 1.44)
                let gutter: CGFloat = sideBySide ? 18 : 16
                let aperture = CGSize(
                    width: max(100, available.size.width - gutter * 2 - (sideBySide ? 238 : 0)),
                    height: min(560, max(182, available.size.height * (sideBySide ? 0.87 : 0.53)))
                )
                ScrollView {
                    Group {
                        if sideBySide {
                            HStack(alignment: .top, spacing: 18) {
                                display(aperture)
                                VStack(alignment: .leading, spacing: 15) {
                                    heading
                                    actions(aperture)
                                    footnote
                                    connectButton
                                }.frame(width: 220)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                heading
                                display(aperture)
                                actions(aperture)
                                footnote
                                connectButton
                            }
                        }
                    }
                    .padding(.horizontal, gutter)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("远程电脑")
            .navigationBarTitleDisplayMode(.inline)
            .alert("电脑连接", isPresented: Binding(
                get: { connectionIssue != nil },
                set: { if !$0 { connectionIssue = nil } }
            )) {
                Button("知道了", role: .cancel) { connectionIssue = nil }
            } message: {
                Text(connectionIssue ?? "")
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("sl-remote-preview-close")
                }
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("离线示例", systemImage: "rectangle.dashed")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.thinMaterial, in: Capsule())
            Text("先看看画面")
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("这是离线示例。查看预览不会连接你的电脑。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footnote: some View {
        Text("双指缩放，放大后拖动画面。「适屏」回到完整画面。")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectButton: some View {
        Button(action: openExistingRemote) {
            HStack(spacing: 10) {
                Image(systemName: "display").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("连接我的电脑").font(.subheadline.weight(.semibold))
                    Text("在系统浏览器打开").font(.caption).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.bordered)
        .disabled(openingBrowser)
        .accessibilityHint("使用你原来配对的电脑。只有点这个按钮才会打开浏览器")
        .accessibilityIdentifier("sl-remote-preview-connect")
    }

    private func openExistingRemote() {
        guard !openingBrowser else { return }
        guard let url = existingDesktopURL() else {
            connectionIssue = "请先在设置的「电脑更新」中配对，再在电脑上开启共享。"
            return
        }
        openingBrowser = true
        openURL(url) { opened in
            openingBrowser = false
            if opened { didOpenBrowser() }
            else { connectionIssue = "没能打开浏览器。请确认手机的 Tailscale 已连接，且电脑端已开启共享。" }
        }
    }

    private func display(_ aperture: CGSize) -> some View {
        let frame = (liveCamera ?? camera).frame(in: aperture)
        let clip = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return ZStack(alignment: .topLeading) {
            clip.fill(Color(red: 0.065, green: 0.080, blue: 0.089))
            SLSyntheticRemoteDesk()
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .accessibilityHidden(true)
        }
        .frame(width: aperture.width, height: aperture.height)
        .clipShape(clip)
        .overlay { clip.strokeBorder(.white.opacity(0.16), lineWidth: 1).allowsHitTesting(false) }
        .contentShape(clip)
        .highPriorityGesture(viewGesture(aperture))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("离线示例桌面")
        .accessibilityValue(zoomText)
        .accessibilityIdentifier("sl-remote-preview-canvas")
        .accessibilityActions {
            if camera.zoom > SLRemotePreviewViewport.minimum {
                Button("查看左侧") { settle(camera.panned(by: CGSize(width: aperture.width / 3, height: 0), in: aperture)) }
                Button("查看右侧") { settle(camera.panned(by: CGSize(width: -aperture.width / 3, height: 0), in: aperture)) }
                Button("查看上方") { settle(camera.panned(by: CGSize(width: 0, height: aperture.height / 3), in: aperture)) }
                Button("查看下方") { settle(camera.panned(by: CGSize(width: 0, height: -aperture.height / 3), in: aperture)) }
            }
        }
    }

    private var zoomText: String {
        "\(Int(((liveCamera ?? camera).zoom * 100).rounded()))%"
    }

    private func actions(_ aperture: CGSize) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 7) { zoomControls(aperture); Spacer(minLength: 4); fitButton }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) { zoomControls(aperture) }
                fitButton
            }
        }
        .padding(7)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func zoomControls(_ aperture: CGSize) -> some View {
        Button { step(1 / 1.3, aperture: aperture) } label: {
            Image(systemName: "minus").frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("缩小画面")
        .accessibilityIdentifier("sl-remote-preview-minus")
        .disabled(camera.zoom <= SLRemotePreviewViewport.minimum)

        Text(zoomText)
            .font(.subheadline.monospacedDigit().weight(.medium))
            .frame(minWidth: 42, minHeight: 44)
            .accessibilityLabel("当前倍率")
            .accessibilityValue(zoomText)
            .accessibilityIdentifier("sl-remote-preview-percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(1.3, aperture: aperture)
                case .decrement: step(1 / 1.3, aperture: aperture)
                @unknown default: break
                }
            }

        Button { step(1.3, aperture: aperture) } label: {
            Image(systemName: "plus").frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("放大画面")
        .accessibilityIdentifier("sl-remote-preview-plus")
        .disabled(camera.zoom >= SLRemotePreviewViewport.maximum)
    }

    private var fitButton: some View {
        Button {
            settle(SLRemotePreviewViewport())
        } label: {
            Text("适屏").font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityHint("还原为完整的居中画面")
        .accessibilityIdentifier("sl-remote-preview-fit")
    }

    private func step(_ factor: CGFloat, aperture: CGSize) {
        let center = CGPoint(x: aperture.width / 2, y: aperture.height / 2)
        settle(camera.scaled(to: camera.zoom * factor, at: center, in: aperture))
    }

    private func settle(_ next: SLRemotePreviewViewport) {
        withAnimation(reduced ? nil : .easeOut(duration: 0.20)) { camera = next }
    }

    private func viewGesture(_ aperture: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.015)
            .simultaneously(with: DragGesture(minimumDistance: 8, coordinateSpace: .local))
            .updating($liveCamera) { value, current, transaction in
                transaction.animation = nil
                current = relative(value, aperture: aperture)
            }
            .onEnded { value in
                camera = relative(value, aperture: aperture)
            }
    }

    private func relative(_ value: SimultaneousGesture<MagnifyGesture, DragGesture>.Value,
                          aperture: CGSize) -> SLRemotePreviewViewport {
        if let pinch = value.first {
            let point = CGPoint(x: pinch.startAnchor.x * aperture.width, y: pinch.startAnchor.y * aperture.height)
            return camera.scaled(to: camera.zoom * pinch.magnification, at: point, in: aperture)
        }
        if let drag = value.second, camera.zoom > SLRemotePreviewViewport.minimum {
            return camera.panned(by: drag.translation, in: aperture)
        }
        return camera
    }
}

private struct SLSyntheticRemoteDesk: View {
    private let dark = Color(red: 0.10, green: 0.14, blue: 0.16)
    private let mint = Color(red: 0.64, green: 0.86, blue: 0.77)
    private let ink = Color(red: 0.89, green: 0.92, blue: 0.88)
    private let smoke = Color(red: 0.53, green: 0.63, blue: 0.63)
    private let warm = Color(red: 0.88, green: 0.74, blue: 0.53)

    var body: some View {
        Canvas(opaque: true, rendersAsynchronously: false) { incoming, size in
            let base = SLRemotePreviewViewport.sourceSize
            var context = incoming
            context.scaleBy(x: size.width / base.width, y: size.height / base.height)
            let workspace = Color(red: 0.13, green: 0.19, blue: 0.21)
            block(context, 0, 0, 960, 600, 0, workspace)
            block(context, 0, 0, 960, 47, 0, dark)
            title(context, "SL / 工作台", 24, 24, 17, color: ink)
            title(context, "离线样张  /  01", 770, 24, 15, color: mint)
            block(context, 24, 73, 166, 459, 14, dark)
            title(context, "工作目录", 40, 103, 15, color: smoke)
            for (index, titleText) in ["预览样稿", "组件布局", "动效记录", "素材索引"].enumerated() {
                let y = 132 + Double(index) * 47
                if index == 0 { block(context, 34, y, 146, 34, 8, mint.opacity(0.15)) }
                title(context, titleText, 47, y+17, 15, color: index == 0 ? mint : smoke)
            }
            block(context, 207, 73, 724, 459, 14, dark)
            block(context, 219, 85, 700, 35, 8, .white.opacity(0.07))
            title(context, "ScreenPreview.swift", 235, 102, 16, color: ink, mono: true)
            title(context, "READ ONLY", 793, 102, 13, color: warm, mono: true)
            let sample = ["// Synthetic workspace. No live computer.",
                          "struct QuietWorkspace {", "    let title = \"随心变换\"",
                          "    let scene = \"静置的设计工作台\"", "    let status = \"只是示例\"", "}"]
            for (index, line) in sample.enumerated() {
                let y = 165 + Double(index) * 43
                if index == 2 { block(context, 223, y-17, 690, 34, 7, .white.opacity(0.07)) }
                title(context, String(index+1), 240, y, 15, color: smoke, mono: true)
                title(context, line, 280, y, 21, color: index == 0 ? smoke : index == 2 ? warm : ink, mono: true)
            }
            block(context, 24, 548, 907, 31, 9, dark)
            title(context, "只读 · 不连接设备", 43, 563, 15, color: mint)
            title(context, "SL  VISUAL SAMPLE", 741, 563, 15, color: smoke, mono: true)
        }
    }

    private func block(_ context: GraphicsContext, _ x: Double, _ y: Double,
                       _ w: Double, _ h: Double, _ radius: Double, _ color: Color) {
        let rect = CGRect(x: x, y: y, width: w, height: h)
        context.fill(Path(roundedRect: rect, cornerRadius: radius), with: .color(color))
    }

    private func title(_ context: GraphicsContext, _ caption: String, _ x: Double, _ y: Double,
                       _ size: Double, color: Color, mono: Bool = false) {
        let text = Text(verbatim: caption)
            .font(.system(size: size, weight: .medium, design: mono ? .monospaced : .default))
            .foregroundColor(color)
        context.draw(text, at: CGPoint(x: x, y: y), anchor: .leading)
    }
}
