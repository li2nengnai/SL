import UIKit

struct SLStudioDeskAnchor {
    let x: CGFloat
    let y: CGFloat
    let coffeePos: CGPoint

    // Seat contact on the 1344 × 756 illustration, measured from its top left.
    var workPosition: CGPoint { CGPoint(x: x / 1344, y: 1 - y / 756) }
}

enum SLStudioAnchors {
    static let muse = SLStudioDeskAnchor(x: 285, y: 456, coffeePos: CGPoint(x: 0.60, y: 0.28))
    static let antigravity = SLStudioDeskAnchor(x: 440, y: 473, coffeePos: CGPoint(x: 0.67, y: 0.25))
    static let codex = SLStudioDeskAnchor(x: 721, y: 469, coffeePos: CGPoint(x: 0.74, y: 0.29))
    static let dsh = SLStudioDeskAnchor(x: 963, y: 472, coffeePos: CGPoint(x: 0.81, y: 0.25))
    static let doubao = SLStudioDeskAnchor(x: 1251, y: 491, coffeePos: CGPoint(x: 0.88, y: 0.29))

    static func desk(for id: StudioAgentID) -> SLStudioDeskAnchor {
        switch id {
        case .muse: muse
        case .antigravity: antigravity
        case .codex: codex
        case .dsh: dsh
        case .doubao: doubao
        }
    }
}

@MainActor
enum SLOrientationLocker {
    /// Landscape is unlocked only while Remote or Studio is presented; everything else stays portrait.
    private(set) static var allowsLandscape = false

    static var supportedOrientations: UIInterfaceOrientationMask {
        allowsLandscape ? .allButUpsideDown : .portrait
    }

    static func setLandscapeAllowed(_ allowed: Bool) {
        allowsLandscape = allowed
        guard let scene = activeScene else { return }
        refreshSupportedOrientations(in: scene)
        if !allowed {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
    }

    private static var activeScene: UIWindowScene? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
    }

    private static func refreshSupportedOrientations(in scene: UIWindowScene) {
        var controller = scene.keyWindow?.rootViewController
        while let current = controller {
            current.setNeedsUpdateOfSupportedInterfaceOrientations()
            controller = current.presentedViewController
        }
    }

    static func request(landscape: Bool, onError: @escaping @MainActor (String) -> Void) {
        guard let scene = activeScene else {
            onError("当前窗口不支持手动旋转")
            return
        }
        if landscape { allowsLandscape = true }
        refreshSupportedOrientations(in: scene)
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscape : .portrait)) { error in
            Task { @MainActor in onError("未能切换方向：\(error.localizedDescription)") }
        }
    }
}
