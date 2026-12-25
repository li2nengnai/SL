import SwiftUI
import AVFoundation

private final class CloudView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    let player = AVQueuePlayer()
    var looper: AVPlayerLooper?
    var ready: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        guard let url = Bundle.main.url(forResource: "Cloud", withExtension: "mp4"),
              let surface = layer as? AVPlayerLayer else { return }
        isUserInteractionEnabled = false
        alpha = 0
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        surface.videoGravity = .resizeAspectFill
        surface.player = player
        ready = surface.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            if layer.isReadyForDisplay {
                DispatchQueue.main.async { self?.alpha = 1 }
            }
        }
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }
    required init?(coder: NSCoder) { fatalError() }
}

private struct Film: UIViewRepresentable {
    var playing: Bool
    var speed: Double
    func makeUIView(context: Context) -> CloudView { CloudView() }
    func updateUIView(_ view: CloudView, context: Context) {
        if playing {
            let target = Float(speed)
            if view.player.rate != target { view.player.rate = target }
        } else if view.player.rate != 0 {
            view.player.pause()
        }
    }
    static func dismantleUIView(_ view: CloudView, coordinator: ()) {
        view.ready?.invalidate()
        view.ready = nil
        view.player.pause()
        view.looper?.disableLooping()
    }
}

struct Sky: View {
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    let active: Bool
    let live: Bool
    let speed: Double
    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.98, green: 0.974, blue: 0.957)
                ZStack {
                    if let still = UIImage(named: "Still.jpg") {
                        Image(uiImage: still).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height * 1.14).clipped()
                    }
                    if live && !reduceMotion {
                        Film(playing: active && scene == .active, speed: speed)
                            .frame(width: geo.size.width, height: geo.size.height * 1.14)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height * 1.14)
                .scaleEffect(1.22, anchor: .bottom)
                .offset(y: -geo.size.height * 0.14)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .clipped()
                if scheme == .dark {
                    LinearGradient(colors: [.black.opacity(0.91), Color(white: 0.05).opacity(0.6), .black.opacity(0.71)], startPoint: .top, endPoint: .bottom)
                } else {
                    LinearGradient(colors: [.clear, .black.opacity(0.14)], startPoint: UnitPoint(x: 0.5, y: 0.67), endPoint: .bottom)
                }
            }.clipped()
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}
