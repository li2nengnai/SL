import Foundation

enum SLRegion: String, Codable, Hashable, Identifiable {
    case context, main, actions
    var id: String { rawValue }
}

enum SLRegionSize: String, Codable, CaseIterable, Hashable {
    case small, medium, full
    var title: String {
        switch self { case .small: return "紧凑"; case .medium: return "适中"; case .full: return "全宽" }
    }
    var fraction: Double {
        switch self { case .small: return 0.73; case .medium: return 0.86; case .full: return 1 }
    }
}

enum SLRegionSide: String, Codable, CaseIterable, Hashable {
    case left, center, right
    var title: String {
        switch self { case .left: return "靠左"; case .center: return "居中"; case .right: return "靠右" }
    }
}

struct SLRegionPlacement: Codable, Equatable {
    var size: SLRegionSize = .full
    var side: SLRegionSide = .center
}

struct SLPageLayout: Codable, Equatable {
    var order: [SLRegion]
    var placements: [SLRegion: SLRegionPlacement] = [:]

    static func base(_ regions: [SLRegion]) -> Self {
        .init(order: regions)
    }

    func cleaned(for permitted: [SLRegion]) -> Self {
        var used = Set<SLRegion>()
        let cleaned = (order + permitted).filter { permitted.contains($0) && used.insert($0).inserted }
        return .init(order: cleaned, placements: placements.filter { cleaned.contains($0.key) })
    }

    func style(_ region: SLRegion) -> SLRegionPlacement { placements[region] ?? .init() }

    mutating func move(_ region: SLRegion, by count: Int) {
        guard let source = order.firstIndex(of: region) else { return }
        let target = max(0, min(order.count - 1, source + count))
        guard source != target else { return }
        order.remove(at: source)
        order.insert(region, at: target)
    }

    mutating func resize(_ region: SLRegion, _ size: SLRegionSize) {
        guard order.contains(region) else { return }
        var style = style(region)
        style.size = size
        placements[region] = style
    }

    mutating func align(_ region: SLRegion, _ side: SLRegionSide) {
        guard order.contains(region) else { return }
        var style = style(region)
        style.side = side
        placements[region] = style
    }

    static func destination(translation: Double, predicted: Double) -> Int {
        guard translation.isFinite, predicted.isFinite, abs(translation) >= 26 else { return 0 }
        let extra = abs(translation) > 100 && abs(predicted) > 155
        return (translation < 0 ? -1 : 1) * (extra ? 2 : 1)
    }
}

struct SLPageLayoutFile: Codable {
    var version = 1
    var pages: [String: SLPageLayout] = [:]

    static func accepted(_ file: Self) -> Bool {
        file.version == 1 && file.pages.count <= 768 &&
        file.pages.allSatisfy { key, value in
            !key.isEmpty && key.utf8.count <= 120 &&
            value.order.count <= 3 && Set(value.order).count == value.order.count &&
            value.placements.keys.allSatisfy(value.order.contains)
        }
    }
}
