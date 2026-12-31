import SwiftUI
import UIKit

enum SLStudyLaunchSpec {
    static let dragMinimumDistance: CGFloat = 10
    static let verticalLockDistance: CGFloat = 12
    static let verticalSlopeRatio: CGFloat = 1.35
    static let triggerThreshold: CGFloat = 96
    static let maxStretch: CGFloat = 144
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
}

struct SLStudyLaunchSession: Equatable {
    enum Phase: Equatable {
        case idle
        case tracking
        case locked
        case committing
        case rejected
    }

    var phase: Phase = .idle
    var pull: CGFloat = 0
    var didTriggerHaptic = false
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

    mutating func armTapSuppression(_ duration: TimeInterval = 0.35) {
        let target = Date().addingTimeInterval(duration)
        if let current = suppressTapUntil, current > target { return }
        suppressTapUntil = target
    }

    mutating func reset(clearSuppression: Bool = false) {
        phase = .idle
        pull = 0
        didTriggerHaptic = false
        overlayOpacity = 1
        if clearSuppression {
            suppressTapUntil = nil
        }
    }
}

/// Independent transition overlay rendered above the home layer only while pulling up or handing off.
/// Reuses the exact `SLPocketShape` contour & smoked obsidian frosted material (`#181817 -> #0F0F10` @ 0.72 + white 0.24 lip)
/// while leaving the static main action button completely untouched.
struct SLStudyLaunchOverlay: View {
    let originFrame: CGRect
    let session: SLStudyLaunchSession

    @Environment(\.colorScheme) private var scheme

    private var previewColorSources: [SLStudyPocketColorSource] {
        let p = session.progress
        let paper = Color.white
        return [
            SLStudyPocketColorSource(xOffset: -46 * p, yLift: 20 + 36 * p, angleDegrees: -9 * Double(p), width: 102, height: 96, pigment: SLStudyPalette.math1, paperColor: paper),
            SLStudyPocketColorSource(xOffset: 0, yLift: 26 + 48 * p, angleDegrees: 0, width: 106, height: 100, pigment: SLStudyPalette.politics, paperColor: paper),
            SLStudyPocketColorSource(xOffset: 46 * p, yLift: 22 + 40 * p, angleDegrees: 9 * Double(p), width: 102, height: 96, pigment: SLStudyPalette.english, paperColor: paper),
        ]
    }

    var body: some View {
        GeometryReader { proxy in
            let globalOrigin = proxy.frame(in: .global).origin
            let localRect = originFrame.offsetBy(dx: -globalOrigin.x, dy: -globalOrigin.y)
            let p = session.progress
            let committing = session.phase == .committing
            let baseWidth = max(localRect.width, proxy.size.width - 108)
            let targetWidth = committing ? proxy.size.width : baseWidth + (proxy.size.width - 40 - baseWidth) * p
            let targetHeight = committing
                ? proxy.size.height + 64
                : max(96, localRect.height + 48 + session.pull * 1.25 + session.overstretch * 14)
            let pocketBottom = committing
                ? proxy.size.height + 32
                : max(targetHeight + 24, localRect.maxY - 4)
            let centerX = committing
                ? proxy.size.width * 0.5
                : localRect.midX + (proxy.size.width * 0.5 - localRect.midX) * p
            let earRaise = committing ? 0 : SLPocketShape.earRaise * (0.45 + 0.55 * p)
            let notchDepth = committing ? 0 : SLPocketShape.notchExtraDepth * p
            let botRadius = committing ? 0 : SLPocketShape.bottomCornerRadius

            ZStack {
                (scheme == .dark ? SLMistPalette.darkCanvas : SLMistPalette.canvas)
                    .opacity(committing ? 0.96 : Double(p) * 0.36)
                    .ignoresSafeArea()

                ZStack(alignment: .bottom) {
                    SLFrostedPocketCanvas(
                        material: .smokedObsidian,
                        colorSources: previewColorSources,
                        earRaise: earRaise,
                        notchDepth: notchDepth,
                        bottomCornerRadius: botRadius,
                        lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled
                    )

                    if !committing {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("01")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(Color.white.opacity(0.68))
                                Spacer(minLength: 0)
                                SLCore500Glyph(size: 24, tint: SLMistPalette.obsidianText.opacity(0.86))
                            }
                            .padding(.top, max(6, earRaise * 0.4))

                            Spacer(minLength: 4)

                            HStack(spacing: 8) {
                                Image(systemName: session.reachedThreshold ? "book.pages.fill" : "chevron.up")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SLMistPalette.obsidianText)
                                Text(session.reachedThreshold ? "松手进入专升本" : "继续上推打开专升本")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SLMistPalette.obsidianText)
                                Spacer(minLength: 0)
                            }
                            Text("01 练习与考试 · 02 记忆与知识 · 03 学科实验室")
                                .font(.caption2)
                                .foregroundStyle(Color.white.opacity(0.62))
                                .opacity(Double(max(0, (p - 0.28) / 0.72)))
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 16)
                    }
                }
                .frame(width: targetWidth, height: targetHeight)
                .position(x: centerX, y: pocketBottom - targetHeight * 0.5)
            }
            .opacity(session.overlayOpacity)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum SLStudyHaptics {
    @MainActor
    static func triggerThreshold() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }
}
