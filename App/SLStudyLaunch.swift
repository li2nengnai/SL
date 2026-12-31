import SwiftUI
import UIKit

enum SLStudyLaunchSpec {
    static let tapMoveTolerance: CGFloat = 10
    static let verticalLockDistance: CGFloat = 12
    static let verticalSlopeRatio: CGFloat = 1.35
    static let triggerThreshold: CGFloat = 96
    static let maxStretch: CGFloat = 144
    static let horizontalStepDistance: CGFloat = 64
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

    static func evaluate(dx: CGFloat, dy: CGFloat, alreadyLocked: Bool) -> Decision {
        let upward = -dy
        if alreadyLocked {
            return .locked(pull: min(SLStudyLaunchSpec.maxStretch, max(0, upward)))
        }
        if upward >= SLStudyLaunchSpec.verticalLockDistance &&
            upward >= SLStudyLaunchSpec.verticalSlopeRatio * abs(dx) {
            return .locked(pull: min(SLStudyLaunchSpec.maxStretch, upward))
        }
        if abs(dx) > SLStudyLaunchSpec.verticalLockDistance || dy > SLStudyLaunchSpec.verticalLockDistance {
            return .rejected
        }
        return .pending
    }

    /// Smoothstep exit curve `f = t²(3 - 2t)` where `t = clamp(p / 0.40, 0, 1)`.
    /// Reaches `1.0` at `pull = 38.4pt` (`p = 0.40`).
    static func exitFade(forProgress progress: CGFloat) -> CGFloat {
        let clamped = min(1, max(0, progress))
        let t = min(1, max(0, clamped / SLStudyLaunchSpec.pullFadeSpan))
        return t * t * (3 - 2 * t)
    }

    /// Steps horizontally through destination spaces every `64pt` after vertical pull lock.
    static func scrubbedSpaceID(deltaX: CGFloat, baseID: String?, candidates: [Space]) -> String? {
        guard !candidates.isEmpty else { return nil }
        let baseIndex = candidates.firstIndex(where: { $0.id == baseID }) ?? 0
        let stepOffset = Int((deltaX / SLStudyLaunchSpec.horizontalStepDistance).rounded(.towardZero))
        let count = candidates.count
        let resolvedIndex = ((baseIndex + stepOffset) % count + count) % count
        return candidates[resolvedIndex].id
    }

    struct ArchiveMorphWeights: Equatable {
        /// `0.00 ... 0.15`: Pure-black capsule stretch
        let capsuleStretch: CGFloat
        /// `0.15 ... 0.40`: Lift & dark mist establishment
        let liftAndMist: CGFloat
        /// `0.40 ... 0.65`: Curved glass folder & 3 inner paper sheets fan-out
        let glassFolderAndPages: CGFloat
        /// `0.65 ... 1.00`: Central 50° focal slice & neighbor glass plates separation
        let sliceSeparation: CGFloat
    }

    private static func smoothRamp(_ value: CGFloat, start: CGFloat, end: CGFloat) -> CGFloat {
        guard end > start else { return value >= end ? 1 : 0 }
        let t = min(1, max(0, (value - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    static func archiveMorphWeights(forProgress progress: CGFloat) -> ArchiveMorphWeights {
        let p = min(1, max(0, progress))
        return ArchiveMorphWeights(
            capsuleStretch: smoothRamp(p, start: 0.00, end: 0.15),
            liftAndMist: smoothRamp(p, start: 0.15, end: 0.40),
            glassFolderAndPages: smoothRamp(p, start: 0.40, end: 0.65),
            sliceSeparation: smoothRamp(p, start: 0.65, end: 1.00)
        )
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
    var lockTranslationX: CGFloat = 0
    var basePreselectedSpaceID: String? = nil
    var preselectedSpaceID: String? = nil
    var lockedPreviewTarget: SLPullPreviewTarget? = nil
    var lockedDestinationSpaceID: String? = nil
    var lockedArchiveFocusIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    var didTriggerHaptic = false
    var isExpandedCommit = false
    var overlayOpacity: Double = 1
    var suppressTapUntil: Date? = nil

    var shouldSuppressTap: Bool {
        guard let until = suppressTapUntil else { return false }
        return Date() < until
    }

    var progress: CGFloat {
        min(1, max(0, pull / SLStudyLaunchSpec.triggerThreshold))
    }

    var overstretch: CGFloat {
        let span = max(1, SLStudyLaunchSpec.maxStretch - SLStudyLaunchSpec.triggerThreshold)
        return min(1, max(0, (pull - SLStudyLaunchSpec.triggerThreshold) / span))
    }

    var reachedThreshold: Bool {
        pull >= SLStudyLaunchSpec.triggerThreshold
    }

    var isOverlayVisible: Bool {
        phase == .locked || phase == .committing
    }

    var exitFade: CGFloat {
        switch phase {
        case .committing:
            return min(1, max(0, CGFloat(overlayOpacity)))
        case .locked:
            return SLStudyLaunchGeometry.exitFade(forProgress: progress)
        default:
            return 0
        }
    }

    mutating func beginTouch() {
        phase = .tracking
        startedInCapsule = true
        gestureConsumed = false
        pull = 0
        lockTranslationX = 0
        lockedPreviewTarget = nil
        lockedDestinationSpaceID = nil
        lockedArchiveFocusIndex = SLStudyHallSnapshot.defaultFocusIndex
        didTriggerHaptic = false
        isExpandedCommit = false
        overlayOpacity = 1
    }

    mutating func lockPull(initialSpaceID: String?, lockTranslationX: CGFloat) {
        phase = .locked
        gestureConsumed = true
        self.lockTranslationX = lockTranslationX
        basePreselectedSpaceID = initialSpaceID
        preselectedSpaceID = initialSpaceID
        overlayOpacity = 1
    }

    /// Locks target space & archive focus ID at the exact instant of release so mutating `desk.data.current` cannot drift the overlay.
    mutating func lockCommit(
        target: SLPullPreviewTarget,
        destinationSpaceID: String?,
        archiveFocusIndex: Int = SLStudyHallSnapshot.defaultFocusIndex
    ) {
        phase = .committing
        lockedPreviewTarget = target
        lockedDestinationSpaceID = destinationSpaceID
        lockedArchiveFocusIndex = archiveFocusIndex
        overlayOpacity = 1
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
        lockTranslationX = 0
        basePreselectedSpaceID = nil
        preselectedSpaceID = nil
        lockedPreviewTarget = nil
        lockedDestinationSpaceID = nil
        lockedArchiveFocusIndex = SLStudyHallSnapshot.defaultFocusIndex
        didTriggerHaptic = false
        isExpandedCommit = false
        overlayOpacity = 1
        if clearSuppression {
            suppressTapUntil = nil
        }
    }
}

enum SLPullPreviewTarget: Equatable {
    case studyHall(destinationSpaces: [Space])
    case space(Space, coreActions: [SLCoreActionSpec], destinationSpaces: [Space])
    case coreTools(Space, coreActions: [SLCoreActionSpec])
}

/// Independent transition overlay rendered above the home layer while pulling up or handing off.
/// - `.studyHall`: Five-stage continuous morph from the `54pt` pure-black button into the 3D Curved Glass Archive stage.
/// - `.space` / `.coreTools`: Preserves the frosted `SLPocketShape` preview with opaque contour backing.
struct SLStudyLaunchOverlay: View {
    let originFrame: CGRect
    let session: SLStudyLaunchSession
    let previewTarget: SLPullPreviewTarget

    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cloudDarkMist = Color(red: 16.0 / 255.0, green: 23.0 / 255.0, blue: 36.0 / 255.0) // #101724
    private static let pocketBacking = Color.black // #000000 opaque contour backing

    private var resolvedTarget: SLPullPreviewTarget {
        session.lockedPreviewTarget ?? previewTarget
    }

    private var previewColorSources: [SLStudyPocketColorSource] {
        let p = session.progress
        let paper = Color.white
        switch resolvedTarget {
        case .studyHall:
            return []
        case .space(let space, _, _):
            let primaryPigment: Color = space.id == "make" ? SLStudyPalette.politics : SLStudyPalette.english
            let secondaryPigment: Color = space.id == "make" ? SLStudyPalette.math1 : SLStudyPalette.itIntro
            return [
                SLStudyPocketColorSource(xOffset: -36 * p, yLift: 12 + 34 * p, angleDegrees: -6 * Double(p), width: 104, height: 88, pigment: primaryPigment, paperColor: paper),
                SLStudyPocketColorSource(xOffset: 36 * p, yLift: 14 + 38 * p, angleDegrees: 6 * Double(p), width: 104, height: 88, pigment: secondaryPigment, paperColor: paper),
            ]
        case .coreTools:
            return [
                SLStudyPocketColorSource(xOffset: -32 * p, yLift: 12 + 32 * p, angleDegrees: -5 * Double(p), width: 102, height: 86, pigment: SLStudyPalette.itIntro, paperColor: paper),
                SLStudyPocketColorSource(xOffset: 32 * p, yLift: 12 + 32 * p, angleDegrees: 5 * Double(p), width: 102, height: 86, pigment: SLStudyPalette.english, paperColor: paper),
            ]
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let globalOrigin = proxy.frame(in: .global).origin
            let fallbackRect = CGRect(
                x: 21,
                y: max(0, proxy.size.height - 66),
                width: max(120, proxy.size.width - 108),
                height: 54
            )
            let localRect = originFrame.isEmpty
                ? fallbackRect
                : originFrame.offsetBy(dx: -globalOrigin.x, dy: -globalOrigin.y)

            switch resolvedTarget {
            case .studyHall(let destinations):
                studyArchiveFiveStageBody(
                    viewportSize: proxy.size,
                    localRect: localRect,
                    destinations: destinations
                )
            case .space, .coreTools:
                nonStudyPocketBody(
                    viewportSize: proxy.size,
                    localRect: localRect
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - Five-Stage Continuous Pure-Black Button -> 3D Glass Archive Morph (A2.5.2)

    @ViewBuilder
    private func studyArchiveFiveStageBody(
        viewportSize: CGSize,
        localRect: CGRect,
        destinations: [Space]
    ) -> some View {
        let p = session.isExpandedCommit ? 1.0 : session.progress
        let f = session.exitFade
        let expanded = session.isExpandedCommit
        let weights = SLStudyLaunchGeometry.archiveMorphWeights(forProgress: p)
        let u1 = weights.capsuleStretch
        let u2 = weights.liftAndMist
        let u3 = weights.glassFolderAndPages
        let u4 = weights.sliceSeparation

        let stageWidth = max(240.0, viewportSize.width)
        // Align final vertical stage center with SLStudyHall's real archive stage center (~282pt in global screen coordinates)
        let targetStageCenterY = min(max(248.0, viewportSize.height * 0.34), 310.0)
        let liftFactor = min(1.0, u2 * 0.34 + u3 * 0.36 + u4 * 0.30)

        // Stage 1 -> Stage 3 geometry interpolation: exact 54pt localRect -> 174 × 208pt curved glass folder
        let stretchedCapsuleH = localRect.height + 26.0 * u1 + session.overstretch * 10.0
        let currentWidth = expanded
            ? SLArchiveSliceSurface.sliceWidth
            : (localRect.width + (SLArchiveSliceSurface.sliceWidth - localRect.width) * max(u2 * 0.45, u3))
        let currentHeight = expanded
            ? SLArchiveSliceSurface.sliceHeight
            : (stretchedCapsuleH + (SLArchiveSliceSurface.sliceHeight - stretchedCapsuleH) * max(u2 * 0.25, u3))
        let currentCenterX = localRect.midX + (stageWidth * 0.5 - localRect.midX) * max(u2 * 0.55, u3)
        let startCenterY = localRect.maxY - stretchedCapsuleH * 0.5 - 18.0 * u1
        let currentCenterY = expanded
            ? targetStageCenterY
            : (startCenterY + (targetStageCenterY - startCenterY) * liftFactor)

        let startCorner = min(27.0, localRect.height * 0.5)
        let currentCorner = startCorner + (SLArchiveSliceSurface.outerCornerRadius - startCorner) * u3
        let focalAngle = reduceMotion ? 0.0 : Double(u4) * 50.0
        let focalPitch = reduceMotion ? 0.0 : Double(u4) * SLGlassArchiveProjection.basePitchDegrees
        let accent = SLStudyPalette.moduleColor(.practice, for: scheme)
        let isDark = scheme == .dark
        let hairline = 1.0 / max(1.0, displayScale)
        let mistOpacity = session.phase == .committing ? 0.26 : (0.26 * Double(f))

        ZStack {
            // Stage 2: #101724 26% cloud dark mist
            Self.cloudDarkMist
                .opacity(mistOpacity)
                .ignoresSafeArea()

            // Stage 5: Smooth cross-fade into V3.0 Study Atmosphere backdrop upon release commit
            if expanded || u4 > 0.35 {
                LinearGradient(
                    stops: [
                        .init(color: isDark ? SLStudyPalette.darkSkyTop : SLStudyPalette.lightSkyTop, location: 0.0),
                        .init(color: isDark ? SLStudyPalette.darkSkyMid : SLStudyPalette.lightSkyMid, location: 0.50),
                        .init(color: isDark ? SLStudyPalette.darkSkyBottom : SLStudyPalette.lightSkyBottom, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(expanded ? 1.0 : Double(u4 * 0.32))
                .ignoresSafeArea()
            }

            // Stage 4: Left & right separating glass neighbor plates (indices 1, 2 on left; 4, 5 on right)
            if u4 > 0.01 && !reduceMotion {
                ForEach([-2, -1, 1, 2], id: \.self) { relOffset in
                    let r = Double(abs(relOffset))
                    let signD: Double = relOffset > 0 ? 1.0 : -1.0
                    let rawX = SLGlassArchiveProjection.horizontalOffset(forDistance: r)
                    let sepX = stageWidth * 0.5 + CGFloat(signD * rawX) * (stageWidth / 393.0) * u4
                    let sepY = currentCenterY + (SLGlassArchiveProjection.centerY(forDistance: r) - 129.0) * u4
                    let neighborScale = SLGlassArchiveProjection.scale(forDistance: r)
                    let neighborAngle = SLGlassArchiveProjection.angleDegrees(forDistance: r)
                    let neighborKind = SLStudyModuleKind(rawValue: min(7, max(0, session.lockedArchiveFocusIndex + relOffset))) ?? .practice
                    let neighborTint = SLStudyPalette.moduleColor(neighborKind, for: scheme)
                    let bleedAlpha: Double = abs(relOffset) == 1 ? 0.18 : 0.07

                    morphNeighborGlassPlate(
                        neighborTint: neighborTint,
                        focalAccent: accent,
                        bleedFromLeading: relOffset > 0,
                        bleedAlpha: bleedAlpha,
                        hairline: hairline,
                        isDark: isDark
                    )
                    .scaleEffect(0.86 + (neighborScale - 0.86) * u4)
                    .rotation3DEffect(
                        .degrees(-neighborAngle),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: SLGlassArchiveProjection.perspective
                    )
                    .rotation3DEffect(
                        .degrees(SLGlassArchiveProjection.basePitchDegrees),
                        axis: (x: 1, y: 0, z: 0),
                        perspective: SLGlassArchiveProjection.perspective
                    )
                    .opacity(Double(u4))
                    .position(x: sepX, y: sepY)
                    .zIndex(100.0 - r)
                }
            }

            // Stages 1 -> 4: Central pure-black capsule evolving into curved glass folder + 3 fanning sheets
            morphCentralGlassFolder(
                width: currentWidth,
                height: currentHeight,
                cornerRadius: currentCorner,
                folderMorph: u3,
                sliceEstablish: u4,
                accent: accent,
                hairline: hairline,
                isDark: isDark
            )
            .rotation3DEffect(
                .degrees(-focalAngle),
                axis: (x: 0, y: 1, z: 0),
                perspective: SLGlassArchiveProjection.perspective
            )
            .rotation3DEffect(
                .degrees(focalPitch),
                axis: (x: 1, y: 0, z: 0),
                perspective: SLGlassArchiveProjection.perspective
            )
            .position(x: currentCenterX, y: currentCenterY)
            .zIndex(100.0)

            // Stage 4 -> 5: Emerging front-parallel floating label aligned with SLGlassArchiveView (-54, -16)
            if u4 > 0.12 {
                let labelProgress = min(1.0, (u4 - 0.12) / 0.88)
                let widthRatio = stageWidth / 393.0
                morphFloatingFocusCard(accent: accent, hairline: hairline, isDark: isDark)
                    .scaleEffect(0.92 + 0.08 * labelProgress)
                    .opacity(Double(labelProgress))
                    .position(
                        x: currentCenterX - 54.0 * widthRatio * labelProgress,
                        y: currentCenterY - 16.0 * labelProgress
                    )
                    .zIndex(120.0)
            }

            // Interactive drag prompt & 64pt horizontal space scrub pill while pulling (fades cleanly on commit)
            if !expanded && p > 0.12 {
                VStack {
                    HStack(spacing: 8) {
                        Text("专升本 · 玻璃档案")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.86))
                        if destinations.count > 1 {
                            destinationDots(destinations: destinations, activeID: "learn")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.42), in: Capsule(style: .continuous))
                    .padding(.top, 64)

                    Spacer()

                    HStack(spacing: 6) {
                        Image(systemName: session.reachedThreshold ? "sparkles" : "chevron.up")
                            .font(.caption.weight(.semibold))
                        Text(session.reachedThreshold ? "松手展开八模块玻璃档案" : "继续上推进入专升本")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.48), in: Capsule(style: .continuous))
                    .padding(.bottom, max(28, viewportSize.height - localRect.minY + 14))
                }
                .opacity(Double(min(1.0, (p - 0.12) / 0.22)))
                .zIndex(140.0)
            }
        }
        .opacity(session.overlayOpacity)
    }

    private func morphCentralGlassFolder(
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        folderMorph u3: CGFloat,
        sliceEstablish u4: CGFloat,
        accent: Color,
        hairline: CGFloat,
        isDark: Bool
    ) -> some View {
        let shape = SLCurvedArchiveShape(
            cornerRadius: cornerRadius,
            topArch: 3.0 * u3,
            sideBow: 1.75 * u3
        )
        let blackRetention = Double(1.0 - min(1.0, u3 * 0.86 + u4 * 0.14))
        let glassPresence = Double(u3)

        return ZStack(alignment: .bottom) {
            // High-occlusion opaque backing transitioning smoothly into tinted curved glass
            shape
                .fill(Color.black.opacity(max(isDark ? 0.42 : 0.14, blackRetention)))

            if glassPresence > 0.01 {
                shape
                    .fill(
                        (isDark ? SLStudyPalette.darkGlassBase : SLStudyPalette.lightGlassBase)
                            .opacity((isDark ? 0.52 : 0.64) * glassPresence)
                    )

                // Stage 3: Three bottom-anchored inner paper sheets fanning out of top lip
                ZStack(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.62 * glassPresence))
                        .frame(width: min(width - 26, 146), height: min(height - 26, 180))
                        .rotationEffect(.degrees(Double(-4.0 * u3)), anchor: .bottom)
                        .offset(x: -10.0 * u3, y: -22.0 * u3)

                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.76 * glassPresence))
                        .frame(width: min(width - 24, 148), height: min(height - 24, 182))
                        .rotationEffect(.degrees(Double(-2.0 * u3)), anchor: .bottom)
                        .offset(x: -5.0 * u3, y: -14.0 * u3)

                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.92 * glassPresence))
                        .overlay(alignment: .topLeading) {
                            Capsule(style: .continuous)
                                .fill(accent.opacity(0.85 * glassPresence))
                                .frame(width: 36, height: 3.5)
                                .padding(14)
                        }
                        .frame(width: min(width - 22, 150), height: min(height - 22, 184))
                        .offset(y: -7.0 * u3)
                }
                .padding(.bottom, 10 * u3)

                // Front practice-emerald curved glass coat
                shape
                    .fill(
                        LinearGradient(
                            colors: [
                                accent.opacity((isDark ? 0.42 : 0.32) * glassPresence),
                                accent.opacity((isDark ? 0.56 : 0.40) * glassPresence)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }

            // Specular curved thick rim (fades smoothly from A1 pure-black 22% top highlight into 72%/88% curved glass rim)
            shape
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.22 + (isDark ? 0.50 : 0.66) * glassPresence), location: 0.0),
                            .init(color: Color.white.opacity(0.16 + 0.18 * glassPresence), location: 0.48),
                            .init(color: Color.white.opacity(0.08), location: 1.0)
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    ),
                    lineWidth: hairline + 0.6 * u3
                )
        }
        .frame(width: width, height: height)
    }

    private func morphNeighborGlassPlate(
        neighborTint: Color,
        focalAccent: Color,
        bleedFromLeading: Bool,
        bleedAlpha: Double,
        hairline: CGFloat,
        isDark: Bool
    ) -> some View {
        let shape = SLCurvedArchiveShape(cornerRadius: SLArchiveSliceSurface.outerCornerRadius)
        return ZStack {
            shape
                .fill((isDark ? SLStudyPalette.darkGlassBase : Color.white).opacity(isDark ? 0.34 : 0.48))
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            focalAccent.opacity(bleedAlpha),
                            neighborTint.opacity(0.08),
                            .clear
                        ],
                        startPoint: bleedFromLeading ? .leading : .trailing,
                        endPoint: bleedFromLeading ? .trailing : .leading
                    )
                )
            shape
                .strokeBorder(
                    Color.white.opacity(isDark ? 0.62 : 0.82),
                    lineWidth: hairline
                )
        }
        .frame(
            width: SLArchiveSliceSurface.sliceWidth,
            height: SLArchiveSliceSurface.sliceHeight
        )
    }

    private func morphFloatingFocusCard(accent: Color, hairline: CGFloat, isDark: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(accent).frame(width: 6.5, height: 6.5)
                Text("刷题")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(SLStudyPalette.ink(for: scheme))
                Spacer(minLength: 4)
                Text("04")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(accent)
            }
            Spacer(minLength: 0)
            Text("04 / 08")
                .font(.system(size: 30, weight: .medium).monospacedDigit())
                .foregroundStyle(SLStudyPalette.ink(for: scheme))
            Text("四科题库 · 游标记忆")
                .font(.system(size: 12))
                .foregroundStyle(SLStudyPalette.secondaryInk(for: scheme))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .frame(width: 158, height: 106, alignment: .leading)
        .background {
            shape
                .fill((isDark ? SLStudyPalette.darkGlassBase : Color.white).opacity(0.88))
                .overlay { shape.fill(accent.opacity(isDark ? 0.16 : 0.10)) }
                .overlay { shape.strokeBorder(SLStudyPalette.topHighlight(for: scheme), lineWidth: hairline) }
        }
    }

    // MARK: - Preserved Frosted Pocket Preview for Non-Study Spaces

    @ViewBuilder
    private func nonStudyPocketBody(viewportSize: CGSize, localRect: CGRect) -> some View {
        let p = session.progress
        let f = session.exitFade
        let expanded = session.isExpandedCommit

        let dragLeft = localRect.minX + (20.0 - localRect.minX) * p
        let dragRight = localRect.maxX + (max(localRect.maxX, viewportSize.width - 20.0) - localRect.maxX) * p
        let dragWidth = max(localRect.width, dragRight - dragLeft)
        let dragCenterX = (dragLeft + dragRight) * 0.5
        let dragHeight = localRect.height + 138.0 * p + session.overstretch * 18.0

        let targetWidth = expanded ? viewportSize.width : dragWidth
        let targetHeight = expanded ? (viewportSize.height + 64.0) : dragHeight
        let pocketBottom = expanded ? (viewportSize.height + 32.0) : localRect.maxY
        let centerX = expanded ? (viewportSize.width * 0.5) : dragCenterX

        let earRaise = expanded ? 0.0 : (SLPocketShape.earRaise * p)
        let notchDepth = expanded ? 0.0 : (SLPocketShape.notchExtraDepth * p)
        let startRadius = min(27.0, localRect.height * 0.5)
        let botRadius = expanded ? 0.0 : (startRadius + (SLPocketShape.bottomCornerRadius - startRadius) * p)
        let pocketShape = SLPocketShape(
            earRaise: earRaise,
            notchDepth: notchDepth,
            bottomCornerRadius: botRadius
        )
        let pocketPresence = expanded ? 1.0 : min(1.0, Double(p / 0.08))
        let mistOpacity = session.phase == .committing ? 0.26 : (0.26 * Double(f))

        ZStack {
            Self.cloudDarkMist
                .opacity(mistOpacity)
                .ignoresSafeArea()

            ZStack(alignment: .bottom) {
                pocketShape
                    .fill(Self.pocketBacking)

                SLFrostedPocketCanvas(
                    material: .smokedObsidian,
                    colorSources: previewColorSources,
                    earRaise: earRaise,
                    notchDepth: notchDepth,
                    bottomCornerRadius: botRadius,
                    lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
                )

                if !expanded {
                    pocketForegroundContent(progress: p, earRaise: earRaise)
                        .clipShape(pocketShape)
                }
            }
            .frame(width: targetWidth, height: targetHeight)
            .opacity(pocketPresence)
            .position(x: centerX, y: pocketBottom - targetHeight * 0.5)
        }
        .opacity(session.overlayOpacity)
    }

    @ViewBuilder
    private func pocketForegroundContent(progress p: CGFloat, earRaise: CGFloat) -> some View {
        let headerOpacity = Double(min(1, max(0, (p - 0.18) / 0.30)))
        let detailOpacity = Double(min(1, max(0, (p - 0.34) / 0.42)))

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                destinationTopBadge
                Spacer(minLength: 0)
                destinationTrailingIndicator
            }
            .padding(.top, max(8, earRaise * 0.45 + 6))
            .opacity(headerOpacity)

            Spacer(minLength: 4)

            HStack(spacing: 8) {
                Image(systemName: promptIcon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.obsidianText)
                Text(promptTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SLMistPalette.obsidianText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .opacity(headerOpacity)

            previewSubtitleRow
                .opacity(detailOpacity)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 15)
    }

    @ViewBuilder
    private var destinationTopBadge: some View {
        switch resolvedTarget {
        case .studyHall:
            Text("01 · 专升本")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.72))
        case .space(let space, _, _):
            Label(space.name, systemImage: space.icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.82))
                .lineLimit(1)
        case .coreTools(let space, _):
            Label(space.name, systemImage: space.icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.82))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var destinationTrailingIndicator: some View {
        switch resolvedTarget {
        case .studyHall(let destinations):
            HStack(spacing: 8) {
                if destinations.count > 1 {
                    destinationDots(destinations: destinations, activeID: "learn")
                }
                SLCore500Glyph(size: 22, tint: SLMistPalette.obsidianText.opacity(0.86))
            }
        case .space(let space, _, let destinations):
            if destinations.count > 1 {
                destinationDots(destinations: destinations, activeID: space.id)
            }
        case .coreTools:
            EmptyView()
        }
    }

    private func destinationDots(destinations: [Space], activeID: String) -> some View {
        HStack(spacing: 5) {
            ForEach(destinations) { item in
                let selected = item.id == activeID
                Text(item.name)
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? SLMistPalette.obsidianText : Color.white.opacity(0.46))
                    .padding(.horizontal, selected ? 7 : 4)
                    .padding(.vertical, 2)
                    .background {
                        if selected {
                            Capsule().fill(Color.white.opacity(0.16))
                        }
                    }
            }
        }
    }

    private var promptIcon: String {
        switch resolvedTarget {
        case .studyHall:
            return session.reachedThreshold ? "book.pages.fill" : "chevron.up"
        case .space(let space, _, _):
            return session.reachedThreshold ? space.icon : "chevron.up"
        case .coreTools:
            return session.reachedThreshold ? "square.grid.2x2.fill" : "chevron.up"
        }
    }

    private var promptTitle: String {
        switch resolvedTarget {
        case .studyHall:
            return session.reachedThreshold ? "松手进入专升本" : "继续上推打开专升本"
        case .space(let space, _, _):
            return session.reachedThreshold ? "松手进入\(space.name)" : "继续上推切换至\(space.name)"
        case .coreTools:
            return session.reachedThreshold ? "松手展开核心工具" : "继续上推展开核心工具"
        }
    }

    @ViewBuilder
    private var previewSubtitleRow: some View {
        switch resolvedTarget {
        case .studyHall:
            Text("01 笔记 · 02 图谱 · 03 背卡 · 04 刷题")
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.62))
                .lineLimit(1)
        case .space(_, let actions, _), .coreTools(_, let actions):
            HStack(spacing: 6) {
                ForEach(actions.prefix(3)) { action in
                    HStack(spacing: 4) {
                        Image(systemName: action.icon)
                            .font(.system(size: 10, weight: .medium))
                        Text(action.title)
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.white.opacity(0.76))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.white.opacity(0.11), in: Capsule())
                }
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
    @State private var dragOffset: CGFloat = 0

    private static let backdropMist = Color(red: 16.0 / 255.0, green: 23.0 / 255.0, blue: 36.0 / 255.0)
    private let panelShape = RoundedRectangle(cornerRadius: 30, style: .continuous)

    var body: some View {
        ZStack(alignment: .bottom) {
            Self.backdropMist
                .opacity(0.24)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)
                .accessibilityLabel("关闭万能面板")
                .accessibilityAddTraits(.isButton)

            panelCard
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .offset(y: dragOffset)
                .gesture(dismissDragGesture)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity
                            .combined(with: .scale(scale: 0.95, anchor: .bottom))
                            .combined(with: .offset(y: 18))
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .accessibilityIdentifier("universal-action-panel")
    }

    private var dismissDragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .local)
            .onChanged { value in
                let dy = value.translation.height
                dragOffset = dy > 0 ? dy : dy * 0.14
            }
            .onEnded { value in
                if value.translation.height > 56 || value.predictedEndTranslation.height > 140 {
                    onDismiss()
                } else {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.16) : .spring(response: 0.36, dampingFraction: 0.88)) {
                        dragOffset = 0
                    }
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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(spaces) { space in
                    spaceChip(space, flexible: false)
                }
                addSpaceButton
            }
            .padding(.horizontal, 2)
        }
    }

    private func spaceChip(_ space: Space, flexible: Bool) -> some View {
        let isCurrent = space.id == activeSpaceID
        return Button {
            SLStudyHaptics.triggerSelection()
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
            .frame(maxWidth: flexible ? .infinity : nil, minHeight: 40)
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
