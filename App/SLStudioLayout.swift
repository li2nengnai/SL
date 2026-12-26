import UIKit

struct SLStudioDeskAnchor {
    let x: CGFloat
    let y: CGFloat
    let coffeePos: CGPoint

    // Artwork uses a top-left origin. SpriteKit positions the actor's feet from the bottom.
    var workPosition: CGPoint { CGPoint(x: x, y: (100 - y * 100).rounded() / 100) }
}

enum SLStudioAnchors {
    static let muse = SLStudioDeskAnchor(x: 0.21, y: 0.63, coffeePos: CGPoint(x: 0.60, y: 0.28))
    static let antigravity = SLStudioDeskAnchor(x: 0.35, y: 0.68, coffeePos: CGPoint(x: 0.67, y: 0.25))
    static let codex = SLStudioDeskAnchor(x: 0.54, y: 0.63, coffeePos: CGPoint(x: 0.74, y: 0.29))
    static let dsh = SLStudioDeskAnchor(x: 0.74, y: 0.65, coffeePos: CGPoint(x: 0.81, y: 0.25))
    static let doubao = SLStudioDeskAnchor(x: 0.87, y: 0.71, coffeePos: CGPoint(x: 0.88, y: 0.29))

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
    static func request(landscape: Bool, onError: @escaping @MainActor (String) -> Void) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else {
            onError("当前窗口不支持手动旋转")
            return
        }
        scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscape : .portrait)) { error in
            Task { @MainActor in onError("未能切换方向：\(error.localizedDescription)") }
        }
    }
}
