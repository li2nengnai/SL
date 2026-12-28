import SwiftUI
import SpriteKit
import UIKit

// MARK: - 1. Public Identifiers, States & Interactive Callbacks

public enum StudioAgentID: String, CaseIterable, Identifiable, Sendable {
    case muse
    case antigravity
    case dsh
    case doubao
    case codex

    public var id: String { rawValue }
}

public enum StudioAgentWorkState: Equatable, Sendable {
    case idle
    case thinking(summary: String? = nil)
    case streaming(summary: String? = nil)
    case resting
    case waiting
    case completed
    case overworked(summary: String? = nil)

    public var isWorking: Bool {
        switch self {
        case .thinking, .streaming, .overworked: return true
        case .idle, .resting, .waiting, .completed: return false
        }
    }

    public var bubbleText: String? {
        switch self {
        case .thinking(let s), .streaming(let s), .overworked(let s): return s
        case .resting: return "zZz"
        case .waiting: return "等你回复"
        case .completed: return "完成了"
        case .idle: return nil
        }
    }
}

public enum StudioInteractiveTarget: Equatable, Sendable {
    case agent(StudioAgentID)
    case whiteboard
    case computer(StudioAgentID) // .codex, .antigravity, .dsh
    case coffeeMachine
    case beanbag
}

// MARK: - 2. Hot-Swappable Character Skin Protocol & Loader

/// Decouples Studio logic from sprite artwork.
/// Replace any character later simply by changing `skinID` or dropping
/// override PNGs into `Documents/StudioSkins/<skinID>_<pose>.png`.
public struct StudioCharacterSkin: Sendable {
    public let agentID: StudioAgentID
    public var skinID: String
    public var displayName: String
    /// 4th action frame suffix: `"work"` for workers, `"nap"` for doubao
    public var actionFrameSuffix: String
    /// Relative visual height as a fraction of the 16:9 stage height
    public var heightRatio: CGFloat
    /// Normalized desk/work anchor in `studio_bg.png` (origin: bottom-left, 0...1)
    public var workAnchor: CGPoint
    /// Preferred horizontal patrol range along the wooden walkway (0...1)
    public var patrolXRange: ClosedRange<CGFloat>
    /// Whether this character prefers the beanbag when resting
    public var prefersBeanbagOnRest: Bool

    public init(
        agentID: StudioAgentID,
        skinID: String,
        displayName: String,
        actionFrameSuffix: String = "work",
        heightRatio: CGFloat = 0.255,
        workAnchor: CGPoint,
        patrolXRange: ClosedRange<CGFloat>,
        prefersBeanbagOnRest: Bool = false
    ) {
        self.agentID = agentID
        self.skinID = skinID
        self.displayName = displayName
        self.actionFrameSuffix = actionFrameSuffix
        self.heightRatio = heightRatio
        self.workAnchor = workAnchor
        self.patrolXRange = patrolXRange
        self.prefersBeanbagOnRest = prefersBeanbagOnRest
    }

    public static let defaultSkins: [StudioAgentID: StudioCharacterSkin] = [
        .muse: StudioCharacterSkin(
            agentID: .muse,
            skinID: "muse",
            displayName: "Muse",
            actionFrameSuffix: "work",
            heightRatio: 0.265,
            workAnchor: SLStudioAnchors.muse.workPosition,
            patrolXRange: 0.15...0.26
        ),
        .antigravity: StudioCharacterSkin(
            agentID: .antigravity,
            skinID: "antigravity",
            displayName: "反重力",
            actionFrameSuffix: "work",
            heightRatio: 0.250,
            workAnchor: SLStudioAnchors.antigravity.workPosition,
            patrolXRange: 0.29...0.41
        ),
        .codex: StudioCharacterSkin(
            agentID: .codex,
            skinID: "codex",
            displayName: "Codex",
            actionFrameSuffix: "work",
            heightRatio: 0.255,
            workAnchor: SLStudioAnchors.codex.workPosition,
            patrolXRange: 0.45...0.56
        ),
        .dsh: StudioCharacterSkin(
            agentID: .dsh,
            skinID: "dsh",
            displayName: "DSH",
            actionFrameSuffix: "work",
            heightRatio: 0.260,
            workAnchor: SLStudioAnchors.dsh.workPosition,
            patrolXRange: 0.59...0.71
        ),
        .doubao: StudioCharacterSkin(
            agentID: .doubao,
            skinID: "doubao",
            displayName: "豆包",
            actionFrameSuffix: "nap",
            heightRatio: 0.245,
            workAnchor: SLStudioAnchors.doubao.workPosition,
            patrolXRange: 0.81...0.93,
            prefersBeanbagOnRest: true
        )
    ]
}

@MainActor
public final class StudioSkinLoader {
    public static let shared = StudioSkinLoader()
    private var cache: [String: SKTexture] = [:]

    /// Optional sandbox directory for runtime skin hot-swapping:
    /// `<App Documents>/StudioSkins/<name>.png`
    public var customSkinsDirectory: URL? {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("StudioSkins", isDirectory: true)
    }

    public func clearCache() {
        cache.removeAll()
    }

    public func texture(named name: String) -> SKTexture {
        if let cached = cache[name] {
            return cached
        }

        // 1. Runtime override from Documents/StudioSkins/<name>.png
        if let customURL = customSkinsDirectory?.appendingPathComponent("\(name).png"),
           FileManager.default.fileExists(atPath: customURL.path),
           let uiImage = UIImage(contentsOfFile: customURL.path) {
            let tex = SKTexture(image: uiImage)
            tex.filteringMode = .linear
            cache[name] = tex
            return tex
        }

        // 2. Bundle / Assets.xcassets lookup
        if let uiImage = UIImage(named: name) {
            let tex = SKTexture(image: uiImage)
            tex.filteringMode = .linear
            cache[name] = tex
            return tex
        }

        // 3. Safe fallback placeholder so missing assets never crash
        let placeholder = Self.makePlaceholderTexture(label: name)
        cache[name] = placeholder
        return placeholder
    }

    private static func makePlaceholderTexture(label: String) -> SKTexture {
        let size = CGSize(width: 128, height: 128)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            UIColor(white: 0.95, alpha: 1).setFill()
            UIColor(white: 0.15, alpha: 1).setStroke()
            let rect = CGRect(x: 8, y: 8, width: 112, height: 112)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 24)
            path.fill()
            path.lineWidth = 3
            path.stroke()

            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 12, weight: .bold),
                .foregroundColor: UIColor(white: 0.15, alpha: 1)
            ]
            let text = NSString(string: label)
            let textSize = text.size(withAttributes: attrs)
            text.draw(
                at: CGPoint(x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2),
                withAttributes: attrs
            )
        }
        return SKTexture(image: image)
    }
}

// MARK: - 3. Internal Hotspot & Agent Node Definitions

private struct StudioHotspotSpec {
    let target: StudioInteractiveTarget
    /// Normalized rect in 16:9 stage coordinates (origin: bottom-left, 0...1)
    let normalizedRect: CGRect
}

@MainActor
private final class StudioAgentActor {
    let skin: StudioCharacterSkin
    let container: SKNode
    let sprite: SKSpriteNode
    let seat: SLStudioSeat?
    let activeAura: SKShapeNode
    let selectionRing: SKShapeNode
    let bubbleNode: SKNode
    let bubbleBg: SKShapeNode
    let bubbleLabel: SKLabelNode

    var state: StudioAgentWorkState = .idle
    var workElapsed: TimeInterval = 0
    var idleElapsed: TimeInterval = 0
    var isMessyVisualActive: Bool = false
    var isWalking: Bool = false
    var nextPatrolTime: TimeInterval = 0

    init(skin: StudioCharacterSkin, stageSize: CGSize) {
        self.skin = skin
        self.seat = SLStudioSeat(skin: skin)
        self.container = SKNode()
        self.container.name = "agent_\(skin.agentID.rawValue)"

        // Foot-aligned bottom-center anchor matches our 384x384 cut PNGs
        let idleTex = StudioSkinLoader.shared.texture(named: "\(skin.skinID)_idle")
        let side = stageSize.height * skin.heightRatio
        self.sprite = SKSpriteNode(texture: idleTex, color: .clear, size: CGSize(width: side, height: side))
        self.sprite.anchorPoint = CGPoint(x: 0.5, y: 0.0)
        self.sprite.name = "agent_\(skin.agentID.rawValue)"

        // Warm active-duty aura under the feet when on duty
        let auraRect = CGRect(x: -side * 0.36, y: -7, width: side * 0.72, height: 20)
        self.activeAura = SKShapeNode(ellipseIn: auraRect)
        self.activeAura.fillColor = UIColor(red: 0.86, green: 0.62, blue: 0.20, alpha: 0.22)
        self.activeAura.strokeColor = UIColor(red: 0.78, green: 0.50, blue: 0.12, alpha: 0.85)
        self.activeAura.lineWidth = 2.0
        self.activeAura.zPosition = -2
        self.activeAura.isHidden = true

        // Subtle monochrome selection ellipse under the feet
        let ringRect = CGRect(x: -side * 0.30, y: -4, width: side * 0.60, height: 14)
        self.selectionRing = SKShapeNode(ellipseIn: ringRect)
        self.selectionRing.fillColor = UIColor(white: 0.12, alpha: 0.10)
        self.selectionRing.strokeColor = UIColor(white: 0.12, alpha: 0.72)
        self.selectionRing.lineWidth = 1.6
        self.selectionRing.zPosition = -1
        self.selectionRing.isHidden = true

        // Minimalist monochrome speech/status bubble above head
        self.bubbleNode = SKNode()
        self.bubbleNode.position = CGPoint(x: 0, y: side + 10)
        self.bubbleNode.zPosition = 20
        self.bubbleNode.isHidden = true

        self.bubbleBg = SKShapeNode()
        self.bubbleBg.fillColor = UIColor(white: 0.99, alpha: 0.94)
        self.bubbleBg.strokeColor = UIColor(white: 0.12, alpha: 0.85)
        self.bubbleBg.lineWidth = 1.4

        self.bubbleLabel = SKLabelNode(fontNamed: "PingFangSC-Medium")
        self.bubbleLabel.fontSize = 11
        self.bubbleLabel.fontColor = UIColor(white: 0.10, alpha: 1.0)
        self.bubbleLabel.verticalAlignmentMode = .center
        self.bubbleLabel.horizontalAlignmentMode = .center

        self.bubbleNode.addChild(bubbleBg)
        self.bubbleNode.addChild(bubbleLabel)

        self.container.addChild(activeAura)
        self.container.addChild(selectionRing)
        self.container.addChild(sprite)
        if let seat { container.addChild(seat.node) }
        self.container.addChild(bubbleNode)
    }

    func stand() {
        if let seat, !seat.node.isHidden { seat.stand() }
        sprite.isHidden = false
        bubbleNode.position.y = sprite.size.height + 10
    }

    func setActiveHighlight(_ active: Bool) {
        activeAura.removeAction(forKey: "aura_pulse")
        activeAura.isHidden = !active
        guard active else {
            activeAura.alpha = 1.0
            activeAura.setScale(1.0)
            return
        }
        let pulse = SKAction.repeatForever(.sequence([
            .group([.scale(to: 1.08, duration: 0.7), .fadeAlpha(to: 0.95, duration: 0.7)]),
            .group([.scale(to: 0.96, duration: 0.7), .fadeAlpha(to: 0.45, duration: 0.7)])
        ]))
        activeAura.run(pulse, withKey: "aura_pulse")
    }

    func showBubble(_ text: String?, autoHideAfter delay: TimeInterval? = nil) {
        bubbleNode.removeAction(forKey: "bubble_autohide")
        guard let text, !text.isEmpty else {
            bubbleNode.isHidden = true
            return
        }
        let clipped = text.count > 9 ? String(text.prefix(8)) + "…" : text
        bubbleLabel.text = clipped
        let padX: CGFloat = 10
        let w = max(34, bubbleLabel.frame.width + padX * 2)
        let h: CGFloat = 22
        bubbleBg.path = UIBezierPath(
            roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h),
            cornerRadius: 11
        ).cgPath
        bubbleNode.isHidden = false
        bubbleNode.alpha = 1
        bubbleNode.setScale(0.85)
        bubbleNode.run(.scale(to: 1.0, duration: 0.14))

        if let delay {
            let hide = SKAction.sequence([
                .wait(forDuration: delay),
                .fadeOut(withDuration: 0.2),
                .run { [weak self] in self?.bubbleNode.isHidden = true }
            ])
            bubbleNode.run(hide, withKey: "bubble_autohide")
        }
    }
}

// MARK: - 4. SpriteKit Studio Scene

@MainActor
public final class SLStudioScene: SKScene {

    // Logical 16:9 coordinate space (matches 1344x756 studio_bg.png)
    public static let logicalSize = CGSize(width: 960, height: 540)

    /// Seconds of continuous work before a character degrades into `*_messy`
    public var overworkThresholdSeconds: TimeInterval = 90.0

    /// Seconds of idle/rest needed to recover from `*_messy` automatically
    public var autoRecoverIdleSeconds: TimeInterval = 8.0

    /// Callback fired whenever the user taps a character, whiteboard, computer, coffee machine, or beanbag
    public var onInteract: ((StudioInteractiveTarget) -> Void)?

    /// Fill container edge-to-edge (landscape full-bleed) vs aspect-fit (portrait)
    public var fillsContainer: Bool = false {
        didSet {
            scaleMode = fillsContainer ? .aspectFill : .aspectFit
        }
    }

    private var skins: [StudioAgentID: StudioCharacterSkin]
    private var actors: [StudioAgentID: StudioAgentActor] = [:]
    private var hotspotNodes: [(spec: StudioHotspotSpec, node: SKShapeNode)] = []
    private var computerCursors: [StudioAgentID: SKShapeNode] = [:]
    private var backgroundNode: SKSpriteNode?
    private var selectedAgent: StudioAgentID = .muse
    private var latestStates: [StudioAgentID: StudioAgentWorkState] = [:]
    private var demonstratingOverwork = false
    private var isCoffeeBreakActive = false
    private var lastUpdateTime: TimeInterval = 0

    // Calibrated normalized rects for `studio_bg.png` (origin: bottom-left)
    private let hotspotSpecs: [StudioHotspotSpec] = [
        StudioHotspotSpec(target: .whiteboard, normalizedRect: CGRect(x: 0.03, y: 0.40, width: 0.17, height: 0.35)),
        StudioHotspotSpec(target: .computer(.antigravity), normalizedRect: CGRect(x: 0.31, y: 0.35, width: 0.13, height: 0.19)),
        StudioHotspotSpec(target: .computer(.codex), normalizedRect: CGRect(x: 0.45, y: 0.35, width: 0.13, height: 0.19)),
        StudioHotspotSpec(target: .computer(.dsh), normalizedRect: CGRect(x: 0.59, y: 0.35, width: 0.12, height: 0.21)),
        StudioHotspotSpec(target: .coffeeMachine, normalizedRect: CGRect(x: 0.79, y: 0.49, width: 0.08, height: 0.17)),
        StudioHotspotSpec(target: .beanbag, normalizedRect: CGRect(x: 0.89, y: 0.32, width: 0.09, height: 0.13))
    ]

    // Screen cursor anchor points for the 3 central computers
    private let computerScreenAnchors: [StudioAgentID: CGPoint] = [
        .antigravity: CGPoint(x: 0.388, y: 0.445),
        .codex: CGPoint(x: 0.495, y: 0.442),
        .dsh: CGPoint(x: 0.630, y: 0.478)
    ]

    private let walkwayYRange: ClosedRange<CGFloat> = 0.135...0.215
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    public init(skins: [StudioAgentID: StudioCharacterSkin] = StudioCharacterSkin.defaultSkins) {
        self.skins = skins
        super.init(size: Self.logicalSize)
        self.scaleMode = .aspectFit
        self.backgroundColor = UIColor(red: 0.968, green: 0.965, blue: 0.955, alpha: 1.0)
    }

    @available(*, unavailable)
    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMove(to view: SKView) {
        super.didMove(to: view)
        haptic.prepare()
        guard backgroundNode == nil else { return }
        setupBackground()
        setupHotspotsAndScreens()
        setupAgents()
        updateAgentStates(latestStates)
    }

    // MARK: - Scene Setup

    private func setupBackground() {
        let bgTex = StudioSkinLoader.shared.texture(named: "studio_bg")
        let bg = SKSpriteNode(texture: bgTex, color: .clear, size: size)
        bg.position = CGPoint(x: size.width / 2, y: size.height / 2)
        bg.zPosition = 0
        addChild(bg)
        self.backgroundNode = bg
        SLStudioSeat.installDesks(in: self)
        let amber = UIColor(red: 0.95, green: 0.67, blue: 0.29, alpha: 0.4)
        for x: CGFloat in [394, 666, 943] {
            let light = SKShapeNode(rectOf: CGSize(width: 93, height: 2), cornerRadius: 1)
            light.position = denormalize(CGPoint(x: x / 1344, y: 1 - 134 / 756.0))
            light.zPosition = 1
            light.strokeColor = amber
            light.fillColor = amber
            light.glowWidth = 8
            light.alpha = 0.3
            light.run(.repeatForever(.sequence([
                .fadeAlpha(to: 0.74, duration: Double.random(in: 2.7...4.5)),
                .fadeAlpha(to: 0.3, duration: 3.3)
            ])))
            addChild(light)
        }
        let curl = CGMutablePath()
        curl.move(to: .zero)
        curl.addCurve(to: CGPoint(x: 3, y: 22), control1: CGPoint(x: -10, y: 7), control2: CGPoint(x: 12, y: 14))
        let steam = SKShapeNode(path: curl)
        steam.strokeColor = UIColor(white: 0.26, alpha: 0.65)
        steam.zPosition = 2
        let origin = denormalize(CGPoint(x: 0.876, y: 0.562))
        steam.position = origin
        steam.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.6, duration: 0.6),
            .group([.moveBy(x: 5, y: 15, duration: 1.9), .fadeOut(withDuration: 1.9)]),
            .move(to: origin, duration: 0), .wait(forDuration: 0.65)
        ])))
        addChild(steam)
    }

    private func setupHotspotsAndScreens() {
        for spec in hotspotSpecs {
            let rect = denormalize(spec.normalizedRect)
            let node = SKShapeNode(rect: rect, cornerRadius: 10)
            node.fillColor = .clear
            node.strokeColor = .clear
            node.lineWidth = 2.0
            node.zPosition = 5
            addChild(node)
            hotspotNodes.append((spec, node))
        }

        // Subtle monochrome blinking cursor on each active computer screen
        for (agentID, normPoint) in computerScreenAnchors {
            let pt = denormalize(normPoint)
            let cursor = SKShapeNode(rectOf: CGSize(width: 14, height: 4), cornerRadius: 2)
            cursor.position = pt
            cursor.fillColor = UIColor(white: 0.15, alpha: 0.75)
            cursor.zPosition = 18
            cursor.glowWidth = 2.8
            cursor.strokeColor = UIColor(red: 0.86, green: 0.61, blue: 0.23, alpha: 0.6)
            cursor.isHidden = true
            addChild(cursor)
            computerCursors[agentID] = cursor
        }
    }

    private func setupAgents() {
        for id in StudioAgentID.allCases {
            guard let skin = skins[id] else { continue }
            let actor = StudioAgentActor(skin: skin, stageSize: size)
            actor.container.position = denormalize(skin.workAnchor)
            addChild(actor.container)
            actors[id] = actor
            applyState(latestStates[id] ?? .idle, to: actor)
        }
        setSelectedAgent(selectedAgent)
    }

    private func patrolPoint(for skin: StudioCharacterSkin) -> CGPoint {
        let targetX = CGFloat.random(in: skin.patrolXRange)
        return CGPoint(x: targetX, y: CGFloat.random(in: walkwayYRange))
    }

    // MARK: - Public Sync API (Called from SwiftUI / WSS Store)

    public func setSelectedAgent(_ id: StudioAgentID) {
        selectedAgent = id
        for (agentID, actor) in actors {
            actor.selectionRing.isHidden = (agentID != id)
        }
    }

    public func updateAgentStates(_ states: [StudioAgentID: StudioAgentWorkState]) {
        latestStates = states
        guard !demonstratingOverwork && !isCoffeeBreakActive else { return }
        for (id, newState) in states {
            guard let actor = actors[id], actor.state != newState else { continue }
            applyState(newState, to: actor)
        }
    }

    /// Hot-swap skins at runtime after updating `Documents/StudioSkins/` or passing new skin configs
    public func reloadSkins(_ newSkins: [StudioAgentID: StudioCharacterSkin]? = nil) {
        if let newSkins {
            self.skins = newSkins
        }
        StudioSkinLoader.shared.clearCache()
        backgroundNode?.texture = StudioSkinLoader.shared.texture(named: "studio_bg")

        for (id, actor) in actors {
            let currentState = actor.state
            let currentPos = actor.container.position
            actor.container.removeFromParent()

            if let updatedSkin = skins[id] {
                let rebuilt = StudioAgentActor(skin: updatedSkin, stageSize: size)
                rebuilt.container.position = currentPos
                rebuilt.workElapsed = actor.workElapsed
                rebuilt.isMessyVisualActive = actor.isMessyVisualActive
                addChild(rebuilt.container)
                actors[id] = rebuilt
                applyState(currentState, to: rebuilt)
            }
        }
        setSelectedAgent(selectedAgent)
    }

    /// Coffee break: gathers all 5 characters for a cheer/hop break using existing skin textures, then returns to workstations
    public func triggerCoffeeRefresh() {
        removeAction(forKey: "coffee_break_restore")
        demonstratingOverwork = false
        isCoffeeBreakActive = true

        for (id, actor) in actors {
            actor.workElapsed = 0
            actor.isMessyVisualActive = false
            actor.sprite.removeAllActions()
            actor.sprite.position = .zero
            actor.sprite.zRotation = 0
            actor.sprite.setScale(1.0)

            let spot = SLStudioAnchors.desk(for: id).coffeePos
            actor.showBubble("喝咖啡", autoHideAfter: 2.8)
            move(actor: actor, toNormalized: spot) { [weak self] in
                guard let self, self.isCoffeeBreakActive else { return }
                actor.sprite.texture = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_idle")
                actor.sprite.xScale = 1.0
                let hop = SKAction.sequence([
                    .group([
                        .moveBy(x: 0, y: 14, duration: 0.16),
                        .rotate(toAngle: 0.12, duration: 0.16),
                        .scaleY(to: 1.08, duration: 0.16)
                    ]),
                    .group([
                        .moveBy(x: 0, y: -14, duration: 0.16),
                        .rotate(toAngle: -0.10, duration: 0.16),
                        .scaleY(to: 0.94, duration: 0.16)
                    ]),
                    .group([
                        .rotate(toAngle: 0, duration: 0.10),
                        .scaleY(to: 1.0, duration: 0.10)
                    ]),
                    .wait(forDuration: 0.12)
                ])
                actor.sprite.run(.repeat(hop, count: 4), withKey: "coffee_cheer")
            }
        }

        let restore = SKAction.sequence([
            .wait(forDuration: 3.4),
            .run { [weak self] in
                guard let self else { return }
                self.isCoffeeBreakActive = false
                for (id, actor) in self.actors {
                    actor.sprite.removeAction(forKey: "coffee_cheer")
                    actor.sprite.position = .zero
                    actor.sprite.zRotation = 0
                    actor.sprite.setScale(1.0)
                    let targetState = self.latestStates[id] ?? .idle
                    self.applyState(targetState, to: actor)
                }
            }
        ])
        run(restore, withKey: "coffee_break_restore")
    }

    /// Debug helper: immediately pushes all working/idle agents into `*_messy` overworked form
    public func triggerOverworkDemo() {
        demonstratingOverwork = true
        for (_, actor) in actors {
            actor.container.removeAction(forKey: "move_action")
            actor.sprite.removeAllActions()
            actor.sprite.zRotation = 0
            actor.isWalking = false
            actor.workElapsed = overworkThresholdSeconds + 1
            enterMessyMode(for: actor, customText: "魂飞了...")
        }
    }

    // MARK: - State Transitions & Movement

    private func applyState(_ newState: StudioAgentWorkState, to actor: StudioAgentActor) {
        let wasWorking = actor.state.isWorking
        actor.state = newState
        actor.idleElapsed = 0
        actor.setActiveHighlight(newState.isWorking || newState == .waiting)
        updateComputerCursor(for: actor.skin.agentID, active: newState.isWorking)
        switch newState {
        case .idle:
            actor.nextPatrolTime = TimeInterval.random(in: 24...46)
            actor.showBubble(wasWorking ? "告一段落" : nil, autoHideAfter: 1.8)
        case .thinking(let summary):
            actor.showBubble(summary ?? "想一想")
        case .streaming(let summary):
            actor.showBubble(summary ?? "正在写")
        case .overworked(let summary):
            actor.workElapsed = overworkThresholdSeconds
            actor.showBubble(summary ?? "歇一会儿")
        case .resting, .waiting, .completed:
            actor.workElapsed = 0
            actor.isMessyVisualActive = false
            actor.showBubble(newState == .resting ? nil : newState.bubbleText,
                             autoHideAfter: newState == .completed ? 2.0 : nil)
        }
        move(actor: actor, toNormalized: actor.skin.workAnchor) { [weak self, weak actor] in
            guard let self, let actor else { return }
            self.sit(actor)
        }
    }

    private func sit(_ actor: StudioAgentActor) {
        actor.sprite.removeAllActions()
        actor.sprite.position = .zero
        actor.sprite.setScale(1)
        actor.sprite.zRotation = 0
        if actor.state.isWorking && actor.workElapsed >= overworkThresholdSeconds {
            enterMessyMode(for: actor, customText: actor.state.bubbleText)
        } else if let seat = actor.seat {
            actor.sprite.isHidden = true
            actor.container.zPosition = 10
            actor.bubbleNode.position.y = 124
            seat.pose(actor.state)
        } else if actor.state.isWorking {
            setActionPose(for: actor)
        } else {
            setIdlePose(for: actor)
        }
    }

    private func move(
        actor: StudioAgentActor,
        toNormalized targetNorm: CGPoint,
        completion: (() -> Void)? = nil
    ) {
        let dest = denormalize(targetNorm)
        let current = actor.container.position
        let dx = dest.x - current.x
        let dy = dest.y - current.y
        let dist = hypot(dx, dy)

        actor.container.removeAction(forKey: "move_action")
        actor.sprite.removeAction(forKey: "walk_cycle")
        actor.sprite.removeAction(forKey: "work_bob")
        actor.sprite.removeAction(forKey: "waddle_tilt")
        actor.sprite.zRotation = 0

        guard dist > 6 else {
            actor.isWalking = false
            actor.container.position = dest
            updateDepth(for: actor)
            completion?()
            return
        }

        actor.stand()
        actor.sprite.removeAction(forKey: "messy_jitter")
        actor.sprite.position = .zero
        actor.sprite.setScale(1)
        actor.isWalking = true
        updateDepth(for: actor)
        if abs(dx) > 4 {
            actor.sprite.xScale = dx < 0 ? -1.0 : 1.0
        }

        // 2-frame stubby-leg walk cycle (0.14s/frame) + ±4° penguin waddle
        let texL = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_walk_l")
        let texR = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_walk_r")
        let walkAnim = SKAction.repeatForever(.animate(with: [texL, texR], timePerFrame: 0.14))
        actor.sprite.run(walkAnim, withKey: "walk_cycle")

        let tiltAngle: CGFloat = 0.065 // ~3.7 degrees
        let waddle = SKAction.repeatForever(.sequence([
            .rotate(toAngle: tiltAngle, duration: 0.14),
            .rotate(toAngle: -tiltAngle, duration: 0.14)
        ]))
        actor.sprite.run(waddle, withKey: "waddle_tilt")

        let speed: CGFloat = 115.0 // pts/sec
        let duration = TimeInterval(dist / speed)
        let moveAction = SKAction.move(to: dest, duration: duration)
        moveAction.timingMode = .easeInEaseOut

        actor.container.run(SKAction.sequence([
            moveAction,
            .run { [weak self] in
                actor.isWalking = false
                actor.sprite.removeAction(forKey: "walk_cycle")
                actor.sprite.removeAction(forKey: "waddle_tilt")
                actor.sprite.zRotation = 0
                self?.updateDepth(for: actor)
                completion?()
            }
        ]), withKey: "move_action")
    }

    private func setIdlePose(for actor: StudioAgentActor) {
        actor.sprite.removeAction(forKey: "work_bob")
        actor.sprite.removeAction(forKey: "messy_jitter")
        actor.sprite.position = .zero
        let texName = actor.isMessyVisualActive
            ? "\(actor.skin.skinID)_messy"
            : "\(actor.skin.skinID)_idle"
        actor.sprite.texture = StudioSkinLoader.shared.texture(named: texName)
        startGentleBreathing(for: actor)
    }

    private func setActionPose(for actor: StudioAgentActor) {
        actor.sprite.removeAction(forKey: "work_bob")
        actor.isMessyVisualActive = false
        actor.sprite.removeAction(forKey: "messy_jitter")
        actor.sprite.position = .zero
        actor.sprite.xScale = 1.0
        actor.sprite.texture = StudioSkinLoader.shared.texture(
            named: "\(actor.skin.skinID)_\(actor.skin.actionFrameSuffix)"
        )
        // Lively typing / tinkering bounce
        let bob = SKAction.repeatForever(.sequence([
            .scaleY(to: 0.95, duration: 0.11),
            .scaleY(to: 1.03, duration: 0.11)
        ]))
        actor.sprite.run(bob, withKey: "work_bob")
    }

    private func enterMessyMode(for actor: StudioAgentActor, customText: String?) {
        actor.stand()
        updateDepth(for: actor)
        actor.isMessyVisualActive = true
        actor.sprite.removeAction(forKey: "work_bob")
        actor.sprite.xScale = 1.0
        actor.sprite.yScale = 1.0
        actor.sprite.texture = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_messy")

        // Subtle high-frequency overworked hand-drawn tremor
        let jitter = SKAction.repeatForever(.sequence([
            .moveTo(x: -1.3, duration: 0.05),
            .moveTo(x: 1.3, duration: 0.05),
            .moveTo(x: 0.0, duration: 0.05)
        ]))
        actor.sprite.run(jitter, withKey: "messy_jitter")
        if let customText {
            actor.showBubble(customText)
        }
    }

    private func startGentleBreathing(for actor: StudioAgentActor) {
        let breathe = SKAction.repeatForever(.sequence([
            .scaleY(to: 1.025, duration: 0.9),
            .scaleY(to: 0.985, duration: 0.9)
        ]))
        actor.sprite.run(breathe, withKey: "work_bob")
    }

    private func updateComputerCursor(for agentID: StudioAgentID, active: Bool) {
        guard let cursor = computerCursors[agentID] else { return }
        cursor.removeAllActions()
        cursor.isHidden = !active
        if active {
            let blink = SKAction.repeatForever(.sequence([
                .fadeAlpha(to: 0.15, duration: 0.22),
                .fadeAlpha(to: 0.90, duration: 0.22)
            ]))
            cursor.run(blink)
        }
    }

    private func updateDepth(for actor: StudioAgentActor) {
        let normY = actor.container.position.y / max(1, size.height)
        actor.container.zPosition = 50.0 + (1.0 - normY) * 40.0
    }

    // MARK: - Patrol and overwork timer

    public override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdateTime == 0 ? 0 : min(currentTime - lastUpdateTime, 0.1)
        lastUpdateTime = currentTime

        guard !demonstratingOverwork && !isCoffeeBreakActive else { return }
        for (_, actor) in actors {
            if actor.isWalking {
                updateDepth(for: actor)
            }

            if actor.state.isWorking {
                actor.workElapsed += dt
                if !actor.isMessyVisualActive && !actor.isWalking && actor.workElapsed >= overworkThresholdSeconds {
                    enterMessyMode(for: actor, customText: "干不动了...")
                }
            } else if case .idle = actor.state {
                actor.idleElapsed += dt
                if actor.isMessyVisualActive && actor.idleElapsed >= autoRecoverIdleSeconds {
                    actor.workElapsed = 0
                    actor.isMessyVisualActive = false
                    if !actor.isWalking { sit(actor) }
                }
                if !actor.isWalking && actor.idleElapsed >= actor.nextPatrolTime {
                    actor.idleElapsed = 0
                    actor.nextPatrolTime = TimeInterval.random(in: 24...46)
                    move(actor: actor, toNormalized: patrolPoint(for: actor.skin)) { [weak self, weak actor] in
                        guard let self, let actor, actor.state == .idle else { return }
                        self.move(actor: actor, toNormalized: actor.skin.workAnchor) { [weak self, weak actor] in
                            if let actor { self?.sit(actor) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Touch Hit-Testing (Agents -> Interactive Room Objects)

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let location = touch.location(in: self)

        // The monitor in front of a seated actor owns its small overlapping hit region.
        for (id, anchor) in computerScreenAnchors {
            let point = denormalize(anchor)
            if abs(point.x - location.x) < 19, abs(point.y - location.y) < 15 {
                haptic.impactOccurred()
                setSelectedAgent(id)
                onInteract?(.computer(id))
                return
            }
        }
        // 1. Check characters first (front-most zPosition wins)
        let sortedActors = actors.values.sorted { $0.container.zPosition > $1.container.zPosition }
        for actor in sortedActors {
            let localPt = actor.container.convert(location, from: self)
            let hitRect = actor.sprite.isHidden ? CGRect(x: -47, y: -16, width: 94, height: 126)
                : actor.sprite.frame.insetBy(dx: -8, dy: -8)
            if hitRect.contains(localPt) {
                haptic.impactOccurred()
                bounceAgent(actor)
                setSelectedAgent(actor.skin.agentID)
                onInteract?(.agent(actor.skin.agentID))
                return
            }
        }

        // 2. Check room interactive hotspots (whiteboard, 3 computers, coffee machine, beanbag)
        for (spec, node) in hotspotNodes {
            let rect = denormalize(spec.normalizedRect)
            if rect.contains(location) {
                haptic.impactOccurred()
                flashHotspot(node)
                handleInternalHotspotSideEffect(spec.target)
                onInteract?(spec.target)
                return
            }
        }
    }

    private func bounceAgent(_ actor: StudioAgentActor) {
        let pop = SKAction.sequence([
            .scale(to: 1.12, duration: 0.08),
            .scale(to: 1.0, duration: 0.12)
        ])
        if actor.sprite.isHidden {
            actor.seat?.node.run(.sequence([.moveBy(x: 0, y: 4, duration: 0.09),
                                           .moveBy(x: 0, y: -4, duration: 0.14)]))
        } else {
            actor.sprite.run(pop)
        }
        if actor.state == .idle {
            let quips: [StudioAgentID: String] = [
                .muse: "催一下进度",
                .antigravity: "在修了在修了",
                .dsh: "这行确定?",
                .doubao: "喝口奶茶~",
                .codex: "马上编译"
            ]
            actor.showBubble(quips[actor.skin.agentID], autoHideAfter: 1.6)
        }
    }

    private func flashHotspot(_ node: SKShapeNode) {
        node.removeAllActions()
        node.strokeColor = UIColor(white: 0.12, alpha: 0.75)
        node.fillColor = UIColor(white: 0.12, alpha: 0.08)
        node.alpha = 1.0
        node.run(.sequence([
            .wait(forDuration: 0.12),
            .fadeOut(withDuration: 0.22),
            .run {
                node.strokeColor = .clear
                node.fillColor = .clear
                node.alpha = 1.0
            }
        ]))
    }

    private func handleInternalHotspotSideEffect(_ target: StudioInteractiveTarget) {
        switch target {
        case .whiteboard:
            if let muse = actors[.muse] {
                muse.showBubble("看下看板", autoHideAfter: 1.8)
                bounceAgent(muse)
            }
        case .coffeeMachine:
            triggerCoffeeRefresh()
        case .beanbag:
            if !demonstratingOverwork, !isCoffeeBreakActive, let doubao = actors[.doubao],
               !doubao.state.isWorking, !doubao.isWalking, doubao.state != .waiting {
                applyState(.resting, to: doubao)
                doubao.stand()
                updateDepth(for: doubao)
                doubao.sprite.texture = StudioSkinLoader.shared.texture(named: "\(doubao.skin.skinID)_nap")
                doubao.showBubble("zZz")
                startGentleBreathing(for: doubao)
            }
        case .computer(let id):
            setSelectedAgent(id)
        case .agent:
            break
        }
    }

    // MARK: - Coordinate Helpers

    private func denormalize(_ normPoint: CGPoint) -> CGPoint {
        CGPoint(x: normPoint.x * size.width, y: normPoint.y * size.height)
    }

    private func denormalize(_ normRect: CGRect) -> CGRect {
        CGRect(
            x: normRect.origin.x * size.width,
            y: normRect.origin.y * size.height,
            width: normRect.size.width * size.width,
            height: normRect.size.height * size.height
        )
    }
}

// MARK: - 5. Drop-In SwiftUI Wrapper

@MainActor
private final class StudioStageOwner: ObservableObject {
    let scene: SLStudioScene

    init(skins: [StudioAgentID: StudioCharacterSkin], fillsContainer: Bool) {
        scene = SLStudioScene(skins: skins)
        scene.fillsContainer = fillsContainer
    }
}

public enum StudioDemoAction: Equatable {
    case overwork, coffee
}

struct StudioDemoMenu: View {
    @Binding var action: StudioDemoAction?

    var body: some View {
        Menu {
            Button("模拟加班潦草") { action = .overwork }
            Button("全员喝咖啡回血") { action = .coffee }
        } label: {
            Label("演示", systemImage: "theatermasks")
        }
    }
}

@MainActor
public struct SLStudioStageView: View {
    @Binding public var selectedAgent: StudioAgentID
    public let agentStates: [StudioAgentID: StudioAgentWorkState]
    public let fillsContainer: Bool
    public let allowsZoom: Bool
    public let onInteract: (StudioInteractiveTarget) -> Void

    @StateObject private var owner: StudioStageOwner
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var scene: SLStudioScene { owner.scene }
    @State private var baseScale: CGFloat = 1.0
    @State private var pinchRatio: CGFloat = 1.0
    @Binding private var demo: StudioDemoAction?

    private let minZoom: CGFloat = 1.0
    private let maxZoom: CGFloat = 2.6

    private var effectiveScale: CGFloat {
        guard allowsZoom else { return 1.0 }
        return min(maxZoom, max(minZoom, baseScale * pinchRatio))
    }

    public init(
        selectedAgent: Binding<StudioAgentID>,
        agentStates: [StudioAgentID: StudioAgentWorkState],
        skins: [StudioAgentID: StudioCharacterSkin] = StudioCharacterSkin.defaultSkins,
        demo: Binding<StudioDemoAction?> = .constant(nil),
        fillsContainer: Bool = false,
        allowsZoom: Bool = false,
        onInteract: @escaping (StudioInteractiveTarget) -> Void
    ) {
        self._selectedAgent = selectedAgent
        self.agentStates = agentStates
        self._demo = demo
        self.fillsContainer = fillsContainer
        self.allowsZoom = allowsZoom
        self.onInteract = onInteract
        _owner = StateObject(wrappedValue: StudioStageOwner(skins: skins, fillsContainer: fillsContainer))
    }

    public var body: some View {
        stageCanvas
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("SL 工作室舞台")
            .accessibilityIdentifier("studio-stage")
            .overlay(alignment: .topLeading) {
                if allowsZoom && baseScale > 1.02 {
                    Button {
                        withAnimation(.easeOut(duration: 0.18)) {
                            baseScale = 1.0
                            pinchRatio = 1.0
                        }
                    } label: {
                        Text("\(String(format: "%.1f", effectiveScale))x 复位")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10).frame(minHeight: 44)
                            .slGlass(in: Capsule(), interactive: true)
                    }
                    .buttonStyle(.plain)
                    .padding(8)
                }
            }
            .onChange(of: demo) { _, action in
                guard let action else { return }
                demo = nil
                switch action {
                case .overwork: scene.triggerOverworkDemo()
                case .coffee:
                    scene.triggerCoffeeRefresh()
                    onInteract(.coffeeMachine)
                }
            }
            .onAppear {
                scene.fillsContainer = fillsContainer
                scene.onInteract = { [selected = $selectedAgent, onInteract] target in
                    if case .agent(let id) = target {
                        selected.wrappedValue = id
                    } else if case .computer(let id) = target {
                        selected.wrappedValue = id
                    }
                    onInteract(target)
                }
                scene.setSelectedAgent(selectedAgent)
                scene.updateAgentStates(agentStates)
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .onDisappear { scene.onInteract = nil }
            .onChange(of: fillsContainer) { _, fill in
                scene.fillsContainer = fill
                if fill {
                    baseScale = 1.0
                    pinchRatio = 1.0
                }
            }
            .onChange(of: allowsZoom) { _, enabled in
                if !enabled {
                    baseScale = 1.0
                    pinchRatio = 1.0
                }
            }
            .onChange(of: selectedAgent) { _, newValue in
                scene.setSelectedAgent(newValue)
            }
            .onChange(of: agentStates) { _, newStates in
                scene.updateAgentStates(newStates)
            }
    }

    @ViewBuilder
    private var stageCanvas: some View {
        let spriteView = SpriteView(
            scene: scene,
            isPaused: phase != .active,
            preferredFramesPerSecond: lowPower || reduceMotion ? 20 : 60,
            options: [.ignoresSiblingOrder]
        )

        if fillsContainer {
            spriteView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else if allowsZoom {
            spriteView
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .scaleEffect(effectiveScale)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            pinchRatio = value.magnification
                        }
                        .onEnded { value in
                            let clamped = min(maxZoom, max(minZoom, baseScale * value.magnification))
                            baseScale = clamped
                            pinchRatio = 1.0
                        }
                )
        } else {
            spriteView
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}
