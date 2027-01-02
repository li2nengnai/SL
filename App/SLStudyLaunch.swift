import QuartzCore
import SwiftUI
import UIKit

enum SLStudyLaunchSpec {
    static let tapMoveTolerance: CGFloat = 10
    static let verticalLockDistance: CGFloat = 10
    static let verticalSlopeRatio: CGFloat = 1.35
    static let triggerThreshold: CGFloat = 96
    static let hapticReleaseThreshold: CGFloat = 80
    static let velocityAssistedMinPull: CGFloat = 64
    static let velocityAssistedMinSpeed: CGFloat = 700
    static let velocityAssistedMinCombined: CGFloat = 140
    static let longPressDuration: TimeInterval = 0.38
    static let pullFadeSpan: CGFloat = 0.40
}

enum SLStudyLaunchGeometry {
    /// Exact capsule hit test in global coordinates matching the main action button shape.
    static func capsuleContains(_ point: CGPoint, in rect: CGRect) -> Bool {
        guard !rect.isEmpty, rect.contains(point) else { return false }
        let radius = min(rect.width, rect.height) * 0.5
        let clampedX = min(max(point.x, rect.minX + radius), rect.maxX - radius)
        let clampedY = min(max(point.y, rect.minY + radius), rect.maxY - radius)
        let dx = point.x - clampedX
        let dy = point.y - clampedY
        return (dx * dx + dy * dy) <= (radius * radius)
    }

    enum Decision: Equatable {
        case pending
        case locked(pull: CGFloat)
        case rejected
    }

    /// Travel distance `D = clamp(0.26 * rootHeight, 200, 252)` used for normalized pull progress `p`.
    static func travelDistance(forViewportHeight height: CGFloat) -> CGFloat {
        min(252.0, max(200.0, 0.26 * max(1.0, height)))
    }

    /// Evaluates upward pull lock. Horizontal movement after lock never switches target or unlocks.
    static func evaluate(dx: CGFloat, dy: CGFloat, alreadyLocked: Bool) -> Decision {
        let upward = -dy
        if alreadyLocked {
            return .locked(pull: max(0, upward))
        }
        if upward >= SLStudyLaunchSpec.verticalLockDistance &&
            upward >= SLStudyLaunchSpec.verticalSlopeRatio * abs(dx) {
            return .locked(pull: upward)
        }
        if abs(dx) > SLStudyLaunchSpec.verticalLockDistance || dy > SLStudyLaunchSpec.verticalLockDistance {
            return .rejected
        }
        return .pending
    }

    /// Normalized progress `p = clamp((u - 10) / D, 0, 1)`.
    static func progress(forPull pull: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        let d = travelDistance(forViewportHeight: viewportHeight)
        return min(1, max(0, (pull - SLStudyLaunchSpec.verticalLockDistance) / d))
    }

    /// Commit decision on release: `u >= 96`, or `u >= 64 && v >= 700 && u + 0.10 * v >= 140`.
    static func shouldCommit(pull: CGFloat, upwardVelocity: CGFloat) -> Bool {
        if pull >= SLStudyLaunchSpec.triggerThreshold {
            return true
        }
        return pull >= SLStudyLaunchSpec.velocityAssistedMinPull &&
            upwardVelocity >= SLStudyLaunchSpec.velocityAssistedMinSpeed &&
            (pull + 0.10 * upwardVelocity) >= SLStudyLaunchSpec.velocityAssistedMinCombined
    }

    /// Smoothstep `s(a, b, x)` clamped to `0...1`.
    static func smoothstep(edge0: CGFloat, edge1: CGFloat, x: CGFloat) -> CGFloat {
        guard edge1 > edge0 else { return x >= edge1 ? 1 : 0 }
        let t = min(1, max(0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3 - 2 * t)
    }

    /// Smoothstep exit curve `f = t²(3 - 2t)` where `t = clamp(p / 0.40, 0, 1)`.
    static func exitFade(forProgress progress: CGFloat) -> CGFloat {
        smoothstep(edge0: 0, edge1: SLStudyLaunchSpec.pullFadeSpan, x: min(1, max(0, progress)))
    }

    /// Pull-up destination is strictly `"learn"` from any non-learn space when `"learn"` is visible.
    /// Already being in `"learn"` disables pull-up entry (tap and 380ms long-press remain active).
    static func pullDestinationSpaceID(activeSpaceID: String, visibleSpaces: [Space]) -> String? {
        guard activeSpaceID != "learn" else { return nil }
        return visibleSpaces.contains(where: { $0.id == "learn" }) ? "learn" : nil
    }
}

struct SLStudyLaunchSession: Equatable {
    enum Phase: Equatable {
        case idle
        case tracking
        case locked
        case longPressed
        case committing
        case rejected
    }

    var phase: Phase = .idle
    var startedInCapsule = false
    var gestureConsumed = false
    var pull: CGFloat = 0
    var viewportHeight: CGFloat = 852
    var originSpaceID: String? = nil
    var lockedDestinationSpaceID: String? = nil
    var didTriggerHaptic = false
    var suppressTapUntil: Date? = nil

    var shouldSuppressTap: Bool {
        guard let until = suppressTapUntil else { return false }
        return Date() < until
    }

    var progress: CGFloat {
        SLStudyLaunchGeometry.progress(forPull: pull, viewportHeight: viewportHeight)
    }

    var reachedThreshold: Bool {
        pull >= SLStudyLaunchSpec.triggerThreshold
    }

    /// True while pulling up or finishing commit into the single hosted Study Hall.
    var isPullPresentationActive: Bool {
        phase == .locked || phase == .committing
    }

    /// Hides the static source button face once pull takes ownership so a second black capsule never remains at the bottom.
    var hidesSourceMainAction: Bool {
        phase == .locked || phase == .committing
    }

    var exitFade: CGFloat {
        switch phase {
        case .committing:
            return 1
        case .locked:
            return SLStudyLaunchGeometry.exitFade(forProgress: progress)
        default:
            return 0
        }
    }

    /// Opacity of the single real Study Hall surface during upward pull (`0.12 ... 0.82` smoothstep).
    var hallRevealOpacity: Double {
        switch phase {
        case .committing:
            return 1.0
        case .locked:
            return Double(SLStudyLaunchGeometry.smoothstep(edge0: 0.12, edge1: 0.82, x: progress))
        default:
            return 0.0
        }
    }

    mutating func beginTouch() {
        phase = .tracking
        startedInCapsule = true
        gestureConsumed = false
        pull = 0
        originSpaceID = nil
        lockedDestinationSpaceID = nil
        didTriggerHaptic = false
    }

    mutating func lockPull(originSpaceID: String, destinationSpaceID: String, viewportHeight: CGFloat) {
        phase = .locked
        gestureConsumed = true
        self.originSpaceID = originSpaceID
        lockedDestinationSpaceID = destinationSpaceID
        self.viewportHeight = max(1, viewportHeight)
    }

    /// Updates upward pull distance and returns `true` only on the rising crossing of `96pt` (resetting below `80pt`).
    @discardableResult
    mutating func updatePull(_ nextPull: CGFloat, viewportHeight: CGFloat) -> Bool {
        self.viewportHeight = max(1, viewportHeight)
        pull = max(0, nextPull)
        if pull < SLStudyLaunchSpec.hapticReleaseThreshold {
            didTriggerHaptic = false
            return false
        }
        if pull >= SLStudyLaunchSpec.triggerThreshold && !didTriggerHaptic {
            didTriggerHaptic = true
            return true
        }
        return false
    }

    /// Locks commit into the single Study Hall destination without changing destination or spawning a separate preview.
    mutating func lockCommit(originSpaceID: String, destinationSpaceID: String = "learn") {
        phase = .committing
        self.originSpaceID = originSpaceID
        lockedDestinationSpaceID = destinationSpaceID
    }

    mutating func armTapSuppression(_ duration: TimeInterval = 0.35) {
        let target = Date().addingTimeInterval(duration)
        if let current = suppressTapUntil, current > target { return }
        suppressTapUntil = target
    }

    mutating func reset(clearSuppression: Bool = false) {
        phase = .idle
        startedInCapsule = false
        gestureConsumed = false
        pull = 0
        originSpaceID = nil
        lockedDestinationSpaceID = nil
        didTriggerHaptic = false
        if clearSuppression {
            suppressTapUntil = nil
        }
    }
}

/// Exact R3 continuous morph state from pure-black button rect `B` to focal curved glass center `C` (Spec 4.3).
struct SLStudyLaunchMorphState: Equatable {
    let progress: CGFloat               // p in [0, 1]
    let center: CGPoint                 // focal slice center in root viewport coords
    let width: CGFloat                  // B.width -> 152*b
    let height: CGFloat                 // B.height -> 178*b + 10*b*sin^2(pi*p)
    let cornerRadius: CGFloat           // B.height/2 -> 12*b
    let curvatureWeight: CGFloat        // s(0.19, 0.72, p)
    let blackBacking: CGFloat           // 1 - s(0.19, 0.72, p)
    let perspectiveWeight: CGFloat      // s(0.28, 0.88, p)
    let neighborSpread: CGFloat         // s(0.35, 0.91, p)
    let neighborOpacity: CGFloat        // s(0.39, 0.76, p)
    let buttonGlyphOpacity: CGFloat     // 1 - s(0.00, 0.16, p)
    let homeFadeOut: CGFloat            // 1 - s(0.08, 0.42, p)
    let backdropAlpha: CGFloat          // s(0.12, 0.82, p)
    let labelOpacity: CGFloat           // s(0.62, 1.00, p)
    let topBarOpacity: CGFloat          // s(0.70, 0.92, p)
    let detailOpacity: CGFloat          // s(0.72, 1.00, p)
    let detailOffsetY: CGFloat          // 12 * (1 - s(0.72, 1.00, p))
    let usedReducedMotionPath: Bool
}

enum SLStudyLaunchMorphMath {
    static let commitOmega: Double = 21.0
    static let cancelOmega: Double = 25.0
    static let dampingZeta: Double = 1.00

    /// Evaluates the exact Spec 4.3 trajectory `g(p) = r·p + (3−2r)·p² + (r−2)·p³` and all 6 morph segments.
    /// Automatically falls back to the non-overshooting reduced-motion path when `reduceMotion` is enabled
    /// or on ultra-short viewports where `B.midY − C.y < D/2`.
    static func evaluate(
        progress rawP: CGFloat,
        buttonRect B: CGRect,
        targetCenter C: CGPoint,
        stageScaleB b: CGFloat,
        viewportHeight: CGFloat,
        reduceMotion: Bool
    ) -> SLStudyLaunchMorphState {
        let p = min(1.0, max(0.0, rawP))
        let D = SLStudyLaunchGeometry.travelDistance(forViewportHeight: viewportHeight)
        let dySpan = B.midY - C.y
        let shortGuard = dySpan < (D * 0.5)
        let useReduced = reduceMotion || shortGuard

        let s = SLStudyLaunchGeometry.smoothstep

        if useReduced {
            let fade = s(0.0, 1.0, p)
            let targetW = SLGlassArchiveProjection.sliceBaseWidth * b
            let targetH = SLGlassArchiveProjection.sliceBaseHeight * b
            let targetR = SLGlassArchiveProjection.sliceCornerRadius * b
            return SLStudyLaunchMorphState(
                progress: p,
                center: C,
                width: targetW,
                height: targetH,
                cornerRadius: targetR,
                curvatureWeight: 1.0,
                blackBacking: 0.0,
                perspectiveWeight: 1.0,
                neighborSpread: 1.0,
                neighborOpacity: fade,
                buttonGlyphOpacity: 1.0 - s(0.0, 0.30, p),
                homeFadeOut: 1.0 - s(0.0, 0.45, p),
                backdropAlpha: fade,
                labelOpacity: s(0.45, 1.0, p),
                topBarOpacity: s(0.50, 1.0, p),
                detailOpacity: s(0.50, 1.0, p),
                detailOffsetY: 0,
                usedReducedMotionPath: true
            )
        }

        let r = D / dySpan
        let g = r * p + (3.0 - 2.0 * r) * p * p + (r - 2.0) * p * p * p
        let y = B.midY + (C.y - B.midY) * g
        let x = B.midX + (C.x - B.midX) * s(0.04, 0.88, p)

        let geomT = s(0.12, 0.76, p)
        let sinPiP = sin(CGFloat.pi * p)
        let targetW = SLGlassArchiveProjection.sliceBaseWidth * b
        let targetH = SLGlassArchiveProjection.sliceBaseHeight * b
        let targetR = SLGlassArchiveProjection.sliceCornerRadius * b
        let startR = min(27.0, B.height * 0.5)

        let width = B.width + (targetW - B.width) * geomT
        let height = B.height + (targetH - B.height) * geomT + 10.0 * b * sinPiP * sinPiP
        let cornerRadius = startR + (targetR - startR) * geomT

        let curv = s(0.19, 0.72, p)
        let detailReveal = s(0.72, 1.0, p)

        return SLStudyLaunchMorphState(
            progress: p,
            center: CGPoint(x: x, y: y),
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            curvatureWeight: curv,
            blackBacking: 1.0 - curv,
            perspectiveWeight: s(0.28, 0.88, p),
            neighborSpread: s(0.35, 0.91, p),
            neighborOpacity: s(0.39, 0.76, p),
            buttonGlyphOpacity: 1.0 - s(0.0, 0.16, p),
            homeFadeOut: 1.0 - s(0.08, 0.42, p),
            backdropAlpha: s(0.12, 0.82, p),
            labelOpacity: s(0.62, 1.0, p),
            topBarOpacity: s(0.70, 0.92, p),
            detailOpacity: detailReveal,
            detailOffsetY: 12.0 * (1.0 - detailReveal),
            usedReducedMotionPath: false
        )
    }
}

/// Weak main-actor proxy for `SLStudyLaunchController`'s `CADisplayLink`.
@MainActor
private final class SLLaunchDisplayLinkProxy: NSObject {
    weak var owner: SLStudyLaunchController?

    init(owner: SLStudyLaunchController) {
        self.owner = owner
    }

    @objc func step(_ link: CADisplayLink) {
        owner?.advanceClock(to: link.targetTimestamp)
    }
}

/// Single analytic-spring clock driving R3 pull-up commit (`ω=21, ζ=1.00`), cancel (`ω=25, ζ=1.00`),
/// close reverse (`ω=25, ζ=1.00`), and seamless mid-flight re-grab without position jump.
@MainActor
final class SLStudyLaunchController: ObservableObject {
    enum Mode: Equatable {
        case idle
        case dragging
        case committing
        case canceling
        case closing
    }

    @Published private(set) var mode: Mode = .idle
    @Published private(set) var morphProgress: CGFloat = 0
    @Published private(set) var morphVelocity: CGFloat = 0
    @Published private(set) var hasPresentedMorphFrame: Bool = false

    var isMorphActive: Bool { mode != .idle }

    private var activeSpring: SLArchiveSpring?
    private var springStartTime: CFTimeInterval = 0
    private var reducedFadeDuration: Double?
    private var reducedFadeStartP: Double = 0
    private var reducedFadeTargetP: Double = 0
    private var completionHandler: (() -> Void)?
    private var regrabAnchorPull: CGFloat = 0
    private var regrabBaseProgress: CGFloat = 0
    private let displayLinkHandle = SLArchiveDisplayLinkHandle()

    func markMorphFramePresented() {
        if !hasPresentedMorphFrame {
            hasPresentedMorphFrame = true
        }
    }

    /// Starts dragging from rest (`p = 0`) OR seamlessly re-grabs mid-flight from current `(p, vp)` (Spec 4.1).
    func beginOrRegrabDrag(currentPull: CGFloat, viewportHeight: CGFloat) {
        stopClock()
        activeSpring = nil
        reducedFadeDuration = nil
        completionHandler = nil
        let wasInFlight = (mode == .committing || mode == .canceling || mode == .closing)
        mode = .dragging
        if wasInFlight {
            regrabBaseProgress = morphProgress
            regrabAnchorPull = currentPull
        } else {
            regrabBaseProgress = 0
            regrabAnchorPull = SLStudyLaunchSpec.verticalLockDistance
            morphProgress = SLStudyLaunchGeometry.progress(forPull: currentPull, viewportHeight: viewportHeight)
            hasPresentedMorphFrame = false
        }
        morphVelocity = 0
    }

    /// Direct finger sampling during drag — zero implicit SwiftUI animation.
    func updateDrag(pull: CGFloat, viewportHeight: CGFloat) {
        guard mode == .dragging else { return }
        let d = SLStudyLaunchGeometry.travelDistance(forViewportHeight: viewportHeight)
        let nextP = regrabBaseProgress + (pull - regrabAnchorPull) / d
        morphProgress = min(1.0, max(0.0, nextP))
    }

    // A re-grab starts at the displayed position, even when the new finger travels downward.
    func effectivePull(viewportHeight: CGFloat) -> CGFloat {
        SLStudyLaunchSpec.verticalLockDistance + morphProgress * SLStudyLaunchGeometry.travelDistance(forViewportHeight: viewportHeight)
    }

    /// Release above threshold: critically damped spring `ω = 21, ζ = 1.00` from current `(p, v/D)` to `1`.
    func commit(
        upwardVelocity: CGFloat,
        viewportHeight: CGFloat,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime(),
        onComplete: @escaping () -> Void
    ) {
        let d = SLStudyLaunchGeometry.travelDistance(forViewportHeight: viewportHeight)
        var vp = Double(upwardVelocity / d)
        if morphProgress >= 0.995 { vp = min(0, vp) }
        launchTransition(
            mode: .committing,
            target: 1.0,
            initialVelocity: max(0.0, vp),
            omega: SLStudyLaunchMorphMath.commitOmega,
            reduceMotion: reduceMotion,
            now: now,
            onComplete: onComplete
        )
    }

    /// Release below threshold: critically damped spring `ω = 25, ζ = 1.00` from current `(p, v/D)` back to `0`.
    func cancel(
        upwardVelocity: CGFloat,
        viewportHeight: CGFloat,
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime(),
        onComplete: @escaping () -> Void
    ) {
        let d = SLStudyLaunchGeometry.travelDistance(forViewportHeight: viewportHeight)
        var vp = Double(upwardVelocity / d)
        if morphProgress <= 0.005 { vp = max(0, vp) }
        launchTransition(
            mode: .canceling,
            target: 0.0,
            initialVelocity: vp,
            omega: SLStudyLaunchMorphMath.cancelOmega,
            reduceMotion: reduceMotion,
            now: now,
            onComplete: onComplete
        )
    }

    /// Reverse close from settled transient Study Hall (`p = 1`) smoothly back into origin button `B` (`p = 0`).
    func beginReverseClose(
        reduceMotion: Bool,
        now: CFTimeInterval = CACurrentMediaTime(),
        onComplete: @escaping () -> Void
    ) {
        morphProgress = 1.0
        morphVelocity = 0
        hasPresentedMorphFrame = false
        launchTransition(
            mode: .closing,
            target: 0.0,
            initialVelocity: 0.0,
            omega: SLStudyLaunchMorphMath.cancelOmega,
            reduceMotion: reduceMotion,
            now: now,
            onComplete: onComplete
        )
    }

    func reset() {
        stopClock()
        activeSpring = nil
        reducedFadeDuration = nil
        completionHandler = nil
        mode = .idle
        morphProgress = 0
        morphVelocity = 0
        hasPresentedMorphFrame = false
        regrabAnchorPull = 0
        regrabBaseProgress = 0
    }

    private func launchTransition(
        mode nextMode: Mode,
        target: Double,
        initialVelocity: Double,
        omega: Double,
        reduceMotion: Bool,
        now: CFTimeInterval,
        onComplete: @escaping () -> Void
    ) {
        stopClock()
        self.mode = nextMode
        self.completionHandler = onComplete
        self.springStartTime = now
        if reduceMotion {
            self.activeSpring = nil
            self.reducedFadeDuration = 0.14
            self.reducedFadeStartP = Double(morphProgress)
            self.reducedFadeTargetP = target
        } else {
            self.reducedFadeDuration = nil
            self.activeSpring = SLArchiveSpring(
                omega: omega,
                zeta: SLStudyLaunchMorphMath.dampingZeta,
                initialPosition: Double(morphProgress),
                initialVelocity: initialVelocity,
                target: target
            )
        }
        startClock()
    }

    /// Deterministic clock advancement driven by `CADisplayLink` at runtime and directly testable in `Check.swift`.
    func advanceClock(to timestamp: CFTimeInterval) {
        if let duration = reducedFadeDuration {
            let elapsed = max(0.0, timestamp - springStartTime)
            let t = min(1.0, elapsed / max(0.01, duration))
            let val = reducedFadeStartP + (reducedFadeTargetP - reducedFadeStartP) * t
            morphProgress = CGFloat(min(1.0, max(0.0, val)))
            morphVelocity = 0
            if t >= 1.0 {
                finishTransition(finalValue: reducedFadeTargetP)
            }
            return
        }

        guard let spring = activeSpring else {
            stopClock()
            return
        }
        let elapsed = max(0.0, timestamp - springStartTime)
        let sample = spring.sample(at: elapsed)
        morphProgress = CGFloat(min(1.0, max(0.0, sample.position)))
        morphVelocity = CGFloat(sample.velocity)

        if abs(sample.position - spring.target) < 0.0025 && abs(sample.velocity) < 0.025 {
            finishTransition(finalValue: spring.target)
        }
    }

    private func finishTransition(finalValue: Double) {
        stopClock()
        activeSpring = nil
        reducedFadeDuration = nil
        morphProgress = CGFloat(finalValue)
        morphVelocity = 0
        let handler = completionHandler
        completionHandler = nil
        mode = .idle
        hasPresentedMorphFrame = false
        handler?()
    }

    private func startClock() {
        guard displayLinkHandle.link == nil else { return }
        let proxy = SLLaunchDisplayLinkProxy(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(SLLaunchDisplayLinkProxy.step(_:)))
        let maxFPS = Float(max(60, UIScreen.main.maximumFramesPerSecond))
        if ProcessInfo.processInfo.isLowPowerModeEnabled || maxFPS <= 60 {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        } else {
            let cap = min(120, maxFPS)
            link.preferredFrameRateRange = CAFrameRateRange(minimum: min(80, cap), maximum: cap, preferred: cap)
        }
        link.add(to: .main, forMode: .common)
        displayLinkHandle.link = link
    }

    private func stopClock() {
        displayLinkHandle.invalidate()
    }
}

/// Unified R3 morph overlay: renders the continuous pure-black capsule -> 3D curved glass morph via shared Metal
/// (`SLArchiveMorphMetalView`) when available and `!reduceTransparency`, with a pixel-aligned SwiftUI fallback otherwise.
struct SLStudyLaunchCapsuleBridge: View {
    let items: [SLGlassArchiveItem]
    let focusIndex: Int
    let buttonRectInRoot: CGRect
    let stageRectInRoot: CGRect
    let rootViewportSize: CGSize
    let morphProgress: CGFloat
    let title: String
    let icon: String
    let lowPower: Bool
    let isFirstHandoffFrame: Bool
    let onPresented: () -> Void

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var computedMorphState: SLStudyLaunchMorphState {
        let stageW = max(240.0, stageRectInRoot.width)
        let stageH = max(208.0, stageRectInRoot.height)
        let clampedIdx = min(max(0, focusIndex), max(0, items.count - 1))
        let focalPose = SLGlassArchiveProjection.pose(
            index: clampedIdx,
            q: Double(clampedIdx),
            stageWidth: stageW,
            stageHeight: stageH,
            inspectProgress: 0.0
        )
        let targetCenter = CGPoint(
            x: stageRectInRoot.minX + focalPose.centerX,
            y: stageRectInRoot.minY + focalPose.centerY
        )
        return SLStudyLaunchMorphMath.evaluate(
            progress: morphProgress,
            buttonRect: buttonRectInRoot,
            targetCenter: targetCenter,
            stageScaleB: focalPose.scaleB,
            viewportHeight: max(1.0, rootViewportSize.height),
            reduceMotion: reduceMotion
        )
    }

    var body: some View {
        let state = computedMorphState
        if SLArchiveMetalContext.shared.isAvailable && !reduceTransparency && !state.usedReducedMotionPath && !items.isEmpty {
            SLArchiveMorphMetalView(
                items: items,
                focusIndex: focusIndex,
                stageRectInRoot: stageRectInRoot,
                morphState: state,
                buttonTitle: title,
                buttonIcon: icon,
                lowPower: lowPower,
                isFirstHandoffFrame: isFirstHandoffFrame,
                onPresented: onPresented
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        } else {
            fallbackMorphBody(state: state)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear {
                    onPresented()
                }
        }
    }

    @ViewBuilder
    private func fallbackMorphBody(state: SLStudyLaunchMorphState) -> some View {
        let hairline = 1.0 / max(1.0, displayScale)
        let shape = RoundedRectangle(cornerRadius: state.cornerRadius, style: .continuous)
        let clampedIdx = min(max(0, focusIndex), max(0, items.count - 1))
        let accent = items.indices.contains(clampedIdx)
            ? SLArchiveOpticalPalette.lightColor(items[clampedIdx].kind)
            : SLArchiveOpticalPalette.lightColor(.practice)

        ZStack {
            LinearGradient(
                colors: [SLArchiveOpticalPalette.voidTop, SLArchiveOpticalPalette.voidMid, SLArchiveOpticalPalette.voidBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .opacity(Double(state.backdropAlpha))

            if !state.usedReducedMotionPath {
                ZStack {
                    shape.fill(Color.black.opacity(Double(max(0.25, state.blackBacking))))
                    shape.fill(accent.opacity(Double(0.22 * state.curvatureWeight)))
                    shape.strokeBorder(
                        Color.white.opacity(Double(0.16 + 0.54 * state.curvatureWeight)),
                        lineWidth: hairline
                    )
                    if state.buttonGlyphOpacity > 0.01 {
                        HStack(spacing: 9) {
                            Image(systemName: icon)
                                .font(.system(size: 18, weight: .medium))
                            Text(title)
                                .font(.system(size: 17, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundStyle(Color(red: 248.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0))
                        .opacity(Double(state.buttonGlyphOpacity))
                    }
                }
                .frame(width: state.width, height: state.height)
                .position(state.center)
            }
        }
    }
}

// MARK: - Compact Universal Panel (380ms Long Press)

struct SLUniversalActionPanel: View {
    let spaces: [Space]
    let activeSpaceID: String
    let canResetPrimary: Bool
    let coreActions: [SLCoreActionSpec]
    let onSelectSpace: (Space) -> Void
    let onCreateSpace: () -> Void
    let onTriggerAction: (SLCoreActionSpec) -> Void
    let onOpenRecent: () -> Void
    let onResetPrimary: () -> Void
    let onOpenAllSpaces: () -> Void
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @GestureState private var dragOffset: CGFloat = 0

    private static let backdropMist = Color(red: 16.0 / 255.0, green: 23.0 / 255.0, blue: 36.0 / 255.0)
    private let panelShape = RoundedRectangle(cornerRadius: 30, style: .continuous)

    var body: some View {
        ZStack(alignment: .bottom) {
            Self.backdropMist
                .opacity(0.24 * (1 - min(0.75, Double(dragOffset) / 300)))
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)
                .accessibilityLabel("关闭万能面板")
                .accessibilityAddTraits(.isButton)

            panelCard
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .offset(y: dragOffset)
                .animation(dragOffset == 0 && !reduceMotion ? SLStudyMotion.settle : nil, value: dragOffset == 0)
                .simultaneousGesture(dismissDragGesture)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity
                            .combined(with: .scale(scale: 0.95, anchor: .bottom))
                            .combined(with: .offset(y: 18))
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("universal-action-panel")
        .accessibilityAction(.escape) { onDismiss() }
    }

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($dragOffset) { value, offset, _ in
                let dy = value.translation.height
                guard offset > 0 || dy > abs(value.translation.width) * 1.25 else { return }
                offset = max(0, dy)
            }
            .onEnded { value in
                guard value.translation.height > abs(value.translation.width) * 1.25 else { return }
                if value.translation.height > 56 || value.predictedEndTranslation.height > 140 {
                    onDismiss()
                }
            }
    }

    private var panelCard: some View {
        let hairline = 1.0 / max(1.0, displayScale)
        return VStack(spacing: 12) {
            Capsule()
                .fill(Color.primary.opacity(0.24))
                .frame(width: 34, height: 4)
                .padding(.top, 8)
                .accessibilityHidden(true)

            spaceRow

            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: hairline)

            coreActionsGrid

            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: hairline)

            footerLinksRow
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(SLUniversalRegularGlassModifier(shape: panelShape, scheme: scheme, reduceTransparency: reduceTransparency))
        .background {
            if activeSpaceID == "learn" {
                panelShape.fill(scheme == .dark ? SLPalette.charcoal : SLPalette.paper)
            }
        }
    }

    @ViewBuilder
    private var spaceRow: some View {
        if spaces.count > 4 {
            scrollingSpaceRow
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(spaces) { space in
                        spaceChip(space, flexible: true)
                    }
                    addSpaceButton
                }
                scrollingSpaceRow
            }
        }
    }

    private var scrollingSpaceRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(spaces) { space in
                        spaceChip(space, flexible: false).id(space.id)
                    }
                    addSpaceButton
                }
                .padding(.horizontal, 2)
            }
            .onAppear { proxy.scrollTo(activeSpaceID, anchor: .center) }
        }
    }

    private func spaceChip(_ space: Space, flexible: Bool) -> some View {
        let isCurrent = space.id == activeSpaceID
        return Button {
            onSelectSpace(space)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: space.icon)
                    .font(.system(size: 12.5, weight: isCurrent ? .semibold : .medium))
                Text(space.name)
                    .font(.footnote.weight(isCurrent ? .semibold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isCurrent ? Color(red: 248.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0) : Color.primary)
            .padding(.horizontal, 11)
            .frame(maxWidth: flexible ? .infinity : nil, minHeight: 44)
            .background {
                if isCurrent {
                    Capsule(style: .continuous).fill(Color.black)
                } else {
                    Capsule(style: .continuous).fill(Color.primary.opacity(0.07))
                }
            }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("universal-space-" + space.id)
    }

    private var addSpaceButton: some View {
        Button {
            SLStudyHaptics.triggerShortPress()
            onCreateSpace()
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 40, height: 40)
                .background(Color.primary.opacity(0.07), in: Circle())
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("新建空间")
        .accessibilityIdentifier("universal-add-space")
    }

    private var coreActionsGrid: some View {
        let items = Array(coreActions.prefix(4))
        let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(items) { action in
                Button {
                    SLStudyHaptics.triggerShortPress()
                    onTriggerAction(action)
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: action.icon)
                            .font(.system(size: 15, weight: .medium))
                            .frame(width: 22)
                        Text(action.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(
                        Color.primary.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("universal-action-" + action.id)
            }
        }
    }

    private var footerLinksRow: some View {
        HStack(spacing: 6) {
            footerLinkButton(title: "最近打开", icon: "clock.arrow.circlepath", id: "universal-recent", action: onOpenRecent)

            footerLinkButton(
                title: "恢复空间默认",
                icon: "arrow.uturn.backward",
                id: "universal-reset-primary",
                dimmed: !canResetPrimary,
                action: onResetPrimary
            )

            footerLinkButton(title: "全部空间", icon: "square.grid.2x2", id: "universal-all-spaces", action: onOpenAllSpaces)
        }
    }

    private func footerLinkButton(
        title: String,
        icon: String,
        id: String,
        dimmed: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            SLStudyHaptics.triggerShortPress()
            action()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(Color.primary.opacity(dimmed ? 0.45 : 0.84))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(dimmed)
        .accessibilityIdentifier(id)
    }
}

private struct SLUniversalRegularGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let scheme: ColorScheme
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(
                    scheme == .dark
                        ? Color(red: 0.141, green: 0.149, blue: 0.161)
                        : Color(red: 0.953, green: 0.945, blue: 0.925),
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                }
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                content.glassEffect(.regular, in: shape)
            } else {
                fallbackRegularMaterial(content)
            }
            #else
            fallbackRegularMaterial(content)
            #endif
        }
    }

    private func fallbackRegularMaterial(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.48), Color.white.opacity(0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
            }
            .shadow(color: Color.black.opacity(0.22), radius: 22, x: 0, y: 12)
    }
}

enum SLStudyHaptics {
    @MainActor
    static func triggerShortPress() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    @MainActor
    static func triggerLongPress() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()
    }

    @MainActor
    static func triggerThreshold() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    @MainActor
    static func triggerSelection() {
        let generator = UISelectionFeedbackGenerator()
        generator.selectionChanged()
    }
}
