import ActivityKit
import Foundation

struct SLFocusAttributes: ActivityAttributes {
    enum Phase: String, Codable, Hashable { case timing, complete, cancelled }

    struct ContentState: Codable, Hashable {
        var due: Date
        var phase: Phase
    }

    var began: Date
}
