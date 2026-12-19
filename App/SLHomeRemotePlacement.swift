import Foundation

/// Finds an unoccupied normal-size tile below the first row without changing saved pins.
enum SLHomeRemotePlacement {
    static func firstFree(in size: CGSize, avoiding occupied: [CGRect]) -> CGRect? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 96, size.height >= 114 else { return nil }
        for row in stride(from: CGFloat(62), through: size.height - 52, by: 62) {
            for column in [0, size.width * 0.54] {
                let requested = CGRect(x: column, y: row, width: size.width * 0.46, height: 52)
                let spaced = requested.insetBy(dx: -4, dy: -4)
                if !occupied.contains(where: { spaced.intersects($0) }) { return requested }
            }
        }
        return nil
    }

    static func footer(in size: CGSize) -> CGRect {
        CGRect(x: 0, y: max(0, size.height - 52), width: size.width * 0.46, height: 52)
    }
}
