import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
struct SLRemotePreviewModelCheck {
    static func close(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a-b) < 0.00001 }

    static func main() {
        let fitted = SLRemotePreviewViewport()
        for area in [CGSize(width: 361, height: 432), CGSize(width: 343, height: 341),
                     CGSize(width: 578, height: 308)] {
            let initial = fitted.frame(in: area)
            precondition(close(initial.midX, area.width / 2) && close(initial.midY, area.height / 2))
            precondition(initial.width <= area.width + 1e-6 && initial.height <= area.height + 1e-6)
            precondition(close(initial.width / initial.height, 1.6))
            let source = SLRemotePreviewViewport.sourceSize
            let center = CGPoint(x: initial.midX, y: initial.midY)
            let hit = fitted.remotePoint(center, in: area, source: source)!
            precondition(close(hit.x, 0.5) && close(hit.y, 0.5))
            precondition(fitted.remotePoint(.zero, in: area, source: source) == nil)

            let anchor = CGPoint(x: area.width * 0.45, y: area.height * 0.52)
            let closeUp = fitted.scaled(to: 3.2, at: anchor, in: area)
            let result = closeUp.frame(in: area)
            let projectedX = result.minX + (anchor.x - initial.minX) / initial.width * result.width
            let projectedY = result.minY + (anchor.y - initial.minY) / initial.height * result.height
            precondition(close(projectedX, anchor.x) && close(projectedY, anchor.y))

            let shoved = closeUp.panned(by: CGSize(width: -100_000, height: 100_000), in: area)
            let panned = shoved.frame(in: area)
            precondition(close(panned.maxX, area.width) && close(panned.minY, 0))
            let point = shoved.remotePoint(center, in: area, source: source)!
            precondition(close(point.x, shoved.center.x) && close(point.y, shoved.center.y))
            precondition(shoved.remotePoint(CGPoint(x: -1, y: 10), in: area, source: source) == nil)
            precondition(fitted.frame(in: area) == initial)
            precondition(fitted.scaled(to: 90, at: anchor, in: area).zoom == 5)
            precondition(closeUp.scaled(to: 0, at: anchor, in: area) == fitted)
            precondition(closeUp.scaled(to: .nan, at: anchor, in: area) == closeUp)
        }
        precondition(fitted.frame(in: .zero) == .zero)
        let full = CGSize(width: 734, height: 320)
        let typing = CGSize(width: 734, height: 115)
        let source = CGSize(width: 1920, height: 1080)
        let focus = CGPoint(x: 0.4, y: 0.86)
        let keyboard = fitted.forKeyboard(from: full, to: typing, source: source, focus: focus)
        let image = keyboard.frame(in: typing, source: source)
        precondition(close(image.width, fitted.frame(in: full, source: source).width))
        let target = CGPoint(x: image.minX + image.width * focus.x, y: image.minY + image.height * focus.y)
        let hit = keyboard.remotePoint(target, in: typing, source: source)!
        precondition(close(hit.x, focus.x) && close(hit.y, focus.y))
        precondition(fitted.forKeyboard(from: full, to: full, source: source, focus: focus) == fitted)
        let portrait = CGSize(width: 361, height: 510)
        let editing = CGSize(width: 361, height: 210)
        let reading = fitted.forKeyboard(from: portrait, to: editing, source: source, focus: focus)
        precondition(close(reading.zoom, 2.4))
        let visible = reading.frame(in: editing, source: source)
        precondition(CGRect(origin: .zero, size: editing).contains(
            CGPoint(x: visible.minX + focus.x * visible.width, y: visible.minY + focus.y * visible.height)))
        precondition(fitted.forKeyboard(from: portrait, to: editing, source: source, focus: nil) == fitted)
        precondition(fitted.panned(by: .zero, in: .zero) == fitted)
        print("SL_REMOTE_PREVIEW_MODEL_PASS fit/anchor/pan/limits/portrait/landscape")
    }
}
