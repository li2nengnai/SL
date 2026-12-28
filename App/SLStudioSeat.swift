import SpriteKit
import UIKit

/// Articulated seated pets built from the 384 px hand-drawn faces plus Q-version animal torsos & short paws.
/// Strict global zPosition order:
/// floor/sunbeam (0..1) < chair backs (0) < seated torso/legs (10) < face (12)
/// < desktop (14) < desk legs (15) < laptops/cups/monitors (16) < screen cursors (17) < desk paws (18.5..19).
@MainActor
final class SLStudioSeat {
    let node = SKNode()

    private let agentID: StudioAgentID
    private let spec: SeatSpec
    private let body: SKSpriteNode
    private let face: SKSpriteNode
    private let nearPaw: SKSpriteNode
    private let farPaw: SKSpriteNode
    private let blink: SKAction
    private let openEyes: SKTexture

    private struct SeatSpec {
        let eyes: [(CGFloat, CGFloat, CGFloat, CGFloat)]
        let clipPoints: [CGPoint]
        let chinY: CGFloat
        let neckX: CGFloat
        let drop: CGFloat
        let faceScale: CGFloat
        let flipFace: Bool
        let faceOffset: CGPoint
        let bodySize: CGSize
        let bodyOffset: CGPoint
        let pawSize: CGSize
        let farPawSize: CGSize
        let deskPaws: Bool
        let nearWorkPos: CGPoint
        let farWorkPos: CGPoint
        let nearWorkRot: CGFloat
        let farWorkRot: CGFloat
        let nearThinkPos: CGPoint
        let farThinkPos: CGPoint
        let nearThinkRot: CGFloat
        let nearWaitPos: CGPoint
        let nearWaitRot: CGFloat
        let nearRestPos: CGPoint
        let farRestPos: CGPoint
    }

    init?(skin: StudioCharacterSkin) {
        let id = skin.agentID
        let name = "\(skin.skinID)_idle"
        guard skin.skinID == skin.agentID.rawValue,
              let original = UIImage(named: name) else { return nil }
        if let custom = StudioSkinLoader.shared.customSkinsDirectory?.appendingPathComponent(name + ".png"),
           FileManager.default.fileExists(atPath: custom.path) { return nil }

        let spec = Self.spec(for: id)
        self.agentID = id
        self.spec = spec

        let ink = UIColor(white: 0.13, alpha: 0.94)
        let paper = UIColor(red: 0.992, green: 0.978, blue: 0.942, alpha: 1.0)

        let headHeight = spec.chinY + spec.drop
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 384, height: headHeight), format: format)

        func makeHead(closed: Bool) -> SKTexture {
            let image = renderer.image { context in
                let clip = Self.smoothClipPath(from: spec.clipPoints)
                context.cgContext.saveGState()
                clip.addClip()
                original.draw(in: CGRect(x: 0, y: 0, width: 384, height: 384))
                context.cgContext.restoreGState()
                guard closed else { return }
                for (x, y, rx, ry) in spec.eyes {
                    paper.setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry)).fill()
                    let lid = UIBezierPath()
                    lid.move(to: CGPoint(x: x - rx * 0.85, y: y - 1))
                    lid.addQuadCurve(
                        to: CGPoint(x: x + rx * 0.85, y: y - 1),
                        controlPoint: CGPoint(x: x, y: y + ry * 0.9)
                    )
                    ink.setStroke()
                    lid.lineWidth = 4.2
                    lid.lineCapStyle = .round
                    lid.stroke()
                }
            }
            let tex = SKTexture(image: image)
            tex.filteringMode = .linear
            return tex
        }

        let open = makeHead(closed: false)
        let closed = makeHead(closed: true)
        self.openEyes = open

        let bodyTex = Self.torsoTexture(id: id, size: spec.bodySize, ink: ink, paper: paper)
        self.body = SKSpriteNode(texture: bodyTex, color: .clear, size: spec.bodySize)
        self.body.position = spec.bodyOffset
        self.body.zPosition = 0

        self.face = SKSpriteNode(
            texture: open,
            color: .clear,
            size: CGSize(width: 384 * spec.faceScale, height: headHeight * spec.faceScale)
        )
        self.face.anchorPoint = CGPoint(x: spec.neckX / 384.0, y: spec.drop / headHeight)
        self.face.xScale = spec.flipFace ? -1.0 : 1.0
        self.face.position = spec.faceOffset
        self.face.zPosition = 2

        self.blink = .repeatForever(.sequence([
            .wait(forDuration: Double.random(in: 3.0...5.4), withRange: 1.5),
            .setTexture(closed),
            .wait(forDuration: 0.115),
            .setTexture(open)
        ]))

        let nearTex = Self.pawTexture(id: id, size: spec.pawSize, ink: ink, paper: paper)
        let farTex = Self.pawTexture(id: id, size: spec.farPawSize, ink: ink, paper: paper)
        self.nearPaw = SKSpriteNode(texture: nearTex, color: .clear, size: spec.pawSize)
        self.farPaw = SKSpriteNode(texture: farTex, color: .clear, size: spec.farPawSize)
        self.nearPaw.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        self.farPaw.anchorPoint = CGPoint(x: 0.5, y: 0.5)

        // Desk paws sit above tabletop (14), legs (15), laptops/cups/monitor (16) and cursor (17).
        self.nearPaw.zPosition = spec.deskPaws ? 9.0 : 5.0
        self.farPaw.zPosition = spec.deskPaws ? 8.5 : 4.5

        node.addChild(body)
        node.addChild(face)
        node.addChild(farPaw)
        node.addChild(nearPaw)
        node.isHidden = true
    }

    func stand() {
        node.isHidden = true
        node.removeAllActions()
        for part in node.children { part.removeAllActions() }
        face.texture = openEyes
    }

    func pose(_ state: StudioAgentWorkState) {
        let arriving = node.isHidden
        node.removeAction(forKey: "cheer")
        node.yScale = 1
        node.isHidden = false
        if arriving {
            node.position.y = 5
            node.run(.moveTo(y: 0, duration: 0.22), withKey: "settle")
            face.run(blink, withKey: "blink")
        }

        nearPaw.removeAllActions()
        farPaw.removeAllActions()
        face.removeAction(forKey: "nod")
        body.removeAction(forKey: "body_breath")

        face.zRotation = 0
        face.position = spec.faceOffset
        body.position = spec.bodyOffset
        body.yScale = 1.0
        nearPaw.setScale(1.0)
        farPaw.setScale(1.0)
        nearPaw.zPosition = spec.deskPaws ? 9.0 : 5.0
        farPaw.zPosition = spec.deskPaws ? 8.5 : 4.5

        let breath = Double.random(in: 1.4...1.9)
        face.run(.repeatForever(.sequence([
            .moveBy(x: 0, y: 1.4, duration: breath),
            .moveBy(x: 0, y: -1.4, duration: breath)
        ])), withKey: "breath")
        body.run(.repeatForever(.sequence([
            .scaleY(to: 1.02, duration: breath),
            .scaleY(to: 0.99, duration: breath)
        ])), withKey: "body_breath")

        switch state {
        case .thinking:
            nearPaw.position = spec.nearThinkPos
            farPaw.position = spec.farThinkPos
            nearPaw.zRotation = spec.nearThinkRot
            farPaw.zRotation = spec.farWorkRot * 0.5
            nearPaw.zPosition = 9.2
            let tiltSign: CGFloat = spec.flipFace ? -1.0 : 1.0
            face.run(.repeatForever(.sequence([
                .rotate(toAngle: 0.08 * tiltSign, duration: 0.85),
                .rotate(toAngle: 0.02 * tiltSign, duration: 1.4)
            ])), withKey: "nod")
            nearPaw.run(.repeatForever(.sequence([
                .moveBy(x: 0, y: 1.2, duration: 0.9),
                .moveBy(x: 0, y: -1.2, duration: 1.3)
            ])))

        case .streaming, .overworked:
            nearPaw.position = spec.nearWorkPos
            farPaw.position = spec.farWorkPos
            nearPaw.zRotation = spec.nearWorkRot
            farPaw.zRotation = spec.farWorkRot
            if agentID == .muse {
                // Muse gestures gently toward the whiteboard while keeping right paw on lap.
                nearPaw.run(.repeatForever(.sequence([
                    .group([.moveBy(x: -2.2, y: 2.2, duration: 0.36), .rotate(byAngle: 0.14, duration: 0.36)]),
                    .group([.moveBy(x: 2.2, y: -2.2, duration: 0.42), .rotate(byAngle: -0.14, duration: 0.42)]),
                    .wait(forDuration: 0.55)
                ])))
                face.run(.repeatForever(.sequence([
                    .rotate(toAngle: -0.045, duration: 0.45),
                    .rotate(toAngle: 0.02, duration: 0.65)
                ])), withKey: "nod")
            } else {
                // Soft alternating keyboard / belly-pat micro-taps strictly above desktop layer.
                let beat = Double.random(in: 0.10...0.14)
                let tap = SKAction.sequence([
                    .moveBy(x: 0, y: -2.2, duration: beat),
                    .moveBy(x: 0, y: 2.2, duration: beat)
                ])
                nearPaw.run(.sequence([
                    .wait(forDuration: beat),
                    .repeatForever(.sequence([.repeat(tap, count: 5), .wait(forDuration: 0.36)]))
                ]))
                farPaw.run(.repeatForever(.sequence([.repeat(tap, count: 5), .wait(forDuration: 0.36)])))
                let nodSign: CGFloat = spec.flipFace ? 1.0 : -1.0
                face.run(.repeatForever(.sequence([
                    .rotate(toAngle: 0.04 * nodSign, duration: 0.34),
                    .rotate(toAngle: 0.0, duration: 0.56)
                ])), withKey: "nod")
            }

        case .waiting:
            nearPaw.position = spec.nearWaitPos
            farPaw.position = spec.farRestPos
            nearPaw.zRotation = spec.nearWaitRot
            farPaw.zRotation = 0
            nearPaw.zPosition = 9.4
            let waveDelta: CGFloat = spec.flipFace ? -0.28 : 0.28
            nearPaw.run(.repeatForever(.sequence([
                .rotate(byAngle: waveDelta, duration: 0.28),
                .rotate(byAngle: -waveDelta, duration: 0.30),
                .rotate(byAngle: waveDelta * 0.7, duration: 0.24),
                .rotate(byAngle: -waveDelta * 0.7, duration: 0.26),
                .wait(forDuration: 1.5)
            ])))

        case .completed:
            nearPaw.position = spec.nearWaitPos
            farPaw.position = spec.farRestPos
            nearPaw.zRotation = spec.nearWaitRot
            farPaw.zRotation = 0
            nearPaw.zPosition = 9.4
            nearPaw.run(.sequence([
                .moveBy(x: 0, y: 4, duration: 0.18),
                .wait(forDuration: 0.24),
                .moveBy(x: 0, y: -4, duration: 0.26)
            ]))
            node.run(.sequence([
                .scaleY(to: 0.95, duration: 0.09),
                .scaleY(to: 1.06, duration: 0.14),
                .scaleY(to: 1.0, duration: 0.22)
            ]), withKey: "cheer")

        case .resting:
            nearPaw.position = spec.nearRestPos
            farPaw.position = spec.farRestPos
            nearPaw.zRotation = 0
            farPaw.zRotation = 0
            face.zRotation = spec.flipFace ? 0.07 : -0.07
            face.position.y = spec.faceOffset.y - 2.0

        case .idle:
            nearPaw.position = spec.nearRestPos
            farPaw.position = spec.farRestPos
            nearPaw.zRotation = 0
            farPaw.zRotation = 0
        }
    }

    // MARK: - Per-Agent Calibrated Geometry (anchored to fixed SLStudioAnchors)

    private static func spec(for id: StudioAgentID) -> SeatSpec {
        switch id {
        case .muse:
            // Shiba Inu on the wooden stool beside the whiteboard.
            return SeatSpec(
                eyes: [(161, 131, 24, 12), (238, 125, 20, 11)],
                clipPoints: [
                    CGPoint(x: 0, y: 0), CGPoint(x: 384, y: 0), CGPoint(x: 384, y: 184),
                    CGPoint(x: 274, y: 194), CGPoint(x: 238, y: 224), CGPoint(x: 152, y: 224),
                    CGPoint(x: 112, y: 196), CGPoint(x: 0, y: 184)
                ],
                chinY: 224, neckX: 192, drop: 0,
                faceScale: 0.33, flipFace: false,
                faceOffset: CGPoint(x: 0, y: 30),
                bodySize: CGSize(width: 48, height: 50),
                bodyOffset: CGPoint(x: 0, y: 11),
                pawSize: CGSize(width: 17, height: 11),
                farPawSize: CGSize(width: 15, height: 10),
                deskPaws: false,
                nearWorkPos: CGPoint(x: -19, y: 26),
                farWorkPos: CGPoint(x: 13, y: 14),
                nearWorkRot: 2.55,
                farWorkRot: -0.22,
                nearThinkPos: CGPoint(x: 11, y: 26),
                farThinkPos: CGPoint(x: -12, y: 14),
                nearThinkRot: 1.05,
                nearWaitPos: CGPoint(x: -17, y: 31),
                nearWaitRot: 2.35,
                nearRestPos: CGPoint(x: -12, y: 14),
                farRestPos: CGPoint(x: 12, y: 14)
            )

        case .antigravity:
            // Tabby cat at the left desk: paws rest beside the laptop keyboard, clear of the coffee cup.
            return SeatSpec(
                eyes: [(178, 171, 24, 21), (257, 168, 20, 19)],
                clipPoints: [
                    CGPoint(x: 0, y: 0), CGPoint(x: 384, y: 0), CGPoint(x: 384, y: 206),
                    CGPoint(x: 294, y: 224), CGPoint(x: 244, y: 244), CGPoint(x: 154, y: 244),
                    CGPoint(x: 100, y: 224), CGPoint(x: 0, y: 206)
                ],
                chinY: 244, neckX: 198, drop: 0,
                faceScale: 0.335, flipFace: false,
                faceOffset: CGPoint(x: -5, y: 38),
                bodySize: CGSize(width: 48, height: 48),
                bodyOffset: CGPoint(x: -5, y: 14),
                pawSize: CGSize(width: 17, height: 11),
                farPawSize: CGSize(width: 15, height: 10),
                deskPaws: true,
                nearWorkPos: CGPoint(x: 28, y: 15),
                farWorkPos: CGPoint(x: 40, y: 22),
                nearWorkRot: -0.14,
                farWorkRot: -0.22,
                nearThinkPos: CGPoint(x: 10, y: 36),
                farThinkPos: CGPoint(x: 30, y: 16),
                nearThinkRot: 1.15,
                nearWaitPos: CGPoint(x: 18, y: 44),
                nearWaitRot: 0.85,
                nearRestPos: CGPoint(x: 25, y: 15),
                farRestPos: CGPoint(x: 36, y: 20)
            )

        case .codex:
            // Black-eared spotted dog at the center desk: higher aligned seat + both paws on laptop keyboard.
            return SeatSpec(
                eyes: [(149, 141, 28, 25), (240, 126, 25, 24)],
                clipPoints: [
                    CGPoint(x: 0, y: 0), CGPoint(x: 384, y: 0), CGPoint(x: 384, y: 174),
                    CGPoint(x: 258, y: 186), CGPoint(x: 234, y: 235), CGPoint(x: 138, y: 235),
                    CGPoint(x: 98, y: 204), CGPoint(x: 0, y: 174)
                ],
                chinY: 235, neckX: 188, drop: 0,
                faceScale: 0.335, flipFace: true,
                faceOffset: CGPoint(x: 5, y: 36),
                bodySize: CGSize(width: 50, height: 48),
                bodyOffset: CGPoint(x: 5, y: 17),
                pawSize: CGSize(width: 16, height: 11),
                farPawSize: CGSize(width: 15, height: 10),
                deskPaws: true,
                nearWorkPos: CGPoint(x: 11, y: 15),
                farWorkPos: CGPoint(x: -14, y: 17),
                nearWorkRot: 0.14,
                farWorkRot: -0.16,
                nearThinkPos: CGPoint(x: -6, y: 36),
                farThinkPos: CGPoint(x: 10, y: 15),
                nearThinkRot: 2.05,
                nearWaitPos: CGPoint(x: -16, y: 44),
                nearWaitRot: 2.25,
                nearRestPos: CGPoint(x: 10, y: 15),
                farRestPos: CGPoint(x: -12, y: 16)
            )

        case .dsh:
            // Long-eared Basset hound at the right desk: tucked cleanly into chair, paws in front of keyboard.
            return SeatSpec(
                eyes: [(159, 100, 23, 13), (228, 96, 17, 12)],
                clipPoints: [
                    CGPoint(x: 0, y: 0), CGPoint(x: 384, y: 0), CGPoint(x: 384, y: 146),
                    CGPoint(x: 238, y: 156), CGPoint(x: 220, y: 205), CGPoint(x: 218, y: 224),
                    CGPoint(x: 144, y: 224), CGPoint(x: 138, y: 256), CGPoint(x: 62, y: 256),
                    CGPoint(x: 62, y: 166), CGPoint(x: 0, y: 166)
                ],
                chinY: 224, neckX: 178, drop: 32,
                faceScale: 0.335, flipFace: true,
                faceOffset: CGPoint(x: 4, y: 37),
                bodySize: CGSize(width: 48, height: 48),
                bodyOffset: CGPoint(x: 5, y: 15),
                pawSize: CGSize(width: 16, height: 11),
                farPawSize: CGSize(width: 15, height: 10),
                deskPaws: true,
                nearWorkPos: CGPoint(x: -20, y: 16),
                farWorkPos: CGPoint(x: -34, y: 24),
                nearWorkRot: 0.16,
                farWorkRot: 0.24,
                nearThinkPos: CGPoint(x: -10, y: 36),
                farThinkPos: CGPoint(x: -24, y: 17),
                nearThinkRot: 2.0,
                nearWaitPos: CGPoint(x: -16, y: 45),
                nearWaitRot: 2.2,
                nearRestPos: CGPoint(x: -19, y: 16),
                farRestPos: CGPoint(x: -31, y: 22)
            )

        case .doubao:
            // Round one-piece steamed bun nestled in the beanbag with tiny stubby paws & zero oval shadow line.
            return SeatSpec(
                eyes: [(154, 95, 9, 10), (227, 103, 9, 10)],
                clipPoints: [
                    CGPoint(x: 126, y: 0), CGPoint(x: 384, y: 0), CGPoint(x: 384, y: 210),
                    CGPoint(x: 312, y: 228), CGPoint(x: 138, y: 228), CGPoint(x: 126, y: 148)
                ],
                chinY: 228, neckX: 220, drop: 0,
                faceScale: 0.325, flipFace: false,
                faceOffset: CGPoint(x: 4, y: 17),
                bodySize: CGSize(width: 62, height: 44),
                bodyOffset: CGPoint(x: 4, y: 12),
                pawSize: CGSize(width: 11, height: 9),
                farPawSize: CGSize(width: 11, height: 9),
                deskPaws: false,
                nearWorkPos: CGPoint(x: -12, y: 18),
                farWorkPos: CGPoint(x: 14, y: 18),
                nearWorkRot: 0.18,
                farWorkRot: -0.18,
                nearThinkPos: CGPoint(x: -9, y: 24),
                farThinkPos: CGPoint(x: 13, y: 17),
                nearThinkRot: 0.55,
                nearWaitPos: CGPoint(x: -15, y: 29),
                nearWaitRot: 0.95,
                nearRestPos: CGPoint(x: -11, y: 17),
                farRestPos: CGPoint(x: 13, y: 17)
            )
        }
    }

    private static func smoothClipPath(from points: [CGPoint]) -> UIBezierPath {
        let path = UIBezierPath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for pt in points.dropFirst() {
            path.addLine(to: pt)
        }
        path.close()
        return path
    }

    // MARK: - Hand-Drawn Charcoal Q-Version Torso & Short Round Paws (Rasterized Once)

    private static func pawTexture(id: StudioAgentID, size: CGSize, ink: UIColor, paper: UIColor) -> SKTexture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let w = size.width
            let h = size.height
            let rect = CGRect(x: 1.2, y: 1.2, width: w - 2.4, height: h - 2.4)
            let paw = UIBezierPath(ovalIn: rect)

            paper.setFill()
            paw.fill()

            // Subtle species fur shading on the upper-back edge of the paw.
            if id != .doubao {
                let shadeAlpha: CGFloat = (id == .dsh || id == .antigravity) ? 0.22 : 0.14
                hatch(paw, in: context.cgContext, from: 2, to: w * 0.58, yMid: h * 0.55, alpha: shadeAlpha)
            }

            ink.setStroke()
            paw.lineWidth = id == .doubao ? 1.05 : 1.15
            paw.stroke()

            // Two tiny soft paw-pad / toe ticks on animal paws (omitted on Doubao's smooth bun nubs).
            if id != .doubao {
                for frac: CGFloat in [0.66, 0.78] {
                    let tick = UIBezierPath()
                    tick.move(to: CGPoint(x: w * frac, y: h - 1.6))
                    tick.addLine(to: CGPoint(x: w * frac - 0.8, y: h - 4.0))
                    tick.lineWidth = 0.85
                    tick.lineCapStyle = .round
                    tick.stroke()
                }
            }
        }
        let tex = SKTexture(image: image)
        tex.filteringMode = .linear
        return tex
    }

    private static func torsoTexture(
        id: StudioAgentID,
        size: CGSize,
        ink: UIColor,
        paper: UIColor
    ) -> SKTexture {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let ctx = context.cgContext
            let w = size.width
            let h = size.height
            ink.setStroke()

            if id == .doubao {
                // Seamless plump round steamed-bun lower belly (no humanoid torso, no dark oval shadow).
                let bun = UIBezierPath()
                bun.move(to: CGPoint(x: w * 0.18, y: h * 0.10))
                bun.addCurve(
                    to: CGPoint(x: w * 0.08, y: h * 0.68),
                    controlPoint1: CGPoint(x: w * 0.06, y: h * 0.24),
                    controlPoint2: CGPoint(x: w * 0.04, y: h * 0.50)
                )
                bun.addCurve(
                    to: CGPoint(x: w * 0.92, y: h * 0.68),
                    controlPoint1: CGPoint(x: w * 0.18, y: h * 0.96),
                    controlPoint2: CGPoint(x: w * 0.82, y: h * 0.96)
                )
                bun.addCurve(
                    to: CGPoint(x: w * 0.82, y: h * 0.10),
                    controlPoint1: CGPoint(x: w * 0.96, y: h * 0.50),
                    controlPoint2: CGPoint(x: w * 0.94, y: h * 0.24)
                )
                bun.close()
                paper.setFill()
                bun.fill()
                hatch(bun, in: ctx, from: w * 0.12, to: w * 0.88, yMid: h * 0.82, alpha: 0.14)

                // Stroke only the outer/bottom silhouette so the neck merges invisibly into the bun head.
                let outline = UIBezierPath()
                outline.move(to: CGPoint(x: w * 0.16, y: h * 0.14))
                outline.addCurve(
                    to: CGPoint(x: w * 0.08, y: h * 0.68),
                    controlPoint1: CGPoint(x: w * 0.06, y: h * 0.28),
                    controlPoint2: CGPoint(x: w * 0.04, y: h * 0.50)
                )
                outline.addCurve(
                    to: CGPoint(x: w * 0.92, y: h * 0.68),
                    controlPoint1: CGPoint(x: w * 0.18, y: h * 0.96),
                    controlPoint2: CGPoint(x: w * 0.82, y: h * 0.96)
                )
                outline.addCurve(
                    to: CGPoint(x: w * 0.84, y: h * 0.14),
                    controlPoint1: CGPoint(x: w * 0.96, y: h * 0.50),
                    controlPoint2: CGPoint(x: w * 0.94, y: h * 0.28)
                )
                outline.lineWidth = 1.25
                outline.lineCapStyle = .round
                outline.stroke()
                return
            }

            // Soft curled tail peeking behind Muse (Shiba) or Antigravity (tabby cat).
            if id == .muse || id == .antigravity {
                let tail = UIBezierPath()
                tail.move(to: CGPoint(x: w * 0.20, y: h * 0.68))
                tail.addCurve(
                    to: CGPoint(x: w * 0.06, y: h * 0.44),
                    controlPoint1: CGPoint(x: w * 0.02, y: h * 0.72),
                    controlPoint2: CGPoint(x: w * 0.01, y: h * 0.50)
                )
                tail.addCurve(
                    to: CGPoint(x: w * 0.22, y: h * 0.54),
                    controlPoint1: CGPoint(x: w * 0.12, y: h * 0.40),
                    controlPoint2: CGPoint(x: w * 0.18, y: h * 0.48)
                )
                paper.setFill()
                tail.fill()
                hatch(tail, in: ctx, from: 1, to: w * 0.22, yMid: h * 0.58, alpha: 0.26)
                tail.lineWidth = 1.15
                tail.stroke()
            }

            // Plump Q-version animal seated torso (open neck join — zero harsh top cutoff stroke).
            let torso = UIBezierPath()
            torso.move(to: CGPoint(x: w * 0.28, y: h * 0.04))
            torso.addCurve(
                to: CGPoint(x: w * 0.15, y: h * 0.70),
                controlPoint1: CGPoint(x: w * 0.15, y: h * 0.22),
                controlPoint2: CGPoint(x: w * 0.10, y: h * 0.52)
            )
            torso.addCurve(
                to: CGPoint(x: w * 0.85, y: h * 0.70),
                controlPoint1: CGPoint(x: w * 0.24, y: h * 0.86),
                controlPoint2: CGPoint(x: w * 0.76, y: h * 0.86)
            )
            torso.addCurve(
                to: CGPoint(x: w * 0.72, y: h * 0.04),
                controlPoint1: CGPoint(x: w * 0.90, y: h * 0.52),
                controlPoint2: CGPoint(x: w * 0.85, y: h * 0.22)
            )
            torso.close()
            paper.setFill()
            torso.fill()

            // Species-specific charcoal pencil fur shading matching the illustrated sprites.
            switch id {
            case .muse:
                hatch(torso, in: ctx, from: w * 0.12, to: w * 0.36, yMid: h * 0.36, alpha: 0.26)
                hatch(torso, in: ctx, from: w * 0.64, to: w * 0.88, yMid: h * 0.36, alpha: 0.24)
            case .antigravity:
                hatch(torso, in: ctx, from: w * 0.12, to: w * 0.44, yMid: h * 0.44, alpha: 0.28)
                // Soft tabby shoulder stripes
                ctx.saveGState()
                torso.addClip()
                UIColor(white: 0.22, alpha: 0.42).setStroke()
                for dy: CGFloat in [0.24, 0.36, 0.48] {
                    let stripe = UIBezierPath()
                    stripe.move(to: CGPoint(x: w * 0.13, y: h * dy))
                    stripe.addQuadCurve(
                        to: CGPoint(x: w * 0.34, y: h * (dy + 0.05)),
                        controlPoint: CGPoint(x: w * 0.22, y: h * (dy - 0.02))
                    )
                    stripe.lineWidth = 1.6
                    stripe.lineCapStyle = .round
                    stripe.stroke()
                }
                ctx.restoreGState()
            case .codex:
                // Spotted dog soft charcoal flank patch
                ctx.saveGState()
                torso.addClip()
                UIColor(white: 0.16, alpha: 0.16).setFill()
                UIBezierPath(ovalIn: CGRect(x: w * 0.62, y: h * 0.30, width: w * 0.26, height: h * 0.28)).fill()
                ctx.restoreGState()
                hatch(torso, in: ctx, from: w * 0.56, to: w * 0.88, yMid: h * 0.58, alpha: 0.22)
            case .dsh:
                // Shaded Basset hound back/haunch matching dsh_idle's dark pencil texture
                hatch(torso, in: ctx, from: w * 0.50, to: w * 0.90, yMid: h * 0.42, alpha: 0.36)
                hatch(torso, in: ctx, from: w * 0.16, to: w * 0.84, yMid: h * 0.72, alpha: 0.22)
            case .doubao:
                break
            }

            // Stroke only left, bottom, right torso sides (top stays seamless under the curved chin).
            let sideStroke = UIBezierPath()
            sideStroke.move(to: CGPoint(x: w * 0.25, y: h * 0.12))
            sideStroke.addCurve(
                to: CGPoint(x: w * 0.15, y: h * 0.70),
                controlPoint1: CGPoint(x: w * 0.15, y: h * 0.28),
                controlPoint2: CGPoint(x: w * 0.10, y: h * 0.52)
            )
            sideStroke.addCurve(
                to: CGPoint(x: w * 0.85, y: h * 0.70),
                controlPoint1: CGPoint(x: w * 0.24, y: h * 0.86),
                controlPoint2: CGPoint(x: w * 0.76, y: h * 0.86)
            )
            sideStroke.addCurve(
                to: CGPoint(x: w * 0.75, y: h * 0.12),
                controlPoint1: CGPoint(x: w * 0.90, y: h * 0.52),
                controlPoint2: CGPoint(x: w * 0.85, y: h * 0.28)
            )
            sideStroke.lineWidth = 1.25
            sideStroke.lineCapStyle = .round
            sideStroke.stroke()

            // Short tucked seated hind paws resting on the stool/chair cushion (compact, never dangling sticks).
            for cx: CGFloat in [w * 0.33, w * 0.67] {
                let footRect = CGRect(x: cx - 6.5, y: h * 0.72, width: 13, height: 10)
                let foot = UIBezierPath(roundedRect: footRect, cornerRadius: 5)
                paper.setFill()
                foot.fill()
                hatch(foot, in: ctx, from: footRect.minX, to: footRect.maxX, yMid: footRect.midY + 2, alpha: 0.20)
                foot.lineWidth = 1.1
                foot.stroke()
            }

            // Muse's signature tie starting right beneath the seamless chin.
            if id == .muse {
                ink.setFill()
                let tie = UIBezierPath()
                tie.move(to: CGPoint(x: w * 0.51, y: h * 0.10))
                tie.addLine(to: CGPoint(x: w * 0.58, y: h * 0.46))
                tie.addLine(to: CGPoint(x: w * 0.51, y: h * 0.58))
                tie.addLine(to: CGPoint(x: w * 0.44, y: h * 0.46))
                tie.close()
                tie.fill()
            }
        }
        let tex = SKTexture(image: image)
        tex.filteringMode = .linear
        return tex
    }

    private static func hatch(
        _ outline: UIBezierPath,
        in ctx: CGContext,
        from: CGFloat,
        to end: CGFloat,
        yMid: CGFloat,
        alpha: CGFloat
    ) {
        ctx.saveGState()
        outline.addClip()
        ctx.setStrokeColor(UIColor(white: 0.14, alpha: alpha).cgColor)
        ctx.setLineWidth(0.65)
        for x in stride(from: from, to: end, by: 1.7) {
            ctx.move(to: CGPoint(x: x, y: yMid + 7))
            ctx.addLine(to: CGPoint(x: x + 6, y: yMid - 7 + sin(x * 0.5)))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}

// MARK: - Desk & Foreground Prop Occlusion Layers

// Traces use the original 1344 × 756 studio_bg.png top-left coordinates.
// Chair backs stay on z=0; seated torsos sit at z=10; desktops at z=14; legs at z=15; props at z=16;
// computer cursors at z=17; and desk-resting front paws sit on top at z=18.5..19.
extension SLStudioSeat {
    static func installDesks(in scene: SKScene) {
        guard let room = UIImage(named: "studio_bg") else { return }
        if let custom = StudioSkinLoader.shared.customSkinsDirectory?.appendingPathComponent("studio_bg.png"),
           FileManager.default.fileExists(atPath: custom.path) { return }
        let crop = CGRect(x: 392, y: 340, width: 588, height: 222)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1

        func addLayer(z: CGFloat, contours: [[CGPoint]]) {
            let image = UIGraphicsImageRenderer(size: crop.size, format: format).image { context in
                let ctx = context.cgContext
                ctx.translateBy(x: -crop.minX, y: -crop.minY)
                for points in contours {
                    ctx.addLines(between: points)
                    ctx.closePath()
                }
                ctx.clip()
                room.draw(in: CGRect(x: 0, y: 0, width: 1344, height: 756))
            }
            let scale = scene.size.width / 1344.0
            let sprite = SKSpriteNode(
                texture: SKTexture(image: image),
                color: .clear,
                size: CGSize(width: crop.width * scale, height: crop.height * scale)
            )
            sprite.position = CGPoint(x: crop.midX * scale, y: scene.size.height - crop.midY * scale)
            sprite.zPosition = z
            scene.addChild(sprite)
        }

        // z=14: Three tabletop surfaces (strictly in front of seated pet bodies at z=10)
        addLayer(z: 14, contours: [
            [CGPoint(x: 404, y: 458), CGPoint(x: 531, y: 408), CGPoint(x: 611, y: 409), CGPoint(x: 611, y: 420),
             CGPoint(x: 546, y: 469), CGPoint(x: 404, y: 469)],
            [CGPoint(x: 566, y: 459), CGPoint(x: 609, y: 423), CGPoint(x: 774, y: 423),
             CGPoint(x: 811, y: 459), CGPoint(x: 811, y: 469), CGPoint(x: 566, y: 469)],
            [CGPoint(x: 789, y: 409), CGPoint(x: 887, y: 407), CGPoint(x: 962, y: 459),
             CGPoint(x: 962, y: 468), CGPoint(x: 830, y: 468)]
        ])

        // z=15: Desk legs & under-desk CPU tower
        addLayer(z: 15, contours: [
            [CGPoint(x: 413, y: 466), CGPoint(x: 425, y: 466), CGPoint(x: 425, y: 556), CGPoint(x: 414, y: 556)],
            [CGPoint(x: 534, y: 466), CGPoint(x: 546, y: 466), CGPoint(x: 546, y: 556), CGPoint(x: 534, y: 556)],
            [CGPoint(x: 572, y: 466), CGPoint(x: 584, y: 466), CGPoint(x: 584, y: 556), CGPoint(x: 572, y: 556)],
            [CGPoint(x: 592, y: 474), CGPoint(x: 646, y: 474), CGPoint(x: 646, y: 554), CGPoint(x: 592, y: 554)],
            [CGPoint(x: 789, y: 466), CGPoint(x: 802, y: 466), CGPoint(x: 802, y: 556), CGPoint(x: 789, y: 556)],
            [CGPoint(x: 826, y: 466), CGPoint(x: 840, y: 466), CGPoint(x: 840, y: 556), CGPoint(x: 826, y: 556)],
            [CGPoint(x: 939, y: 466), CGPoint(x: 951, y: 466), CGPoint(x: 954, y: 556), CGPoint(x: 942, y: 556)]
        ])

        // z=16: Desktop props (coffee cup, laptops, paper stack, right monitor & keyboard)
        // Front paws sit at z=18.5..19 so paws on keyboards/desk edges are never swallowed by cups or screens.
        addLayer(z: 16, contours: [
            [CGPoint(x: 446, y: 413), CGPoint(x: 478, y: 413), CGPoint(x: 475, y: 454), CGPoint(x: 450, y: 454)],
            [CGPoint(x: 478, y: 444), CGPoint(x: 528, y: 392), CGPoint(x: 578, y: 378),
             CGPoint(x: 565, y: 434), CGPoint(x: 518, y: 454)],
            [CGPoint(x: 617, y: 394), CGPoint(x: 688, y: 398), CGPoint(x: 724, y: 436),
             CGPoint(x: 702, y: 452), CGPoint(x: 630, y: 446)],
            [CGPoint(x: 742, y: 416), CGPoint(x: 786, y: 414), CGPoint(x: 804, y: 446), CGPoint(x: 758, y: 454)],
            [CGPoint(x: 816, y: 342), CGPoint(x: 866, y: 360), CGPoint(x: 874, y: 436), CGPoint(x: 822, y: 420)],
            [CGPoint(x: 868, y: 414), CGPoint(x: 890, y: 408), CGPoint(x: 928, y: 436), CGPoint(x: 906, y: 448)]
        ])
    }
}
