import Foundation

@main
struct SLHomeRemotePlacementCheck {
    static func main() {
        for size in [CGSize(width: 351, height: 395), CGSize(width: 333, height: 265)] {
            let learning = CGRect(x: 0, y: 0, width: size.width * 0.46, height: 52)
            let creating = CGRect(x: size.width * 0.54, y: 0, width: size.width * 0.46, height: 52)
            let candidate = SLHomeRemotePlacement.firstFree(in: size, avoiding: [learning, creating])!
            precondition(candidate.minX == learning.minX && candidate.minY == 62)
            precondition(candidate.width == learning.width && candidate.height == learning.height)
            let custom = CGRect(x: 0, y: 55, width: size.width * 0.46, height: 124)
            let next = SLHomeRemotePlacement.firstFree(in: size, avoiding: [learning, creating, custom])!
            precondition(!next.intersects(custom) && next.minX == creating.minX && next.minY == 62)
            precondition(SLHomeRemotePlacement.firstFree(in: size, avoiding: [CGRect(origin: .zero, size: size)]) == nil)
            let fallback = SLHomeRemotePlacement.footer(in: size)
            precondition(fallback.minY >= size.height - 58 && fallback.maxY == size.height)
        }
        precondition(SLHomeRemotePlacement.firstFree(in: CGSize(width: 320, height: 77), avoiding: []) == nil)
        print("SL_HOME_REMOTE_PLACEMENT_PASS")
    }
}
