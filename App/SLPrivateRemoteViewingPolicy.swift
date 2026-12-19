import Foundation
#if canImport(Network)
import Network
#endif

enum SLPrivateRemoteWire {
    static let protocolName = "sl.remote.view.v1"
    static let windowsProtocol = "sl.remote.windows.v1"

    static func acceptsNegotiated(_ selection: String?, windows: Bool = false) -> Bool {
        selection == (windows ? windowsProtocol : protocolName)
    }
    #if canImport(Network)
    static func acceptsNegotiated(_ connection: NWConnection, windows: Bool = false) -> Bool {
        let metadata = connection.metadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
        return acceptsNegotiated(metadata?.selectedSubprotocol, windows: windows)
    }
    #endif

}

struct SLWindowTarget: Identifiable, Decodable, Sendable {
    let id: String
    let app: String
    let title: String
    let minimized: Bool

    static func catalog(_ bytes: Data) -> [Self]? {
        guard bytes.count <= 200_000, let rows = try? JSONDecoder().decode([Self].self, from: bytes),
              rows.count <= 64, Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy({ row in
                  row.id.utf8.count == 16 && row.id.allSatisfy { $0.isASCII && $0.isHexDigit } &&
                  (1...64).contains(row.app.count) && (1...160).contains(row.title.count)
              }) else { return nil }
        return rows
    }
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
