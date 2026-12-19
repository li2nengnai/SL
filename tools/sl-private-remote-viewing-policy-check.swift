import Foundation

@main enum SLPrivateRemoteViewingPolicyCheck {
    static func main() {
        precondition(SLPrivateRemoteWire.acceptsNegotiated("sl.remote.view.v1"))
        precondition(!SLPrivateRemoteWire.acceptsNegotiated("sl.remote.windows.v1"))
        precondition(!SLPrivateRemoteWire.acceptsNegotiated("sl.remote.view.v1", windows: true))
        precondition(SLPrivateRemoteWire.acceptsNegotiated("sl.remote.windows.v1", windows: true))
        let window = #"{"id":"abc0123456789def","app":"SL","title":"例子","minimized":false}"#
        precondition(SLWindowTarget.catalog(Data("[\(window)]".utf8))?.first?.title == "例子")
        precondition(SLWindowTarget.catalog(Data("[\(window),\(window)]".utf8)) == nil)
        precondition(SLWindowTarget.catalog(Data("[]".utf8))?.isEmpty == true)
        for invalid in [nil, "", "sl.remote.view.v2", "sl.remote.view.v1 ", "SL.remote.view.v1", "other,sl.remote.view.v1"] as [String?] {
            precondition(!SLPrivateRemoteWire.acceptsNegotiated(invalid))
        }
        let heights: [CGFloat] = [330, 568, 690, 753, 820]
        for height in heights {
            for a11y in [false, true] {
                let regular = SLPrivateRemoteViewingLayout.apertureHeight(available: height, large: false, accessibility: a11y)
                let expanded = SLPrivateRemoteViewingLayout.apertureHeight(available: height, large: true, accessibility: a11y)
                precondition(regular >= 160 && expanded >= regular + 60 && expanded <= 776)
            }
        }
        let aperture = CGSize(width: 370, height: 660)
        let source = CGSize(width: 1600, height: 900)
        let view = SLRemotePreviewViewport()
        let centered = CGPoint(x: aperture.width / 2, y: aperture.height / 2)
        let magnified = view.scaled(to: 2, at: centered, in: aperture, source: source)
        precondition(magnified.frame(in: aperture, source: source).width == 2 * view.frame(in: aperture, source: source).width)
        print("SL_PRIVATE_VIEW_POLICY_PASS")
    }
}
