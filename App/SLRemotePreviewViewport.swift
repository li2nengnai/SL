import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A source point and magnification, independent of the current phone orientation.
struct SLRemotePreviewViewport: Equatable {
    static let sourceSize = CGSize(width: 960, height: 600)
    static let minimum: CGFloat = 1
    static let maximum: CGFloat = 5

    private(set) var zoom: CGFloat = 1
    private(set) var center = CGPoint(x: 0.5, y: 0.5)

    init() {}

    private init(zoom: CGFloat, center: CGPoint) {
        self.zoom = zoom
        self.center = center
    }

    func frame(in area: CGSize, source: CGSize = SLRemotePreviewViewport.sourceSize) -> CGRect {
        sizedFrame(in: area, source: source, at: CGPoint(x: area.width / 2, y: area.height / 2))
    }

    func remotePoint(_ point: CGPoint, in area: CGSize, source: CGSize) -> CGPoint? {
        let image = frame(in: area, source: source)
        guard CGRect(origin: .zero, size: area).contains(point), image.contains(point) else { return nil }
        return CGPoint(x: (point.x - image.minX) / image.width, y: (point.y - image.minY) / image.height)
    }

    /// Keep desktop text at its previous size as the keyboard takes up screen height.
    func forKeyboard(from original: CGSize, to area: CGSize, source: CGSize, focus: CGPoint?) -> Self {
        let fit = Self().frame(in: area, source: source)
        let previous = frame(in: original, source: source)
        guard fit.width > 0 else { return self }
        // In portrait, bring the tapped editor up to a readable size without losing manual zoom.
        let readingWidth = original.height > original.width && focus != nil
            ? min(source.width * 0.55, original.width * 2.4) : 0
        let width = max(previous.width, readingWidth)
        guard width > fit.width * zoom else { return self }
        let adjusted = Self(zoom: min(Self.maximum, width / fit.width), center: focus ?? center)
        return adjusted.panned(by: .zero, in: area, source: source)
    }

    func scaled(to scale: CGFloat, at anchor: CGPoint, in area: CGSize, source: CGSize = SLRemotePreviewViewport.sourceSize) -> Self {
        let before = frame(in: area, source: source)
        guard before.width > 0, before.height > 0, scale.isFinite,
              anchor.x.isFinite, anchor.y.isFinite else { return self }
        let focused = CGPoint(
            x: Self.limit((anchor.x - before.minX) / before.width, 0, 1),
            y: Self.limit((anchor.y - before.minY) / before.height, 0, 1)
        )
        var next = Self(zoom: Self.limit(scale, Self.minimum, Self.maximum), center: focused)
        let after = next.sizedFrame(in: area, source: source, at: anchor)
        next.center = Self.focus(of: after, in: area)
        return next
    }

    func panned(by offset: CGSize, in area: CGSize, source: CGSize = SLRemotePreviewViewport.sourceSize) -> Self {
        guard offset.width.isFinite, offset.height.isFinite else { return self }
        let current = frame(in: area, source: source)
        guard current.width > 0, current.height > 0 else { return self }
        let x = Self.origin(area.width, current.width, at: current.minX + offset.width)
        let y = Self.origin(area.height, current.height, at: current.minY + offset.height)
        let nextFrame = CGRect(origin: CGPoint(x: x, y: y), size: current.size)
        return Self(zoom: zoom, center: Self.focus(of: nextFrame, in: area))
    }

    private func sizedFrame(in area: CGSize, source: CGSize, at anchor: CGPoint) -> CGRect {
        guard area.width.isFinite, area.height.isFinite, area.width > 0, area.height > 0 else { return .zero }
        let original = source
        guard original.width.isFinite, original.height.isFinite, original.width > 0, original.height > 0 else { return .zero }
        let fit = min(area.width / original.width, area.height / original.height)
        let width = original.width * fit * zoom
        let height = original.height * fit * zoom
        return CGRect(
            x: Self.origin(area.width, width, at: anchor.x - center.x * width),
            y: Self.origin(area.height, height, at: anchor.y - center.y * height),
            width: width, height: height
        )
    }

    private static func focus(of frame: CGRect, in area: CGSize) -> CGPoint {
        CGPoint(
            x: limit((area.width / 2 - frame.minX) / frame.width, 0, 1),
            y: limit((area.height / 2 - frame.minY) / frame.height, 0, 1)
        )
    }

    private static func origin(_ available: CGFloat, _ extent: CGFloat, at offset: CGFloat) -> CGFloat {
        extent <= available ? (available - extent) / 2 : limit(offset, available - extent, 0)
    }

    private static func limit(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), high)
    }
}
