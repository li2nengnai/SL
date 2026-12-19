import SwiftUI
import UIKit

/// Keep the rest of SL portrait, including other windows.
@MainActor
final class SLRemoteOrientation: NSObject, UIApplicationDelegate {
    static weak var fullscreenWindow: UIWindow?

    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if let window, window === Self.fullscreenWindow { return .landscape }
        return .portrait
    }
}

struct SLRemoteRotation: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let window = view.window, let scene = window.windowScene else { return }
            SLRemoteOrientation.fullscreenWindow = window
            parent?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { [weak window] _ in
                // A scene can refuse rotation. Keep the same controls usable in portrait.
                if SLRemoteOrientation.fullscreenWindow === window {
                    SLRemoteOrientation.fullscreenWindow = nil
                }
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let window = view.window, SLRemoteOrientation.fullscreenWindow === window else { return }
            SLRemoteOrientation.fullscreenWindow = nil
            parent?.setNeedsUpdateOfSupportedInterfaceOrientations()
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            window.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        }
    }
}
