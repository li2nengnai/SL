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

    /// Only work-related states (working, thinking, waiting, active dispatch) stay seated at workstations.
    /// Idle, resting, offline, and demo-resting agents leave their chairs and roam the wooden floor freely.
    public var shouldSitAtWorkstation: Bool {
        switch self {
        case .thinking, .streaming, .overworked, .waiting: return true
        case .idle, .resting, .completed: return false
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

// MARK: - 3. Internal Hotspot, Roaming POI & Agent Node Definitions

private struct StudioHotspotSpec {
    let target: StudioInteractiveTarget
    /// Normalized rect in 16:9 stage coordinates (origin: bottom-left, 0...1)
    let normalizedRect: CGRect
}

private enum StudioRoamKind: Equatable {
    case walkway
    case whiteboard
    case coffeeCorner
    case plant
    case sunbeam
}

private struct StudioRoamSpot {
    let point: CGPoint
    let kind: StudioRoamKind
    /// Optional preferred look direction when pausing (`true` = look left, `false` = look right, `nil` = keep current)
    let faceLeftOnPause: Bool?
}

@MainActor
private final class StudioAgentActor {
    let skin: StudioCharacterSkin
    let container: SKNode
    let sprite: SKSpriteNode
    let seat: SLStudioSeat?
    let footShadow: SKShapeNode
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
    var isSeated: Bool = false
    var isReturningToSeat: Bool = false
    var isGreeting: Bool = false
    var greetRemaining: TimeInterval = 0
    var roamPauseRemaining: TimeInterval = 0
    var currentRoamSpot: StudioRoamSpot?
    var targetNormalized: CGPoint?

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

        // Soft warm-charcoal ground shadow beneath roaming feet (hidden while seated on chairs/desks)
        let shadowRect = CGRect(x: -side * 0.25, y: -4, width: side * 0.50, height: 11)
        self.footShadow = SKShapeNode(ellipseIn: shadowRect)
        self.footShadow.fillColor = UIColor(red: 0.14, green: 0.13, blue: 0.11, alpha: 0.15)
        self.footShadow.strokeColor = .clear
        self.footShadow.zPosition = -3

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
        self.selectionRing.fillColor = UIColor(white: 0.12, alpha: 0.09)
        self.selectionRing.strokeColor = UIColor(white: 0.12, alpha: 0.68)
        self.selectionRing.lineWidth = 1.5
        self.selectionRing.zPosition = -1
        self.selectionRing.isHidden = true

        // Minimalist monochrome speech/status bubble above head
        self.bubbleNode = SKNode()
        self.bubbleNode.position = CGPoint(x: 0, y: side + 10)
        self.bubbleNode.zPosition = 30
        self.bubbleNode.isHidden = true

        self.bubbleBg = SKShapeNode()
        self.bubbleBg.fillColor = UIColor(white: 0.99, alpha: 0.95)
        self.bubbleBg.strokeColor = UIColor(white: 0.14, alpha: 0.80)
        self.bubbleBg.lineWidth = 1.25

        self.bubbleLabel = SKLabelNode(fontNamed: "PingFangSC-Medium")
        self.bubbleLabel.fontSize = 11
        self.bubbleLabel.fontColor = UIColor(white: 0.10, alpha: 1.0)
        self.bubbleLabel.verticalAlignmentMode = .center
        self.bubbleLabel.horizontalAlignmentMode = .center

        self.bubbleNode.addChild(bubbleBg)
        self.bubbleNode.addChild(bubbleLabel)

        self.container.addChild(footShadow)
        self.container.addChild(activeAura)
        self.container.addChild(selectionRing)
        self.container.addChild(sprite)
        if let seat { container.addChild(seat.node) }
        self.container.addChild(bubbleNode)
    }

    func stand() {
        isSeated = false
        if let seat, !seat.node.isHidden { seat.stand() }
        sprite.isHidden = false
        footShadow.isHidden = false
        footShadow.alpha = 1.0
        footShadow.setScale(1.0)
        bubbleNode.position.y = sprite.size.height + 10
    }

    func setFacing(left: Bool) {
        // doubao_idle naturally faces left-front; the other four naturally face right-front.
        let naturalLeft = skin.agentID == .doubao
        sprite.xScale = (left == naturalLeft) ? 1.0 : -1.0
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
    private var sceneClock: TimeInterval = 0
    private var pairGreetingCooldown: [String: TimeInterval] = [:]
    private var lastAvoidanceTime: [StudioAgentID: TimeInterval] = [:]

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

    // Furniture obstacle regions (normalized bottom-left coords) that roaming pets steer around
    private let desksObstacle = CGRect(x: 0.285, y: 0.262, width: 0.470, height: 0.235)
    private let stoolObstacle = CGRect(x: 0.178, y: 0.315, width: 0.072, height: 0.095)
    private let bowlsObstacle = CGRect(x: 0.062, y: 0.248, width: 0.102, height: 0.068)
    private let walkableBounds = CGRect(x: 0.10, y: 0.145, width: 0.81, height: 0.215)

    // Calibrated points of interest on the open wooden floor, whiteboard front, coffee/plant corner & afternoon sunbeam
    private let roamSpots: [StudioRoamSpot] = [
        // Wooden plank walkway stroll points
        StudioRoamSpot(point: CGPoint(x: 0.14, y: 0.185), kind: .walkway, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.39, y: 0.175), kind: .walkway, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.51, y: 0.205), kind: .walkway, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.63, y: 0.180), kind: .walkway, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.87, y: 0.185), kind: .walkway, faceLeftOnPause: nil),
        // Whiteboard viewing spots
        StudioRoamSpot(point: CGPoint(x: 0.155, y: 0.285), kind: .whiteboard, faceLeftOnPause: true),
        StudioRoamSpot(point: CGPoint(x: 0.225, y: 0.265), kind: .whiteboard, faceLeftOnPause: true),
        // Potted plant, coffee machine & snack jar corner
        StudioRoamSpot(point: CGPoint(x: 0.775, y: 0.335), kind: .plant, faceLeftOnPause: false),
        StudioRoamSpot(point: CGPoint(x: 0.835, y: 0.305), kind: .coffeeCorner, faceLeftOnPause: false),
        StudioRoamSpot(point: CGPoint(x: 0.885, y: 0.270), kind: .coffeeCorner, faceLeftOnPause: false),
        // Diagonal afternoon window sunbeam nap patches on wooden floor
        StudioRoamSpot(point: CGPoint(x: 0.745, y: 0.225), kind: .sunbeam, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.805, y: 0.210), kind: .sunbeam, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.265, y: 0.195), kind: .sunbeam, faceLeftOnPause: nil),
        StudioRoamSpot(point: CGPoint(x: 0.320, y: 0.185), kind: .sunbeam, faceLeftOnPause: nil)
    ]

    private let initialRoamPositions: [StudioAgentID: CGPoint] = [
        .muse: CGPoint(x: 0.165, y: 0.275),
        .antigravity: CGPoint(x: 0.300, y: 0.195),
        .codex: CGPoint(x: 0.515, y: 0.195),
        .dsh: CGPoint(x: 0.755, y: 0.220),
        .doubao: CGPoint(x: 0.865, y: 0.255)
    ]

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

        // Subtle indoor afternoon diagonal window-pane sunlight on the wooden floor (z=1, below desks & pets)
        installIndoorFloorSunbeam()

        // Desk tabletops (z=14), legs (z=15) & laptops/cups/monitor (z=16)
        SLStudioSeat.installDesks(in: self)

        // Warm pendant lamp filament breathe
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
                .fadeAlpha(to: 0.72, duration: Double.random(in: 2.8...4.6)),
                .fadeAlpha(to: 0.30, duration: 3.4)
            ])))
            addChild(light)
        }

        // Gentle espresso steam curl
        let curl = CGMutablePath()
        curl.move(to: .zero)
        curl.addCurve(to: CGPoint(x: 3, y: 22), control1: CGPoint(x: -10, y: 7), control2: CGPoint(x: 12, y: 14))
        let steam = SKShapeNode(path: curl)
        steam.strokeColor = UIColor(white: 0.26, alpha: 0.62)
        steam.zPosition = 2
        let origin = denormalize(CGPoint(x: 0.876, y: 0.562))
        steam.position = origin
        steam.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.58, duration: 0.6),
            .group([.moveBy(x: 5, y: 15, duration: 1.9), .fadeOut(withDuration: 1.9)]),
            .move(to: origin, duration: 0), .wait(forDuration: 0.65)
        ])))
        addChild(steam)
    }

    /// Rasterizes a soft, warm afternoon diagonal window-pane light patch once onto the wooden floor (z=1).
    /// Visually distinct from the homepage's outdoor oblique Tyndall shafts.
    private func installIndoorFloorSunbeam() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let ctx = context.cgContext
            let scaleX = size.width / 1344.0
            let scaleY = size.height / 756.0

            func drawPane(_ bgPoints: [CGPoint], alpha: CGFloat) {
                let path = UIBezierPath()
                guard let first = bgPoints.first else { return }
                path.move(to: CGPoint(x: first.x * scaleX, y: first.y * scaleY))
                for p in bgPoints.dropFirst() {
                    path.addLine(to: CGPoint(x: p.x * scaleX, y: p.y * scaleY))
                }
                path.close()

                ctx.saveGState()
                ctx.setShadow(
                    offset: .zero,
                    blur: 14,
                    color: UIColor(red: 1.0, green: 0.89, blue: 0.64, alpha: alpha).cgColor
                )
                UIColor(red: 1.0, green: 0.92, blue: 0.72, alpha: alpha).setFill()
                path.fill()
                ctx.restoreGState()
            }

            // Two right-side sunlit window panes + one soft left-center plank sun patch
            drawPane([
                CGPoint(x: 936, y: 516), CGPoint(x: 1142, y: 516),
                CGPoint(x: 1054, y: 652), CGPoint(x: 848, y: 652)
            ], alpha: 0.19)
            drawPane([
                CGPoint(x: 1168, y: 516), CGPoint(x: 1256, y: 516),
                CGPoint(x: 1172, y: 652), CGPoint(x: 1080, y: 652)
            ], alpha: 0.14)
            drawPane([
                CGPoint(x: 294, y: 552), CGPoint(x: 468, y: 552),
                CGPoint(x: 392, y: 652), CGPoint(x: 218, y: 652)
            ], alpha: 0.13)
        }

        let sunNode = SKSpriteNode(texture: SKTexture(image: img), color: .clear, size: size)
        sunNode.position = CGPoint(x: size.width / 2, y: size.height / 2)
        sunNode.zPosition = 1
        sunNode.blendMode = .alpha
        sunNode.alpha = 0.86
        // Extremely calm indoor afternoon sunlight breathing (7.5s cycle)
        sunNode.run(.repeatForever(.sequence([
            .fadeAlpha(to: 1.0, duration: 3.8),
            .fadeAlpha(to: 0.76, duration: 3.8)
        ])), withKey: "sunbeam_breathe")
        addChild(sunNode)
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

        // Blinking cursor sits above laptop/monitor screens (z=16) and below desk paws (z=18.5..19)
        for (agentID, normPoint) in computerScreenAnchors {
            let pt = denormalize(normPoint)
            let cursor = SKShapeNode(rectOf: CGSize(width: 14, height: 4), cornerRadius: 2)
            cursor.position = pt
            cursor.fillColor = UIColor(white: 0.15, alpha: 0.75)
            cursor.zPosition = 17
            cursor.glowWidth = 2.8
            cursor.strokeColor = UIColor(red: 0.86, green: 0.61, blue: 0.23, alpha: 0.6)
            cursor.isHidden = true
            addChild(cursor)
            computerCursors[agentID] = cursor
        }
    }

    private func setupAgents() {
        for (idx, id) in StudioAgentID.allCases.enumerated() {
            guard let skin = skins[id] else { continue }
            let actor = StudioAgentActor(skin: skin, stageSize: size)
            let initialState = latestStates[id] ?? .idle
            if initialState.shouldSitAtWorkstation {
                actor.container.position = denormalize(skin.workAnchor)
            } else {
                let startNorm = initialRoamPositions[id] ?? CGPoint(x: 0.20 + CGFloat(idx) * 0.15, y: 0.19)
                actor.container.position = denormalize(startNorm)
            }
            addChild(actor.container)
            actors[id] = actor
            applyState(initialState, to: actor, initialSetup: true)
        }
        setSelectedAgent(selectedAgent)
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
            applyState(newState, to: actor, initialSetup: false)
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
                applyState(currentState, to: rebuilt, initialSetup: false)
            }
        }
        setSelectedAgent(selectedAgent)
    }

    /// Coffee break: gathers all 5 characters for a cheer/hop break using existing skin textures, then returns to state behavior
    public func triggerCoffeeRefresh() {
        removeAction(forKey: "coffee_break_restore")
        demonstratingOverwork = false
        isCoffeeBreakActive = true

        for (id, actor) in actors {
            actor.workElapsed = 0
            actor.isMessyVisualActive = false
            actor.isGreeting = false
            actor.isReturningToSeat = false
            actor.container.removeAction(forKey: "completed_cheer_roam")
            actor.sprite.removeAllActions()
            actor.sprite.position = .zero
            actor.sprite.zRotation = 0
            actor.sprite.setScale(1.0)

            let spot = SLStudioAnchors.desk(for: id).coffeePos
            actor.showBubble("喝咖啡", autoHideAfter: 2.8)
            move(actor: actor, toNormalized: spot, leavingSeat: actor.isSeated) { [weak self] in
                guard let self, self.isCoffeeBreakActive else { return }
                actor.sprite.texture = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_idle")
                actor.setFacing(left: false)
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
                    self.applyState(targetState, to: actor, initialSetup: false)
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
            actor.container.removeAction(forKey: "completed_cheer_roam")
            actor.sprite.removeAllActions()
            actor.sprite.zRotation = 0
            actor.isWalking = false
            actor.isGreeting = false
            actor.workElapsed = overworkThresholdSeconds + 1
            enterMessyMode(for: actor, customText: "魂飞了...")
        }
    }

    // MARK: - State Transitions & Movement

    private func applyState(_ newState: StudioAgentWorkState, to actor: StudioAgentActor, initialSetup: Bool) {
        let wasWorking = actor.state.isWorking
        let wasSeated = actor.isSeated
        actor.state = newState
        actor.idleElapsed = 0
        actor.isGreeting = false
        actor.greetRemaining = 0
        actor.container.removeAction(forKey: "completed_cheer_roam")
        actor.setActiveHighlight(newState.shouldSitAtWorkstation)
        updateComputerCursor(for: actor.skin.agentID, active: newState.isWorking)

        switch newState {
        case .idle:
            actor.showBubble(wasWorking ? "告一段落" : nil, autoHideAfter: 1.8)
        case .thinking(let summary):
            actor.showBubble(summary ?? "想一想")
        case .streaming(let summary):
            actor.showBubble(summary ?? "正在写")
        case .overworked(let summary):
            actor.workElapsed = overworkThresholdSeconds
            actor.showBubble(summary ?? "歇一会儿")
        case .waiting:
            actor.workElapsed = 0
            actor.isMessyVisualActive = false
            actor.showBubble(newState.bubbleText)
        case .completed:
            actor.workElapsed = 0
            actor.isMessyVisualActive = false
            actor.showBubble(newState.bubbleText, autoHideAfter: 2.0)
        case .resting:
            actor.workElapsed = 0
            actor.isMessyVisualActive = false
            actor.showBubble(nil)
        }

        if newState.shouldSitAtWorkstation {
            actor.isReturningToSeat = true
            actor.currentRoamSpot = nil
            if initialSetup {
                actor.container.position = denormalize(actor.skin.workAnchor)
                actor.isReturningToSeat = false
                sit(actor)
            } else {
                move(actor: actor, toNormalized: actor.skin.workAnchor, enteringSeat: true) { [weak self, weak actor] in
                    guard let self, let actor else { return }
                    actor.isReturningToSeat = false
                    if actor.state.shouldSitAtWorkstation {
                        self.sit(actor)
                    }
                }
            }
            return
        }

        // Non-working states (idle, resting, offline, demo-resting, completed): leave chair and roam freely!
        actor.isReturningToSeat = false
        if case .completed = newState, wasSeated, !initialSetup {
            // Brief happy cheer at desk before standing up to stroll around
            actor.seat?.pose(.completed)
            actor.container.run(.sequence([
                .wait(forDuration: 0.95),
                .run { [weak self, weak actor] in
                    guard let self, let actor, !actor.state.shouldSitAtWorkstation else { return }
                    self.beginRoaming(actor: actor, immediate: true)
                }
            ]), withKey: "completed_cheer_roam")
        } else if initialSetup {
            actor.stand()
            setIdlePose(for: actor)
            updateDepth(for: actor)
            // Stagger first roam step so all 4/5 resting pets start wandering organically right away
            actor.roamPauseRemaining = TimeInterval.random(in: 0.5...2.2)
        } else {
            beginRoaming(actor: actor, immediate: wasSeated)
        }
    }

    private func beginRoaming(actor: StudioAgentActor, immediate: Bool) {
        let wasSeated = actor.isSeated
        actor.stand()
        updateDepth(for: actor)
        if immediate {
            let spot = pickRoamSpot(for: actor)
            walkToRoamSpot(spot, for: actor, leavingSeat: wasSeated)
        } else {
            setIdlePose(for: actor)
            actor.roamPauseRemaining = TimeInterval.random(in: 0.8...2.0)
        }
    }

    private func sit(_ actor: StudioAgentActor) {
        actor.isWalking = false
        actor.isGreeting = false
        actor.targetNormalized = nil
        actor.sprite.removeAllActions()
        actor.sprite.position = .zero
        actor.sprite.setScale(1)
        actor.sprite.zRotation = 0

        if actor.state.isWorking && actor.workElapsed >= overworkThresholdSeconds {
            enterMessyMode(for: actor, customText: actor.state.bubbleText)
        } else if let seat = actor.seat {
            actor.isSeated = true
            actor.sprite.isHidden = true
            actor.footShadow.isHidden = true
            actor.container.zPosition = 10
            actor.bubbleNode.position.y = 122
            seat.pose(actor.state)
        } else if actor.state.isWorking {
            actor.isSeated = true
            actor.footShadow.isHidden = true
            setActionPose(for: actor)
        } else {
            actor.isSeated = false
            setIdlePose(for: actor)
        }
    }

    // MARK: - Waypoint Pathing, Obstacle Avoidance & Locomotion

    private func seatExitWaypoint(for id: StudioAgentID) -> CGPoint {
        switch id {
        case .muse:        return CGPoint(x: 0.215, y: 0.245)
        case .antigravity: return CGPoint(x: 0.268, y: 0.228)
        case .codex:       return CGPoint(x: 0.525, y: 0.212)
        case .dsh:         return CGPoint(x: 0.772, y: 0.230)
        case .doubao:      return CGPoint(x: 0.855, y: 0.235)
        }
    }

    private func isInsideFurniture(_ p: CGPoint) -> Bool {
        desksObstacle.contains(p) || stoolObstacle.contains(p) || bowlsObstacle.contains(p)
    }

    private func clampToWalkable(_ raw: CGPoint) -> CGPoint {
        var p = CGPoint(
            x: min(walkableBounds.maxX, max(walkableBounds.minX, raw.x)),
            y: min(walkableBounds.maxY, max(walkableBounds.minY, raw.y))
        )
        if desksObstacle.contains(p) {
            p.y = min(p.y, desksObstacle.minY - 0.028)
        }
        if stoolObstacle.contains(p) {
            p.y = min(p.y, stoolObstacle.minY - 0.025)
        }
        if bowlsObstacle.contains(p) {
            p.x = max(p.x, bowlsObstacle.maxX + 0.025)
        }
        return p
    }

    private func buildWaypoints(
        for id: StudioAgentID,
        from startNorm: CGPoint,
        to targetNorm: CGPoint,
        leavingSeat: Bool,
        enteringSeat: Bool
    ) -> [CGPoint] {
        var points: [CGPoint] = []
        var cursor = startNorm

        if leavingSeat {
            let exit = seatExitWaypoint(for: id)
            points.append(exit)
            cursor = exit
        }

        let goal = enteringSeat ? seatExitWaypoint(for: id) : clampToWalkable(targetNorm)

        // If moving across the desk zone horizontally while high up on left/right sides, dip down via the wooden walkway.
        let crossesDesksHorizontally =
            (cursor.x < desksObstacle.minX && goal.x > desksObstacle.maxX) ||
            (cursor.x > desksObstacle.maxX && goal.x < desksObstacle.minX) ||
            (max(cursor.y, goal.y) > desksObstacle.minY &&
             min(cursor.x, goal.x) < desksObstacle.maxX &&
             max(cursor.x, goal.x) > desksObstacle.minX)

        if crossesDesksHorizontally {
            let laneY: CGFloat = CGFloat.random(in: 0.175...0.215)
            if cursor.y > 0.245 {
                let drop = CGPoint(x: cursor.x, y: laneY)
                points.append(drop)
            }
            if goal.y > 0.245 {
                let approach = CGPoint(x: goal.x, y: laneY)
                points.append(approach)
            } else {
                let mid = CGPoint(x: (cursor.x + goal.x) * 0.5, y: laneY)
                points.append(mid)
            }
        }

        points.append(goal)
        if enteringSeat {
            points.append(targetNorm)
        }
        return points
    }

    private func move(
        actor: StudioAgentActor,
        toNormalized targetNorm: CGPoint,
        leavingSeat: Bool = false,
        enteringSeat: Bool = false,
        completion: (() -> Void)? = nil
    ) {
        let startNorm = normalize(actor.container.position)
        let waypoints = buildWaypoints(
            for: actor.skin.agentID,
            from: startNorm,
            to: targetNorm,
            leavingSeat: leavingSeat,
            enteringSeat: enteringSeat
        )
        actor.targetNormalized = targetNorm
        followWaypoints(waypoints, actor: actor, completion: completion)
    }

    private func followWaypoints(
        _ waypoints: [CGPoint],
        actor: StudioAgentActor,
        completion: (() -> Void)?
    ) {
        actor.container.removeAction(forKey: "move_action")
        actor.sprite.removeAction(forKey: "walk_cycle")
        actor.sprite.removeAction(forKey: "work_bob")
        actor.sprite.removeAction(forKey: "waddle_tilt")
        actor.sprite.removeAction(forKey: "doubao_hop")
        actor.footShadow.removeAction(forKey: "shadow_hop")
        actor.sprite.zRotation = 0
        actor.sprite.position = .zero
        actor.sprite.setScale(1.0)
        actor.footShadow.setScale(1.0)
        actor.footShadow.alpha = 1.0

        guard let nextNorm = waypoints.first else {
            actor.isWalking = false
            actor.targetNormalized = nil
            updateDepth(for: actor)
            completion?()
            return
        }

        let remaining = Array(waypoints.dropFirst())
        let dest = denormalize(nextNorm)
        let current = actor.container.position
        let dx = dest.x - current.x
        let dy = dest.y - current.y
        let dist = hypot(dx, dy)

        if dist <= 5 {
            actor.container.position = dest
            updateDepth(for: actor)
            followWaypoints(remaining, actor: actor, completion: completion)
            return
        }

        actor.stand()
        actor.sprite.removeAction(forKey: "messy_jitter")
        actor.isWalking = true
        updateDepth(for: actor)
        if abs(dx) > 3 {
            actor.setFacing(left: dx < 0)
        }

        let texL = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_walk_l")
        let texR = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_walk_r")

        if actor.skin.agentID == .doubao {
            // Doubao moves with lively little bun-hops & dynamic ground shadow scaling.
            let hopAnim = SKAction.repeatForever(.animate(with: [texL, texR], timePerFrame: 0.16))
            actor.sprite.run(hopAnim, withKey: "walk_cycle")

            let up = SKAction.group([
                .moveTo(y: 11.5, duration: 0.14),
                .scaleY(to: 1.07, duration: 0.14),
                .rotate(toAngle: 0.055, duration: 0.14)
            ])
            up.timingMode = .easeOut
            let down = SKAction.group([
                .moveTo(y: 0, duration: 0.14),
                .scaleY(to: 0.93, duration: 0.14),
                .rotate(toAngle: -0.045, duration: 0.14)
            ])
            down.timingMode = .easeIn
            let settle = SKAction.group([
                .scaleY(to: 1.0, duration: 0.06),
                .rotate(toAngle: 0, duration: 0.06)
            ])
            actor.sprite.run(.repeatForever(.sequence([up, down, settle])), withKey: "doubao_hop")

            let shadowPulse = SKAction.repeatForever(.sequence([
                .group([.scale(to: 0.72, duration: 0.14), .fadeAlpha(to: 0.55, duration: 0.14)]),
                .group([.scale(to: 1.04, duration: 0.14), .fadeAlpha(to: 1.0, duration: 0.14)]),
                .scale(to: 1.0, duration: 0.06)
            ]))
            actor.footShadow.run(shadowPulse, withKey: "shadow_hop")
        } else {
            // 2-frame stroll cycle + gentle waddle sway & light footstep bob
            let walkAnim = SKAction.repeatForever(.animate(with: [texL, texR], timePerFrame: 0.15))
            actor.sprite.run(walkAnim, withKey: "walk_cycle")

            let tiltAngle: CGFloat = 0.058
            let waddle = SKAction.repeatForever(.sequence([
                .group([.rotate(toAngle: tiltAngle, duration: 0.15), .moveTo(y: 2.2, duration: 0.15)]),
                .group([.rotate(toAngle: -tiltAngle, duration: 0.15), .moveTo(y: 0, duration: 0.15)])
            ]))
            actor.sprite.run(waddle, withKey: "waddle_tilt")
        }

        let speed: CGFloat = actor.isReturningToSeat ? 128.0 : (actor.skin.agentID == .doubao ? 88.0 : 76.0)
        let duration = max(0.18, TimeInterval(dist / speed))
        let moveAction = SKAction.move(to: dest, duration: duration)
        moveAction.timingMode = remaining.isEmpty ? .easeOut : .linear

        actor.container.run(SKAction.sequence([
            moveAction,
            .run { [weak self, weak actor] in
                guard let self, let actor else { return }
                self.updateDepth(for: actor)
                self.followWaypoints(remaining, actor: actor, completion: completion)
            }
        ]), withKey: "move_action")
    }

    // MARK: - Autonomous Free-Roaming & Sunbeam / Whiteboard / Coffee / Greeting Interactions

    private func pickRoamSpot(for actor: StudioAgentActor, avoiding peerPoint: CGPoint? = nil) -> StudioRoamSpot {
        let current = normalize(actor.container.position)
        let otherPositions = actors.values
            .filter { $0.skin.agentID != actor.skin.agentID && !$0.isSeated }
            .flatMap { [$0.targetNormalized, normalize($0.container.position)].compactMap { $0 } }

        // Weight favorite spots gently per personality while keeping full room exploration
        var candidates = roamSpots.filter { spot in
            let distFromSelf = hypot(spot.point.x - current.x, spot.point.y - current.y)
            guard distFromSelf > 0.09 else { return false }
            if let peerPoint, hypot(spot.point.x - peerPoint.x, spot.point.y - peerPoint.y) < 0.16 {
                return false
            }
            for other in otherPositions {
                if hypot(spot.point.x - other.x, spot.point.y - other.y) < 0.105 {
                    return false
                }
            }
            return true
        }
        if candidates.isEmpty {
            candidates = roamSpots
        }

        // Gently prefer sunbeam / coffee / whiteboard spots so rooms feel rich and purposeful
        let preferredKinds: [StudioRoamKind]
        switch actor.skin.agentID {
        case .muse:        preferredKinds = [.whiteboard, .sunbeam, .walkway]
        case .antigravity: preferredKinds = [.sunbeam, .coffeeCorner, .walkway]
        case .codex:       preferredKinds = [.coffeeCorner, .walkway, .sunbeam]
        case .dsh:         preferredKinds = [.plant, .whiteboard, .sunbeam]
        case .doubao:      preferredKinds = [.sunbeam, .coffeeCorner, .plant]
        }

        let weighted = candidates.filter { preferredKinds.contains($0.kind) }
        if !weighted.isEmpty, Double.random(in: 0...1) < 0.68, let pick = weighted.randomElement() {
            return pick
        }
        return candidates.randomElement() ?? roamSpots[0]
    }

    private func walkToRoamSpot(_ spot: StudioRoamSpot, for actor: StudioAgentActor, leavingSeat: Bool = false) {
        actor.currentRoamSpot = spot
        // Add tiny organic jitter inside safe floor margin so paths never look robotic
        let jittered = clampToWalkable(CGPoint(
            x: spot.point.x + CGFloat.random(in: -0.018...0.018),
            y: spot.point.y + CGFloat.random(in: -0.012...0.012)
        ))
        move(actor: actor, toNormalized: jittered, leavingSeat: leavingSeat) { [weak self, weak actor] in
            guard let self, let actor, !actor.state.shouldSitAtWorkstation, !self.isCoffeeBreakActive else { return }
            self.arriveAtRoamSpot(spot, for: actor)
        }
    }

    private func arriveAtRoamSpot(_ spot: StudioRoamSpot, for actor: StudioAgentActor) {
        if let faceLeft = spot.faceLeftOnPause {
            actor.setFacing(left: faceLeft)
        }
        switch spot.kind {
        case .sunbeam:
            // Cozy pause / nap inside the afternoon diagonal window sunbeam!
            enterSunbeamNapPose(for: actor)
            actor.roamPauseRemaining = TimeInterval.random(in: 5.0...8.2)
            if Double.random(in: 0...1) < 0.55 {
                let quips = ["晒太阳~", "暖洋洋", "zZz", "打个盹"]
                actor.showBubble(quips.randomElement(), autoHideAfter: 2.6)
            }
        case .whiteboard:
            setIdlePose(for: actor)
            actor.roamPauseRemaining = TimeInterval.random(in: 3.6...6.0)
            if Double.random(in: 0...1) < 0.40 {
                let quips = ["看看图", "这块顺了", "嗯…"]
                actor.showBubble(quips.randomElement(), autoHideAfter: 2.0)
            }
        case .coffeeCorner, .plant:
            setIdlePose(for: actor)
            actor.roamPauseRemaining = TimeInterval.random(in: 3.4...5.8)
            if Double.random(in: 0...1) < 0.40 {
                let quips = spot.kind == .plant ? ["绿植真精神", "看看叶子"] : ["好香~", "续杯咖啡", "小零食"]
                actor.showBubble(quips.randomElement(), autoHideAfter: 2.0)
            }
        case .walkway:
            setIdlePose(for: actor)
            actor.roamPauseRemaining = TimeInterval.random(in: 2.0...4.2)
        }
    }

    private func enterSunbeamNapPose(for actor: StudioAgentActor) {
        actor.sprite.removeAllActions()
        actor.sprite.position = .zero
        actor.sprite.setScale(1.0)
        actor.sprite.zRotation = 0
        if actor.skin.agentID == .doubao {
            actor.sprite.texture = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_nap")
            let napBreath = SKAction.repeatForever(.sequence([
                .scaleY(to: 1.035, duration: 1.25),
                .scaleY(to: 0.975, duration: 1.25)
            ]))
            actor.sprite.run(napBreath, withKey: "work_bob")
        } else {
            actor.sprite.texture = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_idle")
            let sway = SKAction.repeatForever(.sequence([
                .group([.scaleY(to: 1.02, duration: 1.3), .rotate(toAngle: 0.04, duration: 1.3)]),
                .group([.scaleY(to: 0.985, duration: 1.3), .rotate(toAngle: -0.02, duration: 1.3)])
            ]))
            actor.sprite.run(sway, withKey: "work_bob")
        }
    }

    private func pairKey(_ a: StudioAgentID, _ b: StudioAgentID) -> String {
        a.rawValue < b.rawValue ? "\(a.rawValue)_\(b.rawValue)" : "\(b.rawValue)_\(a.rawValue)"
    }

    private func handlePeerProximityAndGreetings() {
        let roaming = actors.values.filter {
            !$0.isSeated && !$0.isReturningToSeat && !$0.state.shouldSitAtWorkstation
        }
        guard roaming.count >= 2 else { return }

        for i in 0..<roaming.count {
            for j in (i + 1)..<roaming.count {
                let a = roaming[i]
                let b = roaming[j]
                guard !a.isGreeting && !b.isGreeting else { continue }
                guard a.isWalking || b.isWalking else { continue }

                let pa = normalize(a.container.position)
                let pb = normalize(b.container.position)
                let dist = hypot(pa.x - pb.x, pa.y - pb.y)
                guard dist < 0.090 else { continue }

                let key = pairKey(a.skin.agentID, b.skin.agentID)
                let lastGreet = pairGreetingCooldown[key] ?? -999
                if sceneClock - lastGreet >= 18.0 {
                    pairGreetingCooldown[key] = sceneClock
                    triggerSocialGreeting(a, b)
                } else {
                    // Already greeted recently: politely steer the walking peer away so they never overlap
                    let mover = a.isWalking ? a : b
                    let otherPos = a.isWalking ? pb : pa
                    let lastAvoid = lastAvoidanceTime[mover.skin.agentID] ?? -999
                    if sceneClock - lastAvoid > 1.8 {
                        lastAvoidanceTime[mover.skin.agentID] = sceneClock
                        let alt = pickRoamSpot(for: mover, avoiding: otherPos)
                        walkToRoamSpot(alt, for: mover)
                    }
                }
            }
        }
    }

    private func triggerSocialGreeting(_ a: StudioAgentActor, _ b: StudioAgentActor) {
        let pairs: [(String, String)] = [
            ("嗨~", "歇会儿"),
            ("晒太阳?", "走呀"),
            ("喝咖啡?", "好耶"),
            ("摸会儿鱼", "同摸~"),
            ("辛苦啦", "你也是")
        ]
        let lines = pairs.randomElement() ?? ("嗨~", "嗨~")
        let greetDuration = TimeInterval.random(in: 1.9...2.6)

        let aIsLeft = a.container.position.x <= b.container.position.x
        for (idx, actor) in [a, b].enumerated() {
            actor.container.removeAction(forKey: "move_action")
            actor.sprite.removeAllActions()
            actor.footShadow.removeAction(forKey: "shadow_hop")
            actor.sprite.position = .zero
            actor.sprite.zRotation = 0
            actor.sprite.setScale(1.0)
            actor.footShadow.setScale(1.0)
            actor.footShadow.alpha = 1.0
            actor.isWalking = false
            actor.isGreeting = true
            actor.greetRemaining = greetDuration
            actor.targetNormalized = nil

            actor.sprite.texture = StudioSkinLoader.shared.texture(named: "\(actor.skin.skinID)_idle")
            // Face each other warmly
            let shouldFaceLeft = (idx == 0) ? !aIsLeft : aIsLeft
            actor.setFacing(left: shouldFaceLeft)

            let hopY: CGFloat = actor.skin.agentID == .doubao ? 9.0 : 4.5
            let greetBounce = SKAction.sequence([
                .wait(forDuration: idx == 0 ? 0.05 : 0.25),
                .group([.moveBy(x: 0, y: hopY, duration: 0.14), .scaleY(to: 1.05, duration: 0.14)]),
                .group([.moveBy(x: 0, y: -hopY, duration: 0.14), .scaleY(to: 0.96, duration: 0.14)]),
                .scaleY(to: 1.0, duration: 0.08)
            ])
            actor.sprite.run(greetBounce, withKey: "work_bob")
            actor.showBubble(idx == 0 ? lines.0 : lines.1, autoHideAfter: greetDuration - 0.15)
        }
    }

    private func setIdlePose(for actor: StudioAgentActor) {
        actor.sprite.removeAction(forKey: "work_bob")
        actor.sprite.removeAction(forKey: "messy_jitter")
        actor.sprite.removeAction(forKey: "waddle_tilt")
        actor.sprite.removeAction(forKey: "doubao_hop")
        actor.sprite.position = .zero
        actor.sprite.zRotation = 0
        actor.sprite.setScale(1.0)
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
            .scaleY(to: 1.025, duration: 0.95),
            .scaleY(to: 0.985, duration: 0.95)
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

    // MARK: - Frame Loop: Roaming, Boundary Turning, Greetings & Overwork Timer

    public override func update(_ currentTime: TimeInterval) {
        let dt = lastUpdateTime == 0 ? 0 : min(currentTime - lastUpdateTime, 0.1)
        lastUpdateTime = currentTime
        sceneClock += dt

        guard !demonstratingOverwork && !isCoffeeBreakActive else { return }

        for (_, actor) in actors {
            if actor.isWalking {
                updateDepth(for: actor)
                // If a roaming pet ever brushes a furniture obstacle boundary, turn smoothly to a clear spot.
                if !actor.isReturningToSeat, !actor.state.shouldSitAtWorkstation {
                    let normPos = normalize(actor.container.position)
                    let lastAvoid = lastAvoidanceTime[actor.skin.agentID] ?? -999
                    if isInsideFurniture(normPos), sceneClock - lastAvoid > 1.2 {
                        lastAvoidanceTime[actor.skin.agentID] = sceneClock
                        let escape = pickRoamSpot(for: actor)
                        walkToRoamSpot(escape, for: actor)
                    }
                }
            }

            if actor.state.isWorking {
                actor.workElapsed += dt
                if !actor.isMessyVisualActive && !actor.isWalking && actor.workElapsed >= overworkThresholdSeconds {
                    enterMessyMode(for: actor, customText: "干不动了...")
                }
            } else if !actor.state.shouldSitAtWorkstation {
                actor.idleElapsed += dt
                if actor.isMessyVisualActive && actor.idleElapsed >= autoRecoverIdleSeconds {
                    actor.workElapsed = 0
                    actor.isMessyVisualActive = false
                    if !actor.isWalking { setIdlePose(for: actor) }
                }

                if actor.isGreeting {
                    actor.greetRemaining -= dt
                    if actor.greetRemaining <= 0 {
                        actor.isGreeting = false
                        let nextSpot = pickRoamSpot(for: actor)
                        walkToRoamSpot(nextSpot, for: actor)
                    }
                } else if !actor.isWalking && !actor.isSeated {
                    actor.roamPauseRemaining -= dt
                    if actor.roamPauseRemaining <= 0 {
                        let nextSpot = pickRoamSpot(for: actor)
                        walkToRoamSpot(nextSpot, for: actor)
                    }
                }
            }
        }

        handlePeerProximityAndGreetings()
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
            let hitRect = actor.sprite.isHidden ? CGRect(x: -46, y: -14, width: 92, height: 124)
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
            .scale(to: 1.11, duration: 0.08),
            .scale(to: 1.0, duration: 0.12)
        ])
        if actor.sprite.isHidden {
            actor.seat?.node.run(.sequence([
                .moveBy(x: 0, y: 4, duration: 0.09),
                .moveBy(x: 0, y: -4, duration: 0.14)
            ]))
        } else {
            actor.sprite.run(pop)
        }
        if !actor.state.shouldSitAtWorkstation {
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
               !doubao.state.shouldSitAtWorkstation {
                move(actor: doubao, toNormalized: doubao.skin.workAnchor) { [weak self, weak doubao] in
                    guard let self, let doubao, !doubao.state.shouldSitAtWorkstation else { return }
                    doubao.stand()
                    self.updateDepth(for: doubao)
                    doubao.sprite.texture = StudioSkinLoader.shared.texture(named: "\(doubao.skin.skinID)_nap")
                    doubao.showBubble("zZz", autoHideAfter: 3.5)
                    self.startGentleBreathing(for: doubao)
                    doubao.roamPauseRemaining = 5.5
                }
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

    private func normalize(_ pt: CGPoint) -> CGPoint {
        CGPoint(x: pt.x / max(1, size.width), y: pt.y / max(1, size.height))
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
            let inner = RoundedRectangle(cornerRadius: 17, style: .continuous)
            let outer = RoundedRectangle(cornerRadius: 20, style: .continuous)
            spriteView
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .scaleEffect(effectiveScale)
                .clipShape(inner)
                .padding(3)
                .background {
                    outer
                        .fill(SLMistPalette.ceramic)
                        .overlay { outer.strokeBorder(SLMistPalette.strongHairline, lineWidth: 0.7) }
                        .shadow(color: SLMistPalette.shadowKey, radius: 14, y: 6)
                        .shadow(color: SLMistPalette.shadowAmbient, radius: 3, y: 1)
                }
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
            let inner = RoundedRectangle(cornerRadius: 17, style: .continuous)
            let outer = RoundedRectangle(cornerRadius: 20, style: .continuous)
            spriteView
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(inner)
                .padding(3)
                .background {
                    outer
                        .fill(SLMistPalette.ceramic)
                        .overlay { outer.strokeBorder(SLMistPalette.strongHairline, lineWidth: 0.7) }
                        .shadow(color: SLMistPalette.shadowKey, radius: 14, y: 6)
                        .shadow(color: SLMistPalette.shadowAmbient, radius: 3, y: 1)
                }
        }
    }
}
