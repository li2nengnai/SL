import SpriteKit
import UIKit

/// The original drawings are 384 px square. Keep each face and articulate the body below its chin.
@MainActor
final class SLStudioSeat {
    let node = SKNode()
    private let face: SKSpriteNode
    private let nearPaw: SKSpriteNode
    private let farPaw: SKSpriteNode
    private let blink: SKAction
    private let openEyes: SKTexture

    init?(skin: StudioCharacterSkin) {
        let id = skin.agentID
        let name = "\(skin.skinID)_idle"
        guard skin.skinID == skin.agentID.rawValue,
              let original = UIImage(named: name) else { return nil }
        if let custom = StudioSkinLoader.shared.customSkinsDirectory?.appendingPathComponent(name + ".png"),
           FileManager.default.fileExists(atPath: custom.path) { return nil }

        // Left/right eye centres, lid radii, chin and neck. The masks exclude hand-held props.
        let eyes: [(CGFloat, CGFloat, CGFloat, CGFloat)]
        let chin: CGFloat
        let neck: CGFloat
        let right: CGFloat
        switch skin.agentID {
        case .muse:        eyes = [(161,131,25,12), (238,125,21,11)]; chin = 223; neck = 187; right = 384
        case .antigravity: eyes = [(178,171,24,21), (257,168,20,19)]; chin = 242; neck = 202; right = 384
        case .codex:       eyes = [(149,141,29,26), (240,126,26,25)]; chin = 237; neck = 187; right = 273
        case .dsh:         eyes = [(159,100,24,13), (228,96,17,12)]; chin = 213; neck = 175; right = 274
        case .doubao:      eyes = [(154,95,9,10), (227,103,9,10)]; chin = 201; neck = 214; right = 384
        }
        let ink = UIColor(white: 0.11, alpha: 1)
        let paper = UIColor(red: 0.99, green: 0.975, blue: 0.935, alpha: 1)
        let left: CGFloat = skin.agentID == .doubao ? 110 : 0
        let cutoff: CGFloat = skin.agentID == .codex ? 218 : 163
        let jaw: CGFloat = skin.agentID == .dsh ? 245 : right
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let drop: CGFloat = skin.agentID == .dsh ? 32 : 0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 384, height: chin + drop), format: format)
        func head(closed: Bool) -> SKTexture {
            let image = renderer.image { context in
                let clip = UIBezierPath()
                clip.move(to: .zero)
                for point in [CGPoint(x: 384, y: 0), CGPoint(x: 384, y: cutoff), CGPoint(x: right, y: cutoff),
                              CGPoint(x: jaw, y: chin), CGPoint(x: 142, y: chin),
                              CGPoint(x: 142, y: chin + drop), CGPoint(x: left, y: chin + drop),
                              CGPoint(x: left, y: 128), CGPoint(x: 0, y: 128)] {
                    clip.addLine(to: point)
                }
                clip.close()
                context.cgContext.saveGState()
                clip.addClip()
                original.draw(in: CGRect(x: 0, y: 0, width: 384, height: 384))
                context.cgContext.restoreGState()
                guard closed else { return }
                for (x, y, rx, ry) in eyes {
                    paper.setFill()
                    UIBezierPath(ovalIn: CGRect(x: x-rx, y: y-ry, width: 2*rx, height: 2*ry)).fill()
                    let lid = UIBezierPath()
                    lid.move(to: CGPoint(x: x-rx, y: y-2))
                    lid.addQuadCurve(to: CGPoint(x: x+rx, y: y-2), controlPoint: CGPoint(x: x, y: y+ry))
                    ink.setStroke()
                    lid.lineWidth = 4.5
                    lid.lineCapStyle = .round
                    lid.stroke()
                }
            }
            return SKTexture(image: image)
        }
        let open = head(closed: false)
        let closed = head(closed: true)
        openEyes = open
        face = SKSpriteNode(texture: open, color: .clear, size: CGSize(width: 384 * 0.34, height: (chin + drop) * 0.34))
        face.anchorPoint = CGPoint(x: neck / 384, y: drop / (chin + drop))
        face.position.y = 34
        face.zPosition = 2
        blink = .repeatForever(.sequence([
            .wait(forDuration: Double.random(in: 3.1...5.4), withRange: 1.6),
            .setTexture(closed), .wait(forDuration: 0.115), .setTexture(open)
        ]))

        let arm = Self.pawTexture(ink: ink, paper: paper)
        nearPaw = SKSpriteNode(texture: arm, color: .clear, size: CGSize(width: 31, height: 14))
        farPaw = SKSpriteNode(texture: arm, color: .clear, size: CGSize(width: 24, height: 13))
        node.xScale = id == .dsh || id == .codex || id == .doubao ? -1 : 1
        let body = SKSpriteNode(texture: Self.lapTexture(id: id, ink: ink, paper: paper), color: .clear,
                                size: CGSize(width: 62, height: 58))
        body.position.y = 10
        node.addChild(body)
        node.addChild(face)
        for paw in [nearPaw, farPaw] {
            paw.anchorPoint = CGPoint(x: 0.12, y: 0.5)
            paw.zPosition = paw === nearPaw ? 6 : 5
            node.addChild(paw)
        }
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
            node.position.y = 6
            node.run(.moveTo(y: 0, duration: 0.22), withKey: "settle")
            face.run(blink, withKey: "blink")
        }
        for paw in [nearPaw, farPaw] { paw.removeAllActions() }
        nearPaw.position = CGPoint(x: -13, y: 21)
        farPaw.position = CGPoint(x: 12, y: 20)
        nearPaw.zRotation = -0.66
        farPaw.zRotation = -1.24
        nearPaw.xScale = 1
        nearPaw.zPosition = 3
        farPaw.zPosition = 2.5
        face.removeAction(forKey: "nod")
        face.zRotation = 0
        face.position.y = 34
        let breath = Double.random(in: 1.35...1.85)
        face.run(.repeatForever(.sequence([
            .moveBy(x: 0, y: 1.6, duration: breath), .moveBy(x: 0, y: -1.6, duration: breath)
        ])), withKey: "breath")
        switch state {
        case .thinking:
            nearPaw.zPosition = 6
            nearPaw.zRotation = 1.78
            face.run(.repeatForever(.sequence([.rotate(toAngle: 0.105, duration: 0.8),
                                                .rotate(toAngle: 0.035, duration: 1.45)])), withKey: "nod")
        case .streaming:
            nearPaw.zPosition = 6
            farPaw.zPosition = 5
            nearPaw.zRotation = -0.16
            farPaw.zRotation = -0.25
            let beat = Double.random(in: 0.10...0.14)
            let stroke = SKAction.sequence([.moveBy(x: 0, y: -3, duration: beat),
                                            .moveBy(x: 0, y: 3, duration: beat)])
            for paw in [nearPaw, farPaw] {
                paw.run(.sequence([.wait(forDuration: paw === nearPaw ? beat : 0),
                                    .repeatForever(.sequence([.repeat(stroke, count: 6), .wait(forDuration: 0.38)]))]))
            }
            face.run(.repeatForever(.sequence([.rotate(toAngle: -0.05, duration: 0.32),
                                                .rotate(toAngle: 0, duration: 0.55)])), withKey: "nod")
        case .waiting:
            nearPaw.zPosition = 6
            nearPaw.xScale = 1.28
            nearPaw.zRotation = 2.44
            nearPaw.run(.repeatForever(.sequence([.rotate(toAngle: 2.03, duration: 0.32),
                                                   .rotate(toAngle: 2.44, duration: 0.39),
                                                   .wait(forDuration: 1.8)])))
        case .completed:
            nearPaw.zPosition = 6
            nearPaw.run(.sequence([.rotate(toAngle: 2.4, duration: 0.24), .wait(forDuration: 0.26),
                                   .rotate(toAngle: -0.66, duration: 0.36)]))
            node.run(.sequence([.scaleY(to: 0.94, duration: 0.1), .scaleY(to: 1.08, duration: 0.16),
                                .scaleY(to: 1, duration: 0.28)]), withKey: "cheer")
        case .resting:
            face.zRotation = -0.10
            face.position.y = 31
        case .idle, .overworked:
            break
        }
    }

    // Rasterize the ink contours once per seat, never in the SpriteKit frame loop.
    private static func pawTexture(ink: UIColor, paper: UIColor) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 31, height: 14)).image { context in
            ink.setStroke()
            paper.setFill()
            let paw = UIBezierPath()
            paw.move(to: CGPoint(x: 5, y: 2))
            paw.addCurve(to: CGPoint(x: 23, y: 2), controlPoint1: CGPoint(x: 10, y: 5), controlPoint2: CGPoint(x: 17, y: 0))
            paw.addCurve(to: CGPoint(x: 23, y: 13), controlPoint1: CGPoint(x: 32, y: 2), controlPoint2: CGPoint(x: 32, y: 12))
            paw.addCurve(to: CGPoint(x: 3, y: 11), controlPoint1: CGPoint(x: 16, y: 13), controlPoint2: CGPoint(x: 6, y: 14))
            paw.addQuadCurve(to: CGPoint(x: 5, y: 2), controlPoint: CGPoint(x: -1, y: 5))
            paw.fill()
            paw.lineWidth = 1.1
            paw.stroke()
            hatch(paw, in: context.cgContext, from: 1, to: 16, offset: 12)
            for x in [22, 25] {
                let line = UIBezierPath()
                line.move(to: CGPoint(x: x, y: 12))
                line.addLine(to: CGPoint(x: x-1, y: 9))
                line.stroke()
            }
        }
        return SKTexture(image: image)
    }

    private static func hatch(_ outline: UIBezierPath, in ctx: CGContext, from: CGFloat, to end: CGFloat, offset: CGFloat) {
        ctx.saveGState()
        outline.addClip()
        ctx.setStrokeColor(UIColor(white: 0.14, alpha: 0.36).cgColor)
        ctx.setLineWidth(0.6)
        for x in stride(from: from, to: end, by: 1.4) {
            ctx.move(to: CGPoint(x: x, y: offset + 4))
            ctx.addLine(to: CGPoint(x: x + 6, y: offset - 3 + sin(x)))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func lapTexture(id: StudioAgentID, ink: UIColor, paper: UIColor) -> SKTexture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 62, height: 58)).image { context in
            ink.setStroke()
            let ctx = context.cgContext
            let torso = UIBezierPath()
            UIColor(white: 0.14, alpha: 0.19).setFill()
            UIBezierPath(ovalIn: CGRect(x: 5, y: 34, width: 52, height: 9)).fill()
            torso.move(to: CGPoint(x: 21, y: 1))
            torso.addCurve(to: CGPoint(x: 13, y: 37), controlPoint1: CGPoint(x: 13, y: 14), controlPoint2: CGPoint(x: 6, y: 31))
            torso.addCurve(to: CGPoint(x: 48, y: 36), controlPoint1: CGPoint(x: 19, y: 43), controlPoint2: CGPoint(x: 42, y: 45))
            torso.addCurve(to: CGPoint(x: 41, y: 1), controlPoint1: CGPoint(x: 55, y: 26), controlPoint2: CGPoint(x: 47, y: 9))
            torso.close()
            paper.setFill()
            torso.fill()
            torso.lineWidth = 1.35
            torso.stroke()
            hatch(torso, in: ctx, from: 9, to: 18, offset: 20)
            hatch(torso, in: ctx, from: 11, to: 44, offset: 40)
            if id != .doubao {
                for x: CGFloat in [16, 36] {
                    let foot = UIBezierPath()
                    foot.move(to: CGPoint(x: x, y: 35))
                    foot.addCurve(to: CGPoint(x: x+3, y: 53), controlPoint1: CGPoint(x: x-3, y: 36), controlPoint2: CGPoint(x: x+4, y: 46))
                    foot.addCurve(to: CGPoint(x: x+11, y: 48), controlPoint1: CGPoint(x: x+15, y: 56), controlPoint2: CGPoint(x: x+20, y: 53))
                    foot.addQuadCurve(to: CGPoint(x: x+9, y: 34), controlPoint: CGPoint(x: x+12, y: 36))
                    foot.fill()
                    foot.lineWidth = 1.15
                    foot.stroke()
                    hatch(foot, in: ctx, from: x, to: x+8, offset: 49)
                }
            }
            if id == .muse {
                ink.setFill()
                let tie = UIBezierPath()
                tie.move(to: CGPoint(x: 33, y: 7))
                tie.addLine(to: CGPoint(x: 37, y: 25))
                tie.addLine(to: CGPoint(x: 33, y: 30))
                tie.addLine(to: CGPoint(x: 29, y: 25))
                tie.close()
                tie.fill()
            }
        }
        return SKTexture(image: image)
    }
}

// Traces use the original 1344 × 756 background's top-left coordinates.
// Chair backs remain on the wall layer. The desktop passes between torsos and paws.
extension SLStudioSeat {
    static func installDesks(in scene: SKScene) {
        guard let room = UIImage(named: "studio_bg") else { return }
        if let custom = StudioSkinLoader.shared.customSkinsDirectory?.appendingPathComponent("studio_bg.png"),
           FileManager.default.fileExists(atPath: custom.path) { return }
        let crop = CGRect(x: 392, y: 340, width: 588, height: 220)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        func layer(_ z: CGFloat, _ contours: [[CGPoint]]) {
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
            let scale = scene.size.width / 1344
            let desk = SKSpriteNode(texture: SKTexture(image: image), color: .clear,
                                    size: CGSize(width: crop.width * scale, height: crop.height * scale))
            desk.position = CGPoint(x: crop.midX * scale, y: scene.size.height - crop.midY * scale)
            desk.zPosition = z
            scene.addChild(desk)
        }
        layer(14, [
            [CGPoint(x: 404, y: 458), CGPoint(x: 531, y: 408), CGPoint(x: 611, y: 409), CGPoint(x: 611, y: 420),
             CGPoint(x: 546, y: 469), CGPoint(x: 404, y: 469)],
            [CGPoint(x: 566, y: 459), CGPoint(x: 609, y: 423), CGPoint(x: 774, y: 423),
             CGPoint(x: 811, y: 459), CGPoint(x: 811, y: 469), CGPoint(x: 566, y: 469)],
            [CGPoint(x: 789, y: 409), CGPoint(x: 887, y: 407), CGPoint(x: 962, y: 459),
             CGPoint(x: 962, y: 468), CGPoint(x: 830, y: 468)]
        ])
        layer(17, [
            [CGPoint(x: 413, y: 466), CGPoint(x: 425, y: 466), CGPoint(x: 425, y: 555), CGPoint(x: 414, y: 555)],
            [CGPoint(x: 939, y: 466), CGPoint(x: 951, y: 466), CGPoint(x: 954, y: 556), CGPoint(x: 942, y: 556)],
            [CGPoint(x: 448, y: 418), CGPoint(x: 459, y: 415), CGPoint(x: 476, y: 418),
             CGPoint(x: 473, y: 453), CGPoint(x: 452, y: 453)],
            [CGPoint(x: 514, y: 449), CGPoint(x: 529, y: 395), CGPoint(x: 577, y: 380), CGPoint(x: 563, y: 431)],
            [CGPoint(x: 619, y: 396), CGPoint(x: 685, y: 400), CGPoint(x: 697, y: 450), CGPoint(x: 632, y: 444)],
            [CGPoint(x: 820, y: 345), CGPoint(x: 865, y: 362), CGPoint(x: 873, y: 432), CGPoint(x: 826, y: 417)]
        ])
    }
}
