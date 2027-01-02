import SwiftUI
import UserNotifications

final class SLNotifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var target: String?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        SLOrientationLocker.supportedOrientations
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let slot = response.notification.request.content.userInfo["slot"] as? String,
              RemoteAgentSlot.defaults.contains(where: { $0.slot == slot }) else { return }
        await MainActor.run { self.target = slot }
    }

    static func notifyReview(slot: String, name: String) {
        guard UserDefaults.standard.bool(forKey: "slReviewAlerts") else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(name) 待查看"
        content.body = "输出已暂停，轻点打开对应窗口。"
        content.userInfo = ["slot": slot]
        let request = UNNotificationRequest(identifier: "sl.review.\(slot)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    static func clearReviews() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: RemoteAgentSlot.defaults.map { "sl.review.\($0.slot)" })
    }
}

@main
struct SLApp: App {
    @UIApplicationDelegateAdaptor(SLNotifications.self) private var notifications
    @StateObject private var desk = Desk()
    @StateObject private var learning = Learning()

    init() {
        SLArchiveMetalContext.kickOffBackgroundCompile()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.environment["SL_CHECK_WIDGET"] == "dispatch" {
                    let sample = SLActivityAttributes.ContentState(
                        phase: .viewing, connectionState: "只看", agentName: "Codex",
                        taskProgress: 1, statusDetail: "", slotId: "codex",
                        dispatches: [
                            SLDispatch(id: "gemini", name: "Gemini", status: .review),
                            SLDispatch(id: "codex", name: "Codex", status: .running),
                            SLDispatch(id: "dsh", name: "DSH", status: .sending),
                            SLDispatch(id: "doubao", name: "豆包", status: .done)
                        ])
                    VStack(spacing: 32) {
                        SLDispatchView(state: sample, stale: false, lockScreen: false)
                        SLDispatchView(state: sample, stale: false, lockScreen: true)
                        SLDispatchView(state: sample, stale: true, lockScreen: true)
                    }
                    .padding(20)
                    .frame(maxHeight: .infinity)
                    .background { Sky(active: true, live: false, speed: desk.data.speed).ignoresSafeArea() }
                } else if ProcessInfo.processInfo.environment["SL_CHECK_WIDGET"] == "yes" {
                    SLAgentQuickWidgetView(date: .now, snapshot: nil)
                        .frame(width: 320, height: 140)
                        .padding()
                        .background { Sky(active: true, live: false, speed: desk.data.speed) }
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                } else if let path = ProcessInfo.processInfo.environment["SL_CHECK_PATH"],
                          !path.isEmpty, desk.data.tool(path)?.kind == .study {
                    StudyView(start: path)
                } else {
                    Home()
                }
                #else
                Home()
                #endif
            }
                .environmentObject(desk)
                .environmentObject(learning)
                .preferredColorScheme(desk.data.appearance == 0 ? nil : desk.data.appearance == 1 ? .light : .dark)
                .environment(\.locale, Locale(identifier: "zh_Hans_CN"))
                .tint(.primary)
        }
    }
}

enum Page: String, Identifiable {
    case recent = "最近", options = "空间设置", library = "资料库", spaces = "全部空间", add = "添加到桌面", primary = "主按钮"
    var id: String { rawValue }
}

struct Home: View {
    @EnvironmentObject private var notifications: SLNotifications
    @EnvironmentObject private var desk: Desk
    @EnvironmentObject private var learning: Learning
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var tyndall = SLTyndallField()
    @State private var tiltSensor = SLTiltSensor()
    @AppStorage("sl.skyContrast") private var skyContrast = 0.65
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @GestureState private var steeringLight = false
    @GestureState private var trackingMainActionTouch = false
    @StateObject private var remoteClient = RemoteClient()
    @State private var page: Page?
    @State private var editor: Tool?
    @State private var pending: Tool?
    @State private var study: Tool?
    @State private var editing = false
    @State private var graph = false
    @State private var remote = false
    @State private var remoteTargetSlot: String?
    @State private var remotePullClipboard = false
    @State private var remoteLinkNonce = 0
    @State private var deferredRemoteLink: (slot: String?, pullClipboard: Bool)?
    @State private var panelEditingTool = false
    @State private var draggingPinID: String?
    @State private var layoutBeforeEdit: Space?
    @State private var studio = false
    @State private var pendingStudio = false
    @State private var pendingRemoteAfterStudio = false
    @State private var headerHeight: CGFloat = 0
    @State private var footerHeight: CGFloat = 0
    @State private var mainActionFrame: CGRect = .zero
    @State private var rootGlobalFrame: CGRect = .zero
    @State private var hallStageGlobalFrame: CGRect = .zero
    @State private var rootViewportHeight: CGFloat = 852
    @State private var studyLaunch = SLStudyLaunchSession()
    @StateObject private var launchController = SLStudyLaunchController()
    @State private var morphSnapshotCache: SLStudyHallSnapshot?
    @State private var morphSnapshotStamp: SLStudyHallProgressStamp?
    @State private var transientHallOriginSpaceID: String?
    @State private var mainActionLongPressTask: Task<Void, Never>?
    @State private var lastPullSampleTime: Date?
    @State private var lastPullSampleValue: CGFloat = 0
    @State private var smoothedUpwardVelocity: CGFloat = 0
    @State private var showUniversalPanel = false
    @State private var showQuickNewSpaceAlert = false
    @State private var quickNewSpaceName = ""
    @Namespace private var archiveZoomNamespace
    @State private var studyNavPath: [String] = []
    @State private var learnHallFocusedIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    @State private var learnHallSubjectFilter: Int = 0
    @State private var learnHallIsInspecting = false
    @State private var hallScrollToTopNonce = 0
    private let showStudyModules = true
    private let showMathLab = true

    private var active: Space { desk.data.active }
    /// True when the Hall is presented transiently (pull-up or Library `/` from a non-learn space).
    private var isTransientStudyHall: Bool { transientHallOriginSpaceID != nil }
    /// True when the user explicitly selected `learn` (`专升本`) space on Home (not editing desktop pins).
    private var isPermanentLearnHall: Bool {
        transientHallOriginSpaceID == nil && !launchController.isMorphActive && active.id == "learn" && !editing
    }
    /// True whenever the single hosted Study Hall is fully settled and visible (either transient or permanent).
    private var isStudyHallVisible: Bool {
        (isTransientStudyHall || isPermanentLearnHall) && !launchController.isMorphActive
    }
    /// True whenever the single hosted Study Hall should be mounted (settled or actively morphing; never on ordinary main-action tap).
    private var isStudyHallMounted: Bool {
        isTransientStudyHall || isPermanentLearnHall || launchController.isMorphActive
    }
    private var isStudyNavActive: Bool { !studyNavPath.isEmpty }
    private var visibleSpaces: [Space] {
        desk.data.visibleSpaces(showStudyModules: showStudyModules)
    }
    private func isToolVisible(_ tool: Tool) -> Bool {
        tool.isVisible(showStudyModules: showStudyModules, showMathLab: showMathLab)
    }
    private var visiblePins: [Pin] {
        active.pins.filter { pin in
            guard let item = desk.data.tool(pin.id) else { return false }
            return isToolVisible(item)
        }
    }
    private var resolvedMainAction: SLResolvedMainAction {
        SLMainActionResolver.resolve(
            space: active,
            library: desk.data,
            learning: learning,
            remoteStage: remoteClient.stage,
            showStudyModules: showStudyModules,
            showMathLab: showMathLab
        )
    }
    private func coreActions(for space: Space) -> [SLCoreActionSpec] {
        SLMainActionResolver.coreActions(
            for: space,
            library: desk.data,
            learning: learning,
            remoteStage: remoteClient.stage,
            showStudyModules: showStudyModules,
            showMathLab: showMathLab
        )
    }
    private var pullExitFade: CGFloat {
        guard launchController.isMorphActive else { return 0 }
        return SLStudyLaunchGeometry.smoothstep(edge0: 0.08, edge1: 0.42, x: launchController.morphProgress)
    }
    private var meadowHandoff: CGFloat {
        guard launchController.isMorphActive, launchController.hasPresentedMorphFrame else { return 0 }
        return SLStudyLaunchGeometry.smoothstep(edge0: 0.02, edge1: 0.16, x: launchController.morphProgress)
    }

    private var meadowOffset: CGSize {
        guard launchController.isMorphActive, !reduce, meadowHandoff < 1 else { return .zero }
        let stage = localHallStageRect
        let pose = SLGlassArchiveProjection.pose(
            index: learnHallFocusedIndex, q: Double(learnHallFocusedIndex),
            stageWidth: stage.width, stageHeight: stage.height
        )
        let button = localMainActionRect
        let state = SLStudyLaunchMorphMath.evaluate(
            progress: launchController.morphProgress, buttonRect: button,
            targetCenter: CGPoint(x: stage.minX + pose.centerX, y: stage.minY + pose.centerY),
            stageScaleB: pose.scaleB, viewportHeight: rootViewportSize.height, reduceMotion: false
        )
        guard !state.usedReducedMotionPath else { return .zero }
        return CGSize(width: state.center.x - button.midX, height: state.center.y - button.midY)
    }
    private var rootViewportSize: CGSize {
        if rootGlobalFrame.width > 100 && rootGlobalFrame.height > 100 {
            return rootGlobalFrame.size
        }
        return CGSize(width: 393, height: max(480, rootViewportHeight))
    }
    private var localMainActionRect: CGRect {
        guard !mainActionFrame.isEmpty else {
            let sz = rootViewportSize
            return CGRect(x: 21, y: max(0, sz.height - 96), width: max(120, sz.width - 108), height: 54)
        }
        return mainActionFrame.offsetBy(dx: -rootGlobalFrame.minX, dy: -rootGlobalFrame.minY)
    }
    private var localHallStageRect: CGRect {
        if !hallStageGlobalFrame.isEmpty && !rootGlobalFrame.isEmpty {
            return hallStageGlobalFrame.offsetBy(dx: -rootGlobalFrame.minX, dy: -rootGlobalFrame.minY)
        }
        let sz = rootViewportSize
        let topSafeGuess: CGFloat = rootGlobalFrame.minY > 1 ? 0 : 59
        let topChromeH: CGFloat = 48
        let availH = max(320, sz.height - topSafeGuess - topChromeH)
        let hallHeaderH = max(48, availH * 0.105)
        let stageH = max(208, min(sz.width * 0.91, availH * 0.51))
        return CGRect(x: 0, y: topSafeGuess + topChromeH + hallHeaderH, width: sz.width, height: stageH)
    }

    @discardableResult
    private func refreshMorphSnapshotIfNeeded() -> SLStudyHallSnapshot {
        let day = Int(Calendar.current.startOfDay(for: .now).timeIntervalSinceReferenceDate)
        let stamp = SLStudyHallProgressStamp(from: learning, subjectFilter: learnHallSubjectFilter, dayStamp: day)
        if let cached = morphSnapshotCache, morphSnapshotStamp == stamp {
            return cached
        }
        let snap = SLStudyHallSnapshot.capture(from: learning, subjectFilter: learnHallSubjectFilter)
        morphSnapshotCache = snap
        morphSnapshotStamp = stamp
        return snap
    }

    private var activeMorphItems: [SLGlassArchiveItem] {
        if let cached = morphSnapshotCache, cached.subjectFilter == learnHallSubjectFilter {
            return cached.items
        }
        return SLStudyHallSnapshot.capture(from: learning, subjectFilter: learnHallSubjectFilter).items
    }
    private var canTrackMainActionGesture: Bool {
        !editing && homeActive && !showUniversalPanel && !showQuickNewSpaceAlert && scenePhase == .active && !mainActionFrame.isEmpty
    }
    private var pullDestinationSpaceID: String? {
        SLStudyLaunchGeometry.pullDestinationSpaceID(activeSpaceID: active.id, visibleSpaces: visibleSpaces)
    }
    private var canPullUpToStudyHall: Bool {
        canTrackMainActionGesture && pullDestinationSpaceID != nil
    }
    private func isMainActionLaunchStart(_ point: CGPoint) -> Bool {
        canTrackMainActionGesture && SLStudyLaunchGeometry.capsuleContains(point, in: mainActionFrame)
    }
    private var homeForegroundHidden: Bool { page != nil || editor != nil }
    private var homeActive: Bool {
        page == nil && editor == nil && study == nil && !graph && !remote && !studio && !isTransientStudyHall && !isStudyNavActive
    }
    private var motion: Animation? { reduce ? nil : .spring(duration: 0.36, bounce: 0.16) }
    private var beamRunning: Bool {
        homeActive && !isStudyHallVisible && desk.problem == nil && desk.data.motion && !reduce && scenePhase == .active
    }
    /// Light ink once the sky is pressed down far enough; deep ink over bright morning mist.
    private var skyInk: SLSkyInk { SLSkyInk(light: scheme == .dark || skyContrast >= 0.5) }
    private var effectiveHomeScheme: ColorScheme { isStudyHallVisible ? scheme : (skyInk.light ? .dark : scheme) }
    private var effectiveHomeSkyInk: SLSkyInk { isStudyHallVisible ? SLSkyInk(light: scheme == .dark) : skyInk }

    var body: some View {
        NavigationStack(path: $studyNavPath) {
            homeRootScene
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: String.self) { route in
                    StudyPage(
                        route: route,
                        onNavigate: { next in
                            studyNavPath.append(next)
                        },
                        hallFocusedIndex: $learnHallFocusedIndex,
                        hallSubjectFilter: $learnHallSubjectFilter,
                        zoomNamespace: archiveZoomNamespace
                    )
                    .toolbar(.visible, for: .navigationBar)
                    .modifier(
                        SLStudyZoomDestinationModifier(
                            route: route,
                            namespace: archiveZoomNamespace,
                            enabled: !reduce && SLStudyHallSnapshot.isArchiveRoute(route)
                        )
                    )
                }
        }
        .alert("学习记录", isPresented: Binding(
            get: { study == nil && learning.storageError != nil },
            set: { if !$0 { learning.storageError = nil } }
        )) {
            Button("好") {}
        } message: { Text(learning.storageError ?? "") }
    }

    private var homeRootScene: some View {
        let morphActive = launchController.isMorphActive
        let morphP = launchController.morphProgress
        let morphTopBarOpacity: Double = morphActive
            ? Double(SLStudyLaunchGeometry.smoothstep(edge0: 0.70, edge1: 0.92, x: morphP))
            : 1.0
        let morphDetailReveal = SLStudyLaunchGeometry.smoothstep(edge0: 0.72, edge1: 1.00, x: morphP)
        let morphDetailOpacity: Double = morphActive ? Double(morphDetailReveal) : 1.0
        let morphDetailOffsetY: CGFloat = (morphActive && !reduce) ? (12.0 * (1.0 - morphDetailReveal)) : 0.0
        let hallPreLayoutOnly = (!isTransientStudyHall && !isPermanentLearnHall && !morphActive)

        return ZStack {
            if !isPermanentLearnHall {
                desktopHomeLayer
                    .opacity(isStudyHallVisible ? 0 : 1)
                    .allowsHitTesting(!isStudyHallVisible && !morphActive && !homeForegroundHidden && !showUniversalPanel)
                    .accessibilityHidden(isStudyHallVisible || morphActive || homeForegroundHidden || showUniversalPanel)
            }

            if morphActive {
                SLStudyLaunchCapsuleBridge(
                    items: activeMorphItems,
                    focusIndex: learnHallFocusedIndex,
                    buttonRectInRoot: localMainActionRect,
                    stageRectInRoot: localHallStageRect,
                    rootViewportSize: rootViewportSize,
                    morphProgress: morphP,
                    title: resolvedMainAction.title,
                    icon: resolvedMainAction.icon,
                    lowPower: lowPower,
                    isFirstHandoffFrame: !launchController.hasPresentedMorphFrame,
                    onPresented: {
                        launchController.markMorphFramePresented()
                    }
                )
                .opacity(Double(meadowHandoff))
                .zIndex(12)
            }

            if isStudyHallMounted {
                unifiedStudyHallLayer(
                    morphOverlayMode: morphActive,
                    morphTopBarOpacity: hallPreLayoutOnly ? 0.0 : morphTopBarOpacity,
                    morphDetailOpacity: hallPreLayoutOnly ? 0.0 : morphDetailOpacity,
                    morphDetailOffsetY: morphDetailOffsetY,
                    isRenderingActive: isStudyHallVisible
                        && !homeForegroundHidden && !showUniversalPanel && !isStudyNavActive
                        && !remote && !studio && study == nil && !graph
                )
                .opacity(hallPreLayoutOnly || page == .spaces ? 0 : 1)
                .allowsHitTesting(isStudyHallVisible && !homeForegroundHidden && !showUniversalPanel)
                .accessibilityHidden(!isStudyHallVisible || homeForegroundHidden || showUniversalPanel)
                .zIndex(14)
            }

            if let selected = page {
                Panel(start: selected, choose: { item in
                    pending = item
                    closePanel()
                }, edit: {
                    closePanel()
                    beginEdit()
                }, openStudio: {
                    pendingStudio = true
                    closePanel()
                }, close: closePanel, editingTool: $panelEditingTool)
                .environmentObject(remoteClient)
                .environment(\.colorScheme, selected == .options && skyInk.light && !isStudyHallVisible ? .dark : scheme)
                .background {
                    if isStudyHallVisible {
                        // Shield the panel's glass, including its header, from the paused Metal drawable.
                        ZStack {
                            scheme == .dark ? SLPalette.charcoal : SLPalette.paper
                            RadialGradient(colors: [SLPalette.mistCyan(for: scheme).opacity(0.18), .clear],
                                           center: .topTrailing, startRadius: 0, endRadius: 420)
                            RadialGradient(colors: [SLArchiveOpticalPalette.lightColor(.practice).opacity(0.09), .clear],
                                           center: .bottomLeading, startRadius: 0, endRadius: 340)
                        }
                        .ignoresSafeArea()
                    }
                }
                .transition(isStudyHallVisible
                            ? (reduce ? AnyTransition.identity : .move(edge: .bottom))
                            : (reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity)))
                .zIndex(20)
            }

            if showUniversalPanel {
                SLUniversalActionPanel(
                    spaces: visibleSpaces,
                    activeSpaceID: active.id,
                    canResetPrimary: active.hasExplicitPrimary,
                    coreActions: coreActions(for: active),
                    onSelectSpace: { picked in
                        closeUniversalPanel()
                        if picked.id != active.id {
                            transientHallOriginSpaceID = nil
                            launchController.reset()
                            switchSpace(picked.id)
                        }
                    },
                    onCreateSpace: {
                        closeUniversalPanel()
                        quickNewSpaceName = ""
                        showQuickNewSpaceAlert = true
                    },
                    onTriggerAction: { action in
                        closeUniversalPanel()
                        triggerCoreAction(action)
                    },
                    onOpenRecent: {
                        closeUniversalPanel()
                        page = .recent
                    },
                    onResetPrimary: {
                        desk.data.active.resetPrimaryToDefault()
                        closeUniversalPanel()
                    },
                    onOpenAllSpaces: {
                        closeUniversalPanel()
                        page = .spaces
                    },
                    onDismiss: closeUniversalPanel
                )
                .environment(\.colorScheme, effectiveHomeScheme)
                .zIndex(25)
            }
        }
        .animation(reduce ? nil : .spring(response: 0.34, dampingFraction: 0.88), value: homeForegroundHidden)
        .animation(reduce ? nil : .spring(response: 0.34, dampingFraction: 0.88), value: page)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rect in
            if rect.height > 100 {
                rootGlobalFrame = rect
                rootViewportHeight = rect.height
            }
        }
        .background {
            ZStack {
                Sky(active: beamRunning, live: desk.data.motion && !lowPower && !isStudyHallVisible, speed: desk.data.speed)
                    .opacity(isStudyHallVisible ? 0 : 1)
                SLTyndallLayer(field: tyndall, running: beamRunning, steering: steeringLight,
                               preview: page == .options && !isStudyHallVisible, contrast: skyContrast)
                    .opacity((homeForegroundHidden && page != .options) || isStudyHallVisible ? 0 : 1)
                    .animation(reduce ? nil : .easeInOut(duration: 0.35), value: (homeForegroundHidden && page != .options) || isStudyHallVisible)
            }
        }
        .environment(\.slTyndall, SLTyndallContext(field: tyndall, running: beamRunning))
        .onPreferenceChange(SLVerseFrames.self) { frames in
            tyndall.registerVerse(frames)
        }
        .simultaneousGesture(lightGesture, including: beamRunning && !editing && !showUniversalPanel ? .all : .subviews)
        .simultaneousGesture(studyPullGesture, including: canTrackMainActionGesture ? .all : .none)
        .onChange(of: trackingMainActionTouch) { _, touching in
            guard !touching else { return }
            mainActionLongPressTask?.cancel()
            mainActionLongPressTask = nil
            switch studyLaunch.phase {
            case .tracking, .rejected, .longPressed:
                studyLaunch.reset()
            default:
                break
            }
        }
        .onChange(of: canTrackMainActionGesture) { _, allowed in
            if !allowed {
                mainActionLongPressTask?.cancel()
                mainActionLongPressTask = nil
                if studyLaunch.phase != .committing && studyLaunch.phase != .idle {
                    studyLaunch.reset()
                    if launchController.mode == .dragging {
                        launchController.reset()
                    }
                }
            }
        }
        .onChange(of: studyNavPath.isEmpty) { _, isEmpty in
            if isEmpty {
                consumeDeferredRemoteLinkIfIdle()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onChange(of: lowPower, initial: true) { _, value in
            tyndall.lowPower = value
        }
        .onChange(of: beamRunning, initial: true) { _, running in
            // Motion sampling lives and dies with the beam: panels, background and Reduce Motion stop it.
            if running { tiltSensor.start(tyndall) } else { tiltSensor.stop(tyndall) }
        }
        .onDisappear { tiltSensor.stop(tyndall) }
        .onChange(of: remote || studio) { _, presented in
            SLOrientationLocker.setLandscapeAllowed(presented || pendingRemoteAfterStudio)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                mainActionLongPressTask?.cancel()
                mainActionLongPressTask = nil
                if studyLaunch.phase != .idle || launchController.isMorphActive {
                    studyLaunch.armTapSuppression()
                    studyLaunch.reset()
                    launchController.reset()
                }
                if phase == .background {
                    SLArchiveMetalContext.shared.trimWorkingRenderTargets()
                }
            } else if !remote && !studio && !pendingRemoteAfterStudio {
                SLOrientationLocker.setLandscapeAllowed(false)
            }
        }
        .sensoryFeedback(.selection, trigger: desk.data.current)
        .sensoryFeedback(.impact(weight: .light), trigger: editing)
        .onChange(of: page) { oldValue, newValue in
            if oldValue != nil && newValue == nil {
                afterPanel()
            }
        }
        .sheet(item: $editor, onDismiss: consumeDeferredRemoteLinkIfIdle) { item in
            ToolEditor(item: item, pinNew: false)
                .slPanelSheet()
        }
        .sheet(isPresented: $graph) { GraphLab() }
        .fullScreenCover(isPresented: $studio, onDismiss: afterStudioDismiss) {
            SLStudioStageHostView(client: remoteClient, onConnectRemote: { selected in
                remoteTargetSlot = selected == .muse ? nil : selected.rawValue
                pendingRemoteAfterStudio = true
                studio = false
            })
        }
        .fullScreenCover(isPresented: $remote, onDismiss: {
            remoteTargetSlot = nil
            remotePullClipboard = false
            if !studio { SLOrientationLocker.setLandscapeAllowed(false) }
        }) {
            RemoteView(client: remoteClient, initialSlot: remoteTargetSlot, autoPullClipboard: remotePullClipboard, deepLinkNonce: remoteLinkNonce)
        }
        .fullScreenCover(item: $study, onDismiss: {
            consumeDeferredRemoteLinkIfIdle()
        }) { tool in
            StudyView(
                start: tool.value,
                initialSubjectFilter: isPermanentLearnHall ? learnHallSubjectFilter : 0
            )
        }
        .onChange(of: panelEditingTool) { _, isEditing in
            if !isEditing { consumeDeferredRemoteLinkIfIdle() }
        }
        .onChange(of: notifications.target, initial: true) { _, slot in
            guard let slot else { return }
            notifications.target = nil
            routeRemoteLink((slot, false))
        }
        .onOpenURL { url in
            if let parsed = SLRemoteDeepLink.parse(url) {
                routeRemoteLink(parsed)
            }
        }
        .onAppear {
            ensureVisibleSpace()
            SLArchiveMetalContext.shared.warmUpIfNeeded()
            let snap = refreshMorphSnapshotIfNeeded()
            SLStudyHallPrewarmer.shared.scheduleIdlePrewarm(
                snapshot: snap,
                viewportSize: rootViewportSize,
                stageSize: localHallStageRect.size,
                focusedIndex: learnHallFocusedIndex,
                displayScale: displayScale,
                lowPower: lowPower
            )
            #if DEBUG && targetEnvironment(simulator)
            let env = ProcessInfo.processInfo.environment
            if env["SL_VALIDATE"] == "yes" {
                SLTyndallField.checkLight()
                try! learning.checkOfflineStudy()
            }
            if let sheet = env["SL_CHECK_SHEET"] {
                switch sheet {
                case "spaces": page = .spaces
                case "options": page = .options
                case "library": page = .library
                default: break
                }
            } else if env["SL_CHECK_REMOTE_DEMO"] != nil {
                remote = true
            } else if let path = env["SL_CHECK_PATH"], let item = desk.data.tool(path), item.kind != .study {
                launch(item)
            }
            #endif
        }
        .alert("SL", isPresented: Binding(get: { desk.problem != nil }, set: { if !$0 { desk.problem = nil } })) {
            Button("知道了") { desk.problem = nil }
        } message: { Text(desk.problem ?? "") }
        .alert("新建空间", isPresented: $showQuickNewSpaceAlert) {
            TextField("名称", text: $quickNewSpaceName)
            Button("取消", role: .cancel) {}
            Button("保存") {
                let title = quickNewSpaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                let space = Space(name: title)
                desk.data.spaces.append(space)
                switchSpace(space.id)
            }
            .disabled(quickNewSpaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private var desktopHomeLayer: some View {
        let homeFade: Double = Double(1.0 - pullExitFade)
        return VStack(spacing: 0) {
            ZStack {
                if !homeForegroundHidden {
                    header
                        .opacity(homeFade)
                        .transition(reduce ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .padding(.horizontal, 21)
            .frame(minHeight: homeForegroundHidden ? headerHeight : nil)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if !homeForegroundHidden && height > 0 { headerHeight = height }
            }

            canvas
                .padding(.horizontal, 21)
                .opacity(homeForegroundHidden ? 0 : homeFade)
                .scaleEffect(homeForegroundHidden ? 0.97 : 1)
                .allowsHitTesting(!homeForegroundHidden && !launchController.isMorphActive)
                .accessibilityHidden(homeForegroundHidden || launchController.isMorphActive)
                .animation(reduce ? nil : .easeInOut(duration: 0.45), value: skyInk)
                .animation(reduce ? nil : .spring(response: 0.34, dampingFraction: 0.88), value: homeForegroundHidden)

            ZStack {
                if !homeForegroundHidden {
                    footer
                        .transition(reduce ? .opacity : .opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .padding(.horizontal, 21)
            .frame(minHeight: homeForegroundHidden ? footerHeight : nil)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if !homeForegroundHidden && height > 0 { footerHeight = height }
            }
        }
        .ignoresSafeArea(.keyboard)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .environment(\.slSkyInk, effectiveHomeSkyInk)
        .environment(\.colorScheme, effectiveHomeScheme)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func unifiedStudyHallLayer(
        morphOverlayMode: Bool,
        morphTopBarOpacity: Double,
        morphDetailOpacity: Double,
        morphDetailOffsetY: CGFloat,
        isRenderingActive: Bool
    ) -> some View {
        let showPermanentChrome = isPermanentLearnHall
        let mainActionRoute: String? = {
            guard showPermanentChrome else { return nil }
            let target = resolvedMainAction.targetTool
            if target.kind == .study { return target.value }
            if target.kind == .graph { return "/math" }
            return nil
        }()
        let hostMode: SLStudyHallHostMode = showPermanentChrome
            ? .permanent(mainActionRoute: mainActionRoute)
            : .transient

        VStack(spacing: 0) {
            if showPermanentChrome {
                SLLearnSpaceTopBar(
                    spaceName: active.name,
                    stage: remoteClient.stage,
                    onSpaceTap: { page = .spaces },
                    onStudioTap: { studio = true },
                    onRemoteTap: {
                        if let item = desk.data.tool("remote") {
                            launch(item)
                        } else {
                            remote = true
                        }
                    },
                    onSettingsTap: { page = .options },
                    onRecentTap: { page = .recent },
                    onEditDesktopTap: beginEdit
                )
                .padding(.horizontal, 16)
                .frame(height: 48)
            } else {
                transientHallTopBar
                    .padding(.horizontal, 16)
                    .frame(height: 48)
                    .opacity(morphTopBarOpacity)
            }

            SLStudyHall(
                onNavigate: { route in
                    navigateFromStudyHall(route)
                },
                onNavigateSubjectModule: { route, subjectID in
                    navigateSubjectModuleFromStudyHall(route, subjectID: subjectID)
                },
                prewarmedSnapshot: morphSnapshotCache,
                externalFocusedIndex: $learnHallFocusedIndex,
                externalSubjectFilter: $learnHallSubjectFilter,
                externalIsInspecting: $learnHallIsInspecting,
                hostMode: hostMode,
                scrollLocked: launchController.isMorphActive,
                scrollToTopTrigger: hallScrollToTopNonce,
                isRenderingActive: isRenderingActive,
                morphOverlayMode: morphOverlayMode,
                morphDetailOpacity: morphDetailOpacity,
                morphDetailOffsetY: morphDetailOffsetY,
                onStageFrameChange: { rect in
                    if rect.width > 120 && rect.height > 120 {
                        hallStageGlobalFrame = rect
                    }
                },
                zoomNamespace: archiveZoomNamespace
            )
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if showPermanentChrome {
                permanentLearnBottomBar
                    .padding(.horizontal, 21)
                    .padding(.vertical, 10)
                    .background {
                        let edgeTone = SLArchiveOpticalPalette.voidBottom
                        LinearGradient(
                            stops: [
                                .init(color: edgeTone.opacity(0.0), location: 0.0),
                                .init(color: edgeTone.opacity(0.86), location: 0.34),
                                .init(color: edgeTone.opacity(0.96), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea(edges: .bottom)
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !morphOverlayMode {
                LinearGradient(
                    stops: [
                        .init(color: SLArchiveOpticalPalette.voidTop, location: 0.0),
                        .init(color: SLArchiveOpticalPalette.voidMid, location: 0.45),
                        .init(color: SLArchiveOpticalPalette.voidBottom, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var transientHallTopBar: some View {
        HStack(spacing: 12) {
            Button(action: closeTransientStudyHall) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.09), in: Circle())
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回空间")
            .accessibilityIdentifier("close-study")

            Text("专升本")
                .font(.footnote.weight(.medium))
                .tracking(1.5)
                .foregroundStyle(.white.opacity(0.72))
            Spacer(minLength: 0)

            Menu {
                ForEach(SLStudyHall.overflowRoutes) { entry in
                    Button {
                        navigateFromStudyHall(entry.route)
                    } label: {
                        Label(entry.name, systemImage: entry.icon)
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多学习工具")
            .accessibilityIdentifier("study-more")
        }
        .foregroundStyle(.white)
    }

    private var permanentLearnBottomBar: some View {
        let resolved = resolvedMainAction
        return HStack(spacing: 12) {
            Button {
                guard !studyLaunch.shouldSuppressTap,
                      !studyLaunch.gestureConsumed,
                      !showUniversalPanel else { return }
                studyLaunch.armTapSuppression(0.18)
                SLStudyHaptics.triggerShortPress()
                launch(resolved.targetTool)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: resolved.icon)
                        .font(.system(size: 18, weight: .medium))
                    Text(resolved.title)
                        .font(.system(size: 17, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .modifier(SLPureBlackMainActionSurface(systemScheme: scheme, mainActionFrame: $mainActionFrame))
                .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(
                SLPureBlackMainActionStyle(
                    suppressed: studyLaunch.phase == .locked || studyLaunch.phase == .committing || showUniversalPanel
                )
            )
            .accessibilityIdentifier("main-action")
            .accessibilityAction(named: Text("切换空间")) {
                cycleNextVisibleSpace()
            }
            .accessibilityAction(named: Text("全部动作")) {
                openUniversalPanel()
            }

            Button { page = .library } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .slGlass(in: Circle(), style: .home)
            }
            .buttonStyle(SoftPress(fade: false, nativeGlass: true))
            .accessibilityLabel("资料库")
            .accessibilityIdentifier("library")
            .contextMenu { Button("最近打开", systemImage: "clock.arrow.circlepath") { page = .recent } }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 0) {
            if editing {
                SLGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            if let old = layoutBeforeEdit {
                                desk.data.active.pins = old.pins.filter { desk.data.tool($0.id) != nil }
                                let validOldPrimary = desk.data.tool(old.primary) != nil
                                desk.data.active.primary = validOldPrimary ? old.primary : Space.defaultPrimaryID(for: old.id)
                                desk.data.active.customPrimary = validOldPrimary ? old.customPrimary : nil
                            }
                            finishEdit()
                        } label: {
                            Text("取消")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .padding(.horizontal, 15).frame(minHeight: 36)
                                .slGlass(in: Capsule(), style: .clear, interactive: true)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                        Spacer()
                        Text("布置桌面")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(action: finishEdit) {
                            Text("完成")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1).minimumScaleFactor(0.75)
                                .padding(.horizontal, 16).frame(minHeight: 36)
                                .slGlass(in: Capsule(), style: .clear, interactive: true)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                        .accessibilityIdentifier("finish-edit")
                    }
                }
            } else {
                SLGlassTopBar(
                    darkSky: skyInk.light,
                    spaceName: active.name,
                    stage: remoteClient.stage,
                    onSpaceTap: { page = .spaces },
                    onStudioTap: { studio = true },
                    onRemoteTap: {
                        if let item = desk.data.tool("remote") {
                            launch(item)
                        } else {
                            remote = true
                        }
                    },
                    onSettingsTap: { page = .options },
                    onRecentTap: { page = .recent },
                    onEditDesktopTap: beginEdit
                )
                .padding(.horizontal, -5)
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 21, weight: .medium))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(minHeight: 44).padding(.bottom, 14)
    }

    private var lightGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($steeringLight) { value, active, _ in
                active = !isMainActionLaunchStart(value.startLocation)
            }
            .onChanged { value in
                guard !isMainActionLaunchStart(value.startLocation) else { return }
                tyndall.steer(to: value.location, at: Date.timeIntervalSinceReferenceDate)
            }
            .onEnded { value in
                guard !isMainActionLaunchStart(value.startLocation) else { return }
                tyndall.hold(at: Date.timeIntervalSinceReferenceDate)
            }
    }

    private var studyPullGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($trackingMainActionTouch) { value, touching, _ in
                if SLStudyLaunchGeometry.capsuleContains(value.startLocation, in: mainActionFrame) {
                    touching = true
                }
            }
            .onChanged { value in
                guard canTrackMainActionGesture else { return }
                if studyLaunch.phase == .idle {
                    let isRegrab = launchController.isMorphActive
                    guard isRegrab || SLStudyLaunchGeometry.capsuleContains(value.startLocation, in: mainActionFrame) else {
                        return
                    }
                    studyLaunch.beginTouch()
                    lastPullSampleTime = value.time
                    lastPullSampleValue = 0
                    smoothedUpwardVelocity = 0
                    if isRegrab, let destID = pullDestinationSpaceID {
                        studyLaunch.lockPull(
                            originSpaceID: active.id,
                            destinationSpaceID: destID,
                            viewportHeight: rootViewportHeight
                        )
                        launchController.beginOrRegrabDrag(currentPull: max(0, -value.translation.height), viewportHeight: rootViewportHeight)
                    } else {
                        refreshMorphSnapshotIfNeeded()
                        scheduleMainActionLongPress()
                    }
                }
                guard studyLaunch.startedInCapsule else { return }
                guard studyLaunch.phase == .tracking || studyLaunch.phase == .locked else { return }

                let dx = value.translation.width
                let dy = value.translation.height
                if hypot(dx, dy) >= SLStudyLaunchSpec.tapMoveTolerance {
                    mainActionLongPressTask?.cancel()
                    mainActionLongPressTask = nil
                    studyLaunch.gestureConsumed = true
                    studyLaunch.armTapSuppression()
                }

                guard let destinationID = pullDestinationSpaceID else {
                    if hypot(dx, dy) >= SLStudyLaunchSpec.tapMoveTolerance {
                        studyLaunch.phase = .rejected
                    }
                    return
                }

                switch SLStudyLaunchGeometry.evaluate(
                    dx: dx,
                    dy: dy,
                    alreadyLocked: studyLaunch.phase == .locked
                ) {
                case .pending:
                    break
                case .locked(let pull):
                    mainActionLongPressTask?.cancel()
                    mainActionLongPressTask = nil
                    if studyLaunch.phase != .locked {
                        studyLaunch.lockPull(
                            originSpaceID: active.id,
                            destinationSpaceID: destinationID,
                            viewportHeight: rootViewportHeight
                        )
                        launchController.beginOrRegrabDrag(currentPull: pull, viewportHeight: rootViewportHeight)
                    }
                    if let prevTime = lastPullSampleTime {
                        let dt = value.time.timeIntervalSince(prevTime)
                        if dt >= 0.004 {
                            let instantV = (pull - lastPullSampleValue) / CGFloat(dt)
                            smoothedUpwardVelocity = smoothedUpwardVelocity == 0
                                ? instantV
                                : (0.65 * instantV + 0.35 * smoothedUpwardVelocity)
                            lastPullSampleTime = value.time
                            lastPullSampleValue = pull
                        }
                    } else {
                        lastPullSampleTime = value.time
                        lastPullSampleValue = pull
                    }
                    studyLaunch.armTapSuppression()
                    launchController.updateDrag(pull: pull, viewportHeight: rootViewportHeight)
                    if studyLaunch.updatePull(pull, viewportHeight: rootViewportHeight) {
                        SLStudyHaptics.triggerThreshold()
                    }
                case .rejected:
                    mainActionLongPressTask?.cancel()
                    mainActionLongPressTask = nil
                    studyLaunch.phase = .rejected
                    studyLaunch.gestureConsumed = true
                    studyLaunch.armTapSuppression()
                }
            }
            .onEnded { value in
                guard studyLaunch.startedInCapsule || SLStudyLaunchGeometry.capsuleContains(value.startLocation, in: mainActionFrame) else { return }
                mainActionLongPressTask?.cancel()
                mainActionLongPressTask = nil
                switch studyLaunch.phase {
                case .locked:
                    let finalPull = max(0, -value.translation.height)
                    var releaseVelocity = max(0, smoothedUpwardVelocity)
                    if let prevTime = lastPullSampleTime {
                        let dt = value.time.timeIntervalSince(prevTime)
                        if dt > 0.12 && abs(finalPull - lastPullSampleValue) < 1.0 {
                            releaseVelocity = 0
                        } else if dt >= 0.004 {
                            let tailV = (finalPull - lastPullSampleValue) / CGFloat(dt)
                            releaseVelocity = max(0, 0.55 * tailV + 0.45 * releaseVelocity)
                        }
                    }
                    if SLStudyLaunchGeometry.shouldCommit(pull: finalPull, upwardVelocity: releaseVelocity) {
                        commitPullLaunch(upwardVelocity: releaseVelocity)
                    } else {
                        reboundStudyLaunch(upwardVelocity: releaseVelocity)
                    }
                case .longPressed, .rejected:
                    studyLaunch.armTapSuppression()
                    studyLaunch.reset()
                case .tracking:
                    if hypot(value.translation.width, value.translation.height) >= SLStudyLaunchSpec.tapMoveTolerance {
                        studyLaunch.armTapSuppression()
                    }
                    studyLaunch.reset()
                case .idle, .committing:
                    break
                }
                lastPullSampleTime = nil
                lastPullSampleValue = 0
                smoothedUpwardVelocity = 0
            }
    }

    private func scheduleMainActionLongPress() {
        mainActionLongPressTask?.cancel()
        mainActionLongPressTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(Int(SLStudyLaunchSpec.longPressDuration * 1000)))
            guard !Task.isCancelled,
                  canTrackMainActionGesture,
                  studyLaunch.phase == .tracking,
                  !studyLaunch.gestureConsumed else { return }
            studyLaunch.phase = .longPressed
            studyLaunch.gestureConsumed = true
            studyLaunch.armTapSuppression(0.5)
            SLStudyHaptics.triggerLongPress()
            openUniversalPanel()
        }
    }

    private func openUniversalPanel() {
        guard !editing else { return }
        withAnimation(reduce ? .easeInOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.88)) {
            showUniversalPanel = true
        }
    }

    private func closeUniversalPanel() {
        withAnimation(reduce ? .easeInOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.88)) {
            showUniversalPanel = false
        }
    }

    private func triggerCoreAction(_ spec: SLCoreActionSpec) {
        switch spec.target {
        case .tool(let item):
            launch(item)
        case .studio:
            studio = true
        }
    }

    private func commitPullLaunch(upwardVelocity: CGFloat) {
        let origin = studyLaunch.originSpaceID ?? desk.data.current
        guard origin != "learn", desk.data.spaces.contains(where: { $0.id == "learn" }) else {
            studyLaunch.reset()
            launchController.reset()
            return
        }
        studyLaunch.lockCommit(originSpaceID: origin, destinationSpaceID: "learn")
        studyLaunch.armTapSuppression()

        launchController.commit(
            upwardVelocity: upwardVelocity,
            viewportHeight: rootViewportHeight,
            reduceMotion: reduce
        ) {
            transientHallOriginSpaceID = origin
            studyLaunch.reset()
            desk.data.current = "learn"
            desk.data.touch("/")
        }
    }

    private func openTransientStudyHall(from origin: String) {
        guard desk.data.spaces.contains(where: { $0.id == "learn" }) else { return }
        if origin == "learn" {
            studyNavPath.removeAll()
            learnHallIsInspecting = false
            hallScrollToTopNonce &+= 1
            return
        }
        refreshMorphSnapshotIfNeeded()
        transientHallOriginSpaceID = origin
        launchController.reset()
        desk.data.current = "learn"
        desk.data.touch("/")
    }

    private func closeTransientStudyHall() {
        if !studyNavPath.isEmpty {
            studyNavPath.removeLast()
            return
        }
        if learnHallIsInspecting {
            learnHallIsInspecting = false
        }
        let origin = transientHallOriginSpaceID
        refreshMorphSnapshotIfNeeded()
        // Restore origin space behind opaque morph first so `mainActionFrame` reflects the true return anchor `B` (Spec 3.2 & 4.2).
        if let origin, desk.data.spaces.contains(where: { $0.id == origin }) {
            desk.data.current = origin
        }
        transientHallOriginSpaceID = nil
        launchController.beginReverseClose(reduceMotion: reduce) {
            studyLaunch.reset()
            consumeDeferredRemoteLinkIfIdle()
        }
    }

    private func navigateFromStudyHall(_ route: String) {
        if route == "/" {
            studyNavPath.removeAll()
            learnHallIsInspecting = false
            hallScrollToTopNonce &+= 1
            return
        }
        studyNavPath.append(route)
    }

    private func navigateSubjectModuleFromStudyHall(_ route: String, subjectID: Int) {
        if (1...4).contains(subjectID) {
            switch route {
            case "/practice":
                if learning.progress.subject != subjectID {
                    learning.progress.subject = subjectID
                }
            case "/flashcards":
                if learning.progress.cardSubject != subjectID {
                    learning.progress.cardSubject = subjectID
                }
            case "/knowledge", "/knowledge/map", "/wrong-book", "/mock-exam":
                learnHallSubjectFilter = subjectID
            default:
                break
            }
        }
        navigateFromStudyHall(route)
    }

    private func reboundStudyLaunch(upwardVelocity: CGFloat) {
        studyLaunch.armTapSuppression()
        launchController.cancel(
            upwardVelocity: upwardVelocity,
            viewportHeight: rootViewportHeight,
            reduceMotion: reduce
        ) {
            studyLaunch.reset()
        }
    }

    private var canvas: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let brandFrame = CGRect(
                x: 0,
                y: max(0, size.height - 64),
                width: min(size.width, 240),
                height: min(size.height, 64)
            )
            let verseFrame = CGRect(x: 0, y: brandFrame.minY - 182, width: min(size.width, 310), height: 172)
            let pinFrames = visiblePins.map { $0.frame(in: size) }
            let brandOccluded = size.height < 80 || pinFrames.contains { $0.intersects(brandFrame) }
            let verseOccluded = verseFrame.minY < 8 || pinFrames.contains { $0.intersects(verseFrame) }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onLongPressGesture(minimumDuration: 0.4) { if !editing { beginEdit() } }
                if editing {
                    Canvas { context, rect in
                        for x in stride(from: 2.0, through: rect.width, by: 22) {
                            for y in stride(from: 2.0, through: rect.height, by: 22) {
                                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.4, height: 2.4)), with: .color(.primary.opacity(0.16)))
                            }
                        }
                    }.allowsHitTesting(false)
                }
                ForEach(visiblePins) { pin in
                    if let item = desk.data.tool(pin.id) {
                        pinView(item, pin: pin, in: size)
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                if !editing && !verseOccluded {
                    SLCloudVerse()
                        .frame(width: verseFrame.width, height: verseFrame.height, alignment: .bottomLeading)
                        .padding(.bottom, size.height - verseFrame.maxY)
                        .opacity(Double(1 - pullExitFade))
                        .allowsHitTesting(pullExitFade < 0.05)
                        .transition(.opacity)
                }
            }
            .background(alignment: .bottomLeading) {
                if !editing && !brandOccluded {
                    SLHorizonBrandView(maxWidth: brandFrame.width)
                        .shadow(color: skyInk.halo, radius: 1.5, y: 1)
                        .padding(.bottom, 20)
                        .opacity(Double(1 - pullExitFade))
                        .allowsHitTesting(false)
                }
            }
            .id(active.id).transition(.opacity)
                .onChange(of: size, initial: true) { _, value in desk.canvasSize = value }
        }
    }

    private func pinView(_ item: Tool, pin: Pin, in size: CGSize) -> some View {
        let rect = pin.frame(in: size)
        let w = rect.width, h = rect.height
        return Group {
            if editing {
                EditingPinCard(
                    item: item,
                    pin: pin,
                    width: w,
                    height: h,
                    active: homeActive && page == nil,
                    reduce: reduce,
                    onDragStateChanged: { active in
                        if active { draggingPinID = pin.id }
                        else if draggingPinID == pin.id { draggingPinID = nil }
                    },
                    onDragEnded: { value in
                        guard let index = active.pins.firstIndex(where: { $0.id == pin.id }) else { return }
                        var moved = pin
                        moved.x = max(0, min(size.width - w, rect.minX + value.translation.width)) / size.width
                        moved.y = max(0, min(size.height - h, rect.minY + value.translation.height)) / size.height
                        guard desk.data.canPlace(moved, in: size) else { return }
                        desk.data.active.pins[index] = moved
                    },
                    onRemove: {
                        withAnimation(motion) { desk.data.active.pins.removeAll { $0.id == pin.id } }
                    },
                    onResize: {
                        if let i = active.pins.firstIndex(where: { $0.id == pin.id }) {
                            var next = pin
                            for _ in 0..<2 {
                                next.size = (next.size + 1) % 3
                                if desk.data.canPlace(next, in: size) {
                                    withAnimation(motion) { desk.data.active.pins[i] = next }
                                    return
                                }
                            }
                            desk.problem = "没有足够空位，请先移动组件。"
                        }
                    }
                )
            } else {
                let pinCorner: CGFloat = pin.size == 2 ? 26 : 25
                Button { launch(item) } label: {
                    PinFace(item: item, size: pin.size).frame(width: w, height: h).contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(nativeGlass: item.kind != .photo))
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: pinCorner, style: .continuous))
                .accessibilityLabel(item.name).accessibilityIdentifier("pin-" + item.id)
                    .contextMenu {
                        if item.kind != .space {
                            Button("设为主按钮", systemImage: "capsule") { desk.data.active.setExplicitPrimary(item.id) }
                        }
                        if desk.data.items.contains(where: { $0.id == item.id }) {
                            Button("编辑", systemImage: "pencil") { editor = item }
                        }
                        Button("布置桌面", systemImage: "rectangle.3.group", action: beginEdit)
                        Button("从桌面移除", systemImage: "minus.circle", role: .destructive) {
                            desk.data.active.pins.removeAll { $0.id == item.id }
                        }
                    }
            }
        }
        .offset(x: rect.minX, y: rect.minY)
        .zIndex(editing && draggingPinID == pin.id ? 1 : 0)
    }

    private var footer: some View {
        let resolved = resolvedMainAction
        let f = pullExitFade
        return Group {
            VStack(spacing: 10) {
                if editing {
                    Text("拖动摆放，右下角切换大小")
                        .font(.footnote.weight(.medium))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .slGlass(in: Capsule(), style: .clear)
                        .frame(minHeight: 44)
                }
                HStack(spacing: 12) {
                    Button {
                        guard !studyLaunch.shouldSuppressTap,
                              !studyLaunch.gestureConsumed,
                              !showUniversalPanel else { return }
                        studyLaunch.armTapSuppression(0.18)
                        SLStudyHaptics.triggerShortPress()
                        if editing {
                            page = .primary
                        } else {
                            launch(resolved.targetTool)
                        }
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: editing ? "slider.horizontal.3" : resolved.icon)
                                .font(.system(size: 18, weight: .medium))
                            Text(editing ? "更换主按钮" : resolved.title)
                                .font(.system(size: 17, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .modifier(SLMeadowAction(editing: editing))
                        .offset(meadowOffset)
                        .frame(height: 54)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mainActionFrame = $0 }
                        .contentShape(Capsule(style: .continuous))
                    }
                    .buttonStyle(
                        SLPureBlackMainActionStyle(
                            suppressed: studyLaunch.phase == .locked || studyLaunch.phase == .committing || launchController.isMorphActive || showUniversalPanel
                        )
                    )
                    .opacity(1 - Double(meadowHandoff * meadowHandoff))
                    .accessibilityIdentifier("main-action")
                    .accessibilityAction(named: Text("切换空间")) {
                        guard !editing else { return }
                        cycleNextVisibleSpace()
                    }
                    .accessibilityAction(named: Text("全部动作")) {
                        guard !editing else { return }
                        openUniversalPanel()
                    }

                    Button { page = editing ? .add : .library } label: {
                        Image(systemName: editing ? "plus" : "square.grid.2x2")
                            .font(.system(size: 19, weight: .medium)).frame(width: 54, height: 54)
                            .slLightCatch("library", in: Circle())
                    }
                    .buttonStyle(SoftPress(fade: false, nativeGlass: true))
                    .opacity(Double(1 - f))
                    .scaleEffect(1 - 0.045 * f)
                    .allowsHitTesting(f < 0.05)
                    .accessibilityLabel(editing ? "添加到桌面" : "资料库")
                    .accessibilityIdentifier("library")
                    .contextMenu { Button("最近打开", systemImage: "clock.arrow.circlepath") { page = .recent } }
                }
            }.frame(maxWidth: .infinity).padding(.top, 10)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func cycleNextVisibleSpace() {
        let list = visibleSpaces
        guard list.count > 1 else {
            openUniversalPanel()
            return
        }
        let currentIndex = list.firstIndex(where: { $0.id == active.id }) ?? 0
        let nextSpace = list[(currentIndex + 1) % list.count]
        switchSpace(nextSpace.id)
    }

    private func ensureVisibleSpace() {
        guard !showStudyModules, desk.data.active.id == "learn",
              let fallback = visibleSpaces.first else { return }
        desk.data.current = fallback.id
    }
    private func switchSpace(_ id: String) {
        guard showStudyModules || id != "learn" else { return }
        transientHallOriginSpaceID = nil
        if id != "learn" {
            studyNavPath.removeAll()
            learnHallIsInspecting = false
        }
        withAnimation(motion) { desk.data.current = id }
    }
    private func beginEdit() {
        layoutBeforeEdit = active
        withAnimation(motion) { editing = true }
    }
    private func finishEdit() {
        draggingPinID = nil
        withAnimation(motion) { editing = false }
    }
    private func closePanel() {
        withAnimation(reduce ? nil : .spring(response: 0.32, dampingFraction: 0.88)) {
            page = nil
        }
    }
    private func afterPanel() {
        if pendingStudio {
            pendingStudio = false
            studio = true
            return
        }
        if let item = pending { pending = nil; launch(item); return }
        consumeDeferredRemoteLinkIfIdle()
    }
    private func afterStudioDismiss() {
        if pendingRemoteAfterStudio {
            pendingRemoteAfterStudio = false
            if let item = desk.data.tool("remote") { launch(item) }
            else { remote = true }
            return
        }
        if !remote { SLOrientationLocker.setLandscapeAllowed(false) }
        consumeDeferredRemoteLinkIfIdle()
    }
    private func routeRemoteLink(_ parsed: (slot: String?, pullClipboard: Bool)) {
        deferredRemoteLink = parsed
        consumeDeferredRemoteLinkIfIdle()
    }

    private func consumeDeferredRemoteLinkIfIdle() {
        guard editor == nil,
              !panelEditingTool,
              study == nil,
              !isTransientStudyHall,
              !isStudyNavActive,
              let link = deferredRemoteLink else { return }
        deferredRemoteLink = nil
        openRemoteDeepLink(link)
    }
    private func openRemoteDeepLink(_ parsed: (slot: String?, pullClipboard: Bool)) {
        remoteTargetSlot = parsed.slot
        remotePullClipboard = parsed.pullClipboard
        remoteLinkNonce &+= 1
        if remote { return }
        page = nil
        showUniversalPanel = false
        graph = false
        studio = false
        remote = true
    }
    private func launch(_ item: Tool) {
        guard isToolVisible(item) else { return }
        switch item.kind {
        case .space: switchSpace(item.id)
        case .study:
            if item.value == "/" {
                openTransientStudyHall(from: active.id)
            } else if isStudyHallVisible {
                desk.data.touch(item.id)
                navigateFromStudyHall(item.value)
            } else {
                desk.data.touch(item.id)
                study = item
            }
        case .compose:
            editor = Tool(name: "", icon: "note.text", kind: .memo)
        case .shortcut, .link:
            if let url = item.url {
                openURL(url) { success in
                    if success { desk.data.touch(item.id) }
                    else { desk.problem = "打不开这个地址，请检查链接或快捷指令。" }
                }
            }
        case .graph:
            desk.data.touch(item.id)
            if isStudyHallVisible {
                navigateFromStudyHall("/math")
            } else {
                graph = true
            }
        case .remote:
            desk.data.touch(item.id)
            remote = true
        case .counter:
            var next = item
            next.value = String((Int(item.value) ?? 0) + 1)
            desk.data.save(next)
            desk.data.touch(item.id)
        default:
            desk.data.touch(item.id)
            editor = item
        }
    }
}

/// Compact top bar for `learn` (`专升本`) space when hosted inline on Home:
/// preserves space selector & top-right shortcuts while omitting the `"电脑离线"` (`home-status`) pill.
private struct SLLearnSpaceTopBar: View {
    @Environment(\.colorScheme) private var scheme
    let spaceName: String
    let stage: RemoteStage
    let onSpaceTap: () -> Void
    let onStudioTap: () -> Void
    let onRemoteTap: () -> Void
    let onSettingsTap: () -> Void
    let onRecentTap: () -> Void
    let onEditDesktopTap: () -> Void

    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 16

    private var ink: Color { SLStudyPalette.ink(for: scheme) }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onSpaceTap) {
                HStack(spacing: 6) {
                    Text(spaceName)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .padding(.leading, 4)
                .padding(.trailing, 8)
                .frame(minHeight: 48, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(SoftPress(fade: false))
            .accessibilityIdentifier("spaces")
            .accessibilityLabel("SkyLine · " + spaceName)
            .accessibilityValue(stage.connectionLabel)
            .accessibilityHint("切换或新建空间")
            .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            SLGlassGroup(spacing: 6) {
                HStack(spacing: 0) {
                    shortcut("SL 工作室", "sparkles", "quick-studio", onStudioTap)
                    shortcut("远程电脑", "desktopcomputer", "quick-remote", onRemoteTap)
                        .accessibilityValue(stage.connectionLabel)
                    Capsule()
                        .fill(SLStudyPalette.dividerColor(for: scheme))
                        .frame(width: 1, height: 17)
                        .accessibilityHidden(true)
                    shortcut("空间设置", "gearshape", "options", onSettingsTap)
                        .contextMenu {
                            Button("最近打开", systemImage: "clock", action: onRecentTap)
                            Button("布置桌面", systemImage: "square.grid.2x2", action: onEditDesktopTap)
                        }
                }
                .padding(.horizontal, 4)
                .fixedSize()
                .background(.white.opacity(0.055), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
    }

    private func shortcut(_ title: String, _ symbol: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: min(22, iconSize), weight: .medium))
                .frame(width: 44, height: 48)
                .foregroundStyle(ink)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPress(fade: false, nativeGlass: true))
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

struct SLPureBlackMainActionSurface: ViewModifier {
    @Environment(\.slTyndall) private var tyndall
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast

    let systemScheme: ColorScheme
    @Binding var mainActionFrame: CGRect

    private static let foregroundInk = Color(red: 248.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0) // #F8F8F6

    private var innerStrokeColor: Color {
        if colorSchemeContrast == .increased {
            return Color.white.opacity(0.42)
        }
        return Color.white.opacity(systemScheme == .dark ? 0.16 : 0.08)
    }

    func body(content: Content) -> some View {
        let hairline = 1.0 / max(1.0, displayScale)
        let capsule = Capsule(style: .continuous)
        content
            .foregroundStyle(Self.foregroundInk)
            .background {
                capsule
                    .fill(Color.black)
                    .overlay {
                        capsule.strokeBorder(innerStrokeColor, lineWidth: hairline)
                    }
                    .overlay {
                        capsule
                            .strokeBorder(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.12),
                                        .init(color: Color.white.opacity(0.22), location: 0.34),
                                        .init(color: Color.white.opacity(0.22), location: 0.66),
                                        .init(color: .clear, location: 0.88)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                lineWidth: hairline
                            )
                            .mask(alignment: .top) {
                                Rectangle().frame(height: 2)
                            }
                    }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { value in
                mainActionFrame = value
                tyndall?.field.register("main-action", frame: value)
            }
            .onDisappear {
                tyndall?.field.register("main-action", frame: nil)
            }
    }
}

struct SLPureBlackMainActionStyle: ButtonStyle {
    var suppressed: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && !suppressed
        // Spec 4.2: pending press feedback keeps exact opaque capsule bounds (zero 0.982 scale shift so p=0 matches B within <= 1px).
        configuration.label
            .brightness(pressed ? 0.06 : 0.0)
            .animation(.easeOut(duration: 0.09), value: pressed)
    }
}

struct SoftPress: ButtonStyle {
    var fade: Bool = true
    var nativeGlass: Bool = false
    @Environment(\.accessibilityReduceMotion) var reduce
    private var usesNativeInteractiveGlass: Bool {
        nativeGlass && SLGlassStyle.usesNativeLiquidGlass
    }
    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if usesNativeInteractiveGlass {
            configuration.label
        } else {
            let shouldScale = !reduce
            configuration.label
                .scaleEffect(configuration.isPressed && shouldScale ? (fade ? 0.954 : 0.97) : 1)
                .opacity(fade && configuration.isPressed ? 0.78 : 1)
                .animation(shouldScale ? .snappy(duration: 0.2) : nil, value: configuration.isPressed)
        }
    }
}

private struct EditingPinCard: View {
    let item: Tool
    let pin: Pin
    let width: CGFloat
    let height: CGFloat
    @GestureState private var translation = CGSize.zero
    private var dragging: Bool { translation != .zero }
    let active: Bool
    let reduce: Bool
    let onDragStateChanged: (Bool) -> Void
    let onDragEnded: (DragGesture.Value) -> Void
    let onRemove: () -> Void
    let onResize: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase
    @State private var jiggleOn = false

    private var shouldJiggle: Bool { active && scenePhase == .active && !reduce && !dragging }
    private var baseAngle: Double { pin.id.hashValue % 2 == 0 ? 1.25 : -1.25 }
    private var badgeFill: Color {
        let base = scheme == .dark
            ? Color(red: 0.173, green: 0.208, blue: 0.259) // #2C3542
            : Color(red: 0.925, green: 0.937, blue: 0.957) // #ECEFF4
        return reduceTransparency ? base : base.opacity(0.92)
    }
    private var badgeInk: Color {
        scheme == .dark ? .white : Color(red: 0.078, green: 0.094, blue: 0.122)
    }

    var body: some View {
        PinFace(item: item, size: pin.size)
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("move-" + item.id)
            .gesture(
                DragGesture(minimumDistance: 3, coordinateSpace: .global)
                    .updating($translation) { value, offset, _ in offset = value.translation }
                    .onEnded(onDragEnded)
            )
            .rotationEffect(.degrees(shouldJiggle ? (jiggleOn ? baseAngle : -baseAngle) : 0))
            .overlay(alignment: .topLeading) {
                Button(action: onRemove) {
                    Image(systemName: "minus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(badgeInk)
                        .frame(width: 26, height: 26)
                        .background(badgeFill, in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(fade: false))
                .offset(x: -18, y: -16)
                .accessibilityLabel("移除" + item.name)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: onResize) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(badgeInk)
                        .frame(width: 26, height: 26)
                        .background(badgeFill, in: Circle())
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SoftPress(fade: false))
                .offset(x: 15, y: 14)
                .accessibilityLabel("调整大小")
            }
            .scaleEffect(dragging && !reduce ? 1.04 : 1)
            .offset(translation)
            .onAppear { syncJiggle() }
            .onDisappear {
                jiggleOn = false
                onDragStateChanged(false)
            }
            .onChange(of: dragging) { _, active in
                onDragStateChanged(active)
                syncJiggle()
            }
            .onChange(of: reduce) { _, _ in syncJiggle() }
            .onChange(of: scenePhase) { _, _ in syncJiggle() }
            .onChange(of: active) { _, _ in syncJiggle() }
    }

    private func syncJiggle() {
        if shouldJiggle {
            jiggleOn = false
            withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) {
                jiggleOn = true
            }
        } else {
            withAnimation(.default) {
                jiggleOn = false
            }
        }
    }
}

private struct SLStudioStageHostView: View {
    private enum OfflineTab: Hashable {
        case team
        case focus
    }

    @Environment(\.dismiss) private var dismiss
    @State private var demo: StudioDemoAction?
    @ObservedObject var client: RemoteClient
    let onConnectRemote: (StudioAgentID) -> Void

    @State private var selectedAgent: StudioAgentID = .muse
    @State private var offlineTab: OfflineTab = .team
    @State private var statusHint = "轻点小动物、电脑、白板或咖啡机互动"

    private var activeStates: [StudioAgentID: StudioAgentWorkState] {
        client.studioStatus == nil ? client.studioDemoAgentStates : client.agentStates
    }

    var body: some View {
        GeometryReader { geo in
            let landscape: Bool = geo.size.width > geo.size.height
            ZStack {
                if landscape { stage(landscape: true).ignoresSafeArea() }
                if landscape {
                    landscapeOverlay
                } else {
                    portraitContent
                }
            }
        }
        .slRemoteSky(.studioPaper)
    }

    private var portraitContent: some View {
        VStack(spacing: 0) {
            controls(landscape: false)
            ScrollView {
                VStack(spacing: 12) {
                    stage(landscape: false)
                        .padding(.horizontal, 12)

                    SLStudioAgentRosterBar(
                        selected: selectedAgent,
                        states: activeStates,
                        statusLabel: { stateLabel(for: activeStates[$0] ?? .idle) }
                    ) { picked in
                        selectedAgent = picked
                        statusHint = "已选中 \(picked.title)"
                    }
                    .padding(.horizontal, 12)

                    SLCeramicPanel(cornerRadius: 28, padding: 14) {
                        VStack(spacing: 12) {
                            HStack(spacing: 8) {
                                Text(statusHint)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(SLMistPalette.secondaryInk)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Spacer(minLength: 6)
                                if client.studioStatus == nil {
                                    StudioDemoMenu(action: $demo)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(SLMistPalette.ink)
                                        .padding(.horizontal, 10)
                                        .frame(minHeight: 28)
                                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                                }
                                SLCeramicSegmentedControl(
                                    options: [(.team, "团队"), (.focus, "工位")],
                                    selection: $offlineTab
                                )
                            }
                            .padding(.horizontal, 2)

                            if offlineTab == .team {
                                partnerInsetList
                            } else {
                                selectedPartnerFocusCard
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.top, 4)
                .padding(.bottom, 22)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var landscapeOverlay: some View {
        VStack(spacing: 0) {
            controls(landscape: true)
            Spacer(minLength: 0)
            landscapePartnerStrip
        }
        .padding(.vertical, 8)
    }

    private func controls(landscape: Bool) -> some View {
        HStack(spacing: 8) {
            SLChromeIconButton(symbol: "chevron.left", label: "返回") {
                SLOrientationLocker.setLandscapeAllowed(false)
                dismiss()
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("SL 工作室")
                    .font(.headline)
                    .foregroundStyle(SLMistPalette.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                if !landscape {
                    Text("Studio Stage")
                        .font(.system(.caption2, design: .serif).italic())
                        .foregroundStyle(SLMistPalette.tertiaryInk)
                }
            }

            Spacer(minLength: 0)

            SLChromeIconButton(
                symbol: landscape ? "rectangle.portrait.rotate" : "rectangle.landscape.rotate",
                label: landscape ? "切换竖屏" : "切换横屏"
            ) {
                SLOrientationLocker.request(landscape: !landscape) { statusHint = $0 }
            }
            .accessibilityIdentifier("studio-orientation-toggle")

            Button { onConnectRemote(selectedAgent) } label: {
                SLMistPill {
                    Label("连接电脑", systemImage: "display")
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .buttonStyle(SLObsidianPressStyle())
            .accessibilityIdentifier("studio-connect-remote")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, landscape ? 4 : 6)
        .background {
            if landscape {
                Capsule()
                    .fill(SLMistPalette.panelSolid)
                    .overlay { Capsule().strokeBorder(SLMistPalette.panelOuterStroke, lineWidth: 1) }
                    .shadow(color: SLMistPalette.panelAmbientShadow, radius: 14, y: 6)
                    .padding(.horizontal, 12)
            }
        }
    }

    private func stage(landscape: Bool) -> some View {
        SLStudioStageView(
            selectedAgent: $selectedAgent,
            agentStates: activeStates,
            demo: $demo,
            fillsContainer: landscape,
            allowsZoom: !landscape
        ) { target in
            switch target {
            case .agent(let id):
                selectedAgent = id
                statusHint = "\(id.title) 已就位"
            case .computer(let id):
                selectedAgent = id
                statusHint = "正在查看 \(id.title) 工位"
            case .whiteboard:
                statusHint = "白板 · 连接电脑可同步 Muse 任务看板"
            case .coffeeMachine:
                statusHint = "全员咖啡回血完成"
            case .beanbag:
                statusHint = "懒人沙发 · 豆包的休息区"
            }
        }
    }

    private var partnerInsetList: some View {
        let agents = StudioAgentID.allCases
        return SLCeramicInsetGroup(cornerRadius: 20) {
            VStack(spacing: 0) {
                ForEach(agents.indices, id: \.self) { idx in
                    partnerRow(agents[idx])
                    if idx < agents.count - 1 {
                        SLCeramicInsetDivider()
                    }
                }
            }
        }
    }

    private var selectedPartnerFocusCard: some View {
        let state = activeStates[selectedAgent] ?? .idle
        return SLCeramicInsetGroup(cornerRadius: 20, padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(dotColor(for: state))
                        .frame(width: 7, height: 7)
                    Text(selectedAgent.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SLMistPalette.ink)
                    Text(seatLabel(for: selectedAgent))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(SLMistPalette.secondaryInk)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(SLMistPalette.ceramicGrey, in: Capsule())
                    Spacer(minLength: 6)
                    Text(stateLabel(for: state))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(SLMistPalette.secondaryInk)
                }

                Text("当前为本机手绘舞台预览。连接电脑后可实时同步 \(selectedAgent.title) 终端对话与白板派单状态。")
                    .font(.caption)
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .lineSpacing(3)

                SLSecondaryCapsuleButton(
                    title: "连接 \(selectedAgent.title) 在线窗口",
                    symbol: "arrow.up.right",
                    variant: .hairline
                ) {
                    onConnectRemote(selectedAgent)
                }
            }
        }
    }

    private func partnerRow(_ agent: StudioAgentID) -> some View {
        let active: Bool = selectedAgent == agent
        let state: StudioAgentWorkState = activeStates[agent] ?? .idle
        return Button {
            selectedAgent = agent
            statusHint = "已选中 \(agent.title)"
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(dotColor(for: state))
                    .frame(width: 6.5, height: 6.5)
                Text(agent.title)
                    .font(.subheadline.weight(active ? .semibold : .medium))
                    .foregroundStyle(SLMistPalette.ink)
                Text(seatLabel(for: agent))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(SLMistPalette.secondaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(SLMistPalette.ceramicGrey, in: Capsule())
                Spacer(minLength: 8)
                Text(stateLabel(for: state))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(active ? SLMistPalette.obsidianText : SLMistPalette.secondaryInk)
                    .padding(.horizontal, active ? 10 : 0)
                    .padding(.vertical, active ? 4 : 0)
                    .background {
                        if active {
                            Capsule().fill(SLMistPalette.obsidian)
                        }
                    }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var landscapePartnerStrip: some View {
        HStack(spacing: 4) {
            ForEach(StudioAgentID.allCases) { agent in
                let active: Bool = selectedAgent == agent
                let state: StudioAgentWorkState = activeStates[agent] ?? .idle
                Button {
                    selectedAgent = agent
                    statusHint = "已选中 \(agent.title)"
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(dotColor(for: state)).frame(width: 6, height: 6)
                        Text(agent.title)
                            .font(.caption.weight(active ? .semibold : .medium))
                            .foregroundStyle(active ? SLMistPalette.obsidianText : SLMistPalette.secondaryInk)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(active ? SLMistPalette.obsidian : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background {
            Capsule()
                .fill(SLMistPalette.panelSolid)
                .overlay { Capsule().strokeBorder(SLMistPalette.panelOuterStroke, lineWidth: 1) }
                .shadow(color: SLMistPalette.panelAmbientShadow, radius: 14, y: 6)
        }
    }

    private func seatLabel(for agent: StudioAgentID) -> String {
        switch agent {
        case .muse: "白板区"
        case .antigravity: "前左桌"
        case .codex: "主大屏"
        case .dsh: "前右桌"
        case .doubao: "咖啡吧"
        }
    }

    private func dotColor(for state: StudioAgentWorkState) -> Color {
        switch state {
        case .thinking, .streaming: SLMistPalette.working
        case .waiting: SLMistPalette.ink
        case .completed: SLMistPalette.online
        case .overworked: SLMistPalette.danger
        case .idle, .resting: SLMistPalette.tertiaryInk.opacity(0.55)
        }
    }

    private func stateLabel(for state: StudioAgentWorkState) -> String {
        switch state {
        case .thinking(let s), .streaming(let s): s ?? "在岗"
        case .waiting: "待查看"
        case .completed: "已完成"
        case .overworked: "过劳"
        case .resting: "休息中"
        case .idle: "待命"
        }
    }
}
