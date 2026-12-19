import Foundation
#if canImport(Network)
import Network
#endif

enum SLPrivateRemoteWire {
    static let protocolName = "sl.remote.view.v1"

    static func acceptsNegotiated(_ selection: String?) -> Bool {
        selection == protocolName
    }
    #if canImport(Network)
    static func acceptsNegotiated(_ connection: NWConnection) -> Bool {
        let metadata = connection.metadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
        return acceptsNegotiated(metadata?.selectedSubprotocol)
    }
    #endif

}

enum SLPrivateRemoteViewingLayout {
    static func apertureHeight(available: CGFloat, large: Bool, accessibility: Bool) -> CGFloat {
        let height = max(1, available.isFinite ? available : 1)
        let regular = min(520, max(160, (height * 0.51).rounded(.down)))
        guard large else { return regular }
        let reserve: CGFloat = accessibility ? 170 : 128
        // A small landscape or large type can scroll; it must not hide Disconnect.
        return max(regular + 60, min(776, height - reserve))
    }
}
