import SwiftUI

/// Native private viewing is distinct from the explicitly offline zoom demonstration.
struct SLRemoteDesktopEntry: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @StateObject private var viewer = SLPrivateRemoteViewerModel()
    @State private var showsPreview = false
    @State private var large = false

    var body: some View {
        NavigationStack {
            GeometryReader { available in
                ScrollViewReader { scroll in
                    ScrollView {
                        VStack(alignment: .leading, spacing: large ? 7 : 16) {
                            if !large {
                                Image(systemName: "display")
                                    .font(.system(size: 27, weight: .medium))
                                    .frame(width: 58, height: 58)
                                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
                                    .accessibilityHidden(true)
                            }
                            if !showsPreview {
                                SLPrivateRemotePanel(viewer: viewer, large: large, apertureHeight:
                                    SLPrivateRemoteViewingLayout.apertureHeight(available: available.size.height,
                                        large: large, accessibility: typeSize.isAccessibilitySize))
                            }
                            #if DEBUG && targetEnvironment(simulator)
                            if !viewer.running, let profile = SLPrivateRemoteFixtureProfile.fromTestEnvironment() {
                                SLPrivateRemoteFixturePane(profile: profile)
                            }
                            #endif
                            if !viewer.running { offlineExample }
                        }
                        .id("sl-remote-entry-top")
                        .padding(large ? 0 : 20)
                        .background {
                            if !large {
                                RoundedRectangle(cornerRadius: 24).fill(Color(uiColor: .secondarySystemBackground))
                            }
                        }
                        .padding(.horizontal, large ? 10 : 16)
                        .padding(.vertical, large ? 5 : 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: large) { _, _ in scroll.scrollTo("sl-remote-entry-top", anchor: .top) }
                }
            }
            .navigationTitle(large ? "仅查看" : "远程电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if viewer.running && viewer.image != nil {
                        Button(large ? "退出大画面" : "大画面") {
                            large.toggle()
                        }
                        .accessibilityIdentifier("sl-private-view-large")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if viewer.running {
                        Button("断开") { viewer.disconnect("已断开") }
                            .accessibilityIdentifier("sl-private-view-toolbar-disconnect")
                    } else {
                        Button("完成") { dismiss() }
                            .accessibilityIdentifier("sl-remote-native-close")
                    }
                }
            }
            .onChange(of: viewer.running) { _, now in if !now { large = false } }
            .fullScreenCover(isPresented: $showsPreview) { SLRemotePreview() }
        }
    }

    private var offlineExample: some View {
        VStack(alignment: .leading, spacing: 16) {
            Divider()
            Button {
                showsPreview = true
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Label("体验缩放", systemImage: "viewfinder")
                        .font(.subheadline.weight(.semibold))
                    Text("只看离线示例，不连接电脑")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("sl-remote-native-example")
        }
    }
}

/// A deliberately offline example of the viewport controls.
struct SLRemotePreview: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var camera = SLRemotePreviewViewport()
    @State private var largeScreen = false
    @State private var regularCamera: SLRemotePreviewViewport?
    @GestureState private var liveCamera: SLRemotePreviewViewport?

    var body: some View {
        NavigationStack {
            GeometryReader { available in
                let metrics = layout(in: available.size, large: largeScreen)
                ScrollView {
                    Group {
                        if metrics.side {
                            HStack(alignment: .top, spacing: 18) {
                                display(metrics.aperture)
                                VStack(alignment: .leading, spacing: largeScreen ? 9 : 15) {
                                    if largeScreen { offlineBadge }
                                    else { heading }
                                    actions(metrics.aperture)
                                    if !largeScreen { footnote }
                                }.frame(width: metrics.sidebar)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: largeScreen ? 7 : 14) {
                                if largeScreen { offlineBadge }
                                else { heading }
                                display(metrics.aperture)
                                actions(metrics.aperture)
                                if !largeScreen { footnote }
                            }
                        }
                    }
                    .padding(.horizontal, metrics.gutter)
                    .padding(.vertical, largeScreen ? 6 : 12)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(largeScreen)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(largeScreen ? "退出大画面" : "大画面") {
                            switchPresentation(using: available.size)
                        }
                        .accessibilityHint(largeScreen ? "回到普通预览" : "收起说明并扩大预览区域")
                        .accessibilityIdentifier("sl-remote-preview-large")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { dismiss() }
                            .accessibilityIdentifier("sl-remote-preview-close")
                    }
                }
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("缩放示例")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private struct PreviewLayout {
        let aperture: CGSize
        let side: Bool
        let gutter: CGFloat
        let sidebar: CGFloat
    }

    private func layout(in available: CGSize, large: Bool) -> PreviewLayout {
        let side = !typeSize.isAccessibilitySize
            && available.width > max(620, available.height * 1.44)
        let gutter: CGFloat = side ? 18 : (large ? 10 : 16)
        let sidebar: CGFloat = large ? 188 : 220
        let width = max(100, available.width - gutter * 2 - (side ? sidebar + 18 : 0))
        let height: CGFloat
        if large {
            // The visible badge and zoom controls stay outside the aperture.
            // Very large type can scroll rather than losing either control.
            let controls: CGFloat = typeSize.isAccessibilitySize ? 160 : 120
            height = min(780, max(150, available.height - (side ? 15 : controls)))
        } else {
            height = min(560, max(182, available.height * (side ? 0.87 : 0.53)))
        }
        return PreviewLayout(aperture: CGSize(width: width, height: height), side: side,
                             gutter: gutter, sidebar: sidebar)
    }

    private func switchPresentation(using available: CGSize) {
        let expanded = !largeScreen
        let next: SLRemotePreviewViewport
        if expanded {
            regularCamera = camera
            let larger = layout(in: available, large: true).aperture
            let fit = SLRemotePreviewViewport().frame(in: larger).height
            let scale = fit > 0 ? max(1.35, min(2.2, larger.height / fit)) : 1
            next = camera.scaled(to: max(camera.zoom, scale),
                                 at: CGPoint(x: larger.width / 2, y: larger.height / 2), in: larger)
        } else {
            next = regularCamera ?? SLRemotePreviewViewport()
            regularCamera = nil
        }
        withAnimation(reduced ? nil : .easeOut(duration: 0.23)) {
            largeScreen = expanded
            camera = next
        }
    }

    private var offlineBadge: some View {
        Label("离线示例", systemImage: "rectangle.dashed")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.thinMaterial, in: Capsule())
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 7) {
            offlineBadge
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
